import SwiftUI
import OSLog

@MainActor final class TodoStore: ObservableObject {
    // One published value makes Todo deletion and its allocation cascade atomic.
    struct ScheduleState { var items: [TodoItem] = []; var blocks: [TimeBlock] = [] }
    @Published private var scheduleState = ScheduleState() {
        didSet { persist() }
    }
    private var storage: TempoDocumentStorage?
    private var loadedDocument = TempoDocument()
    private(set) var durableSession: PersistentSession?
    private var loading = false
    private var widgetPublisher: WidgetPublisher?
    #if WIDGET_QA
    @Published var simulateSaveFailure = false
    #endif
    @Published var creatingTodo = false
    @Published private(set) var storageError: String?
    @Published private(set) var loadFailed = false
    @Published private(set) var hasUnsavedChanges = false

    static func unavailable(_ message: String) -> TodoStore {
        let store = TodoStore(fixture: CalendarQAFixture(reference: Date(), items: [], blocks: []))
        store.loadFailed = true; store.storageError = message
        return store
    }
    static func persistent(directory: URL? = nil, manager: FileManager = .default) -> TodoStore {
        let store = TodoStore(fixture: CalendarQAFixture(reference: Date(), items: [], blocks: []))
        do {
            store.storage = TempoDocumentStorage(directory: try directory ?? TempoDocumentStorage.personalDirectory(), manager: manager)
            store.reloadPersistentData()
        } catch { store.loadFailed = true; store.storageError = error.localizedDescription }
        return store
    }
    func reloadPersistentData() {
        guard let storage, !hasUnsavedChanges else { return }
        do {
            let document = try storage.load()
            loading = true
            loadedDocument = document
            durableSession = document.activeSession
            scheduleState = ScheduleState(items: document.todos, blocks: document.blocks)
            loading = false; loadFailed = false; storageError = nil
            publishWidgets()
        } catch {
            loadFailed = true; storageError = error.localizedDescription
            publishWidgets()
        }
    }
    var actualEntries: [TimeEntry] {
        get { loadedDocument.entries }
        set { guard !loadFailed else { return }; loadedDocument.entries = newValue; persist(); objectWillChange.send() }
    }
    var activeSession: PersistentSession? { loadedDocument.activeSession }
    var widgetTimerToken: String? { loadedDocument.widgetTimerToken }
    func updateSession(_ session: PersistentSession?) {
        guard !loadFailed else { return }
        if loadedDocument.activeSession?.id != session?.id ||
            (loadedDocument.activeSession?.runningSince != nil) != (session?.runningSince != nil) {
            loadedDocument.widgetTimerToken = UUID().uuidString
        }
        loadedDocument.activeSession = session; persist(); objectWillChange.send()
    }
    @discardableResult func finishSession(_ session: PersistentSession) -> Bool {
        guard !loadFailed else { return false }
        // A zero-length session cannot become a valid TimeEntry. Keep it available
        // for the user to resume rather than silently reporting a successful finish.
        guard !session.segments.isEmpty || loadedDocument.entries.contains(where: { $0.sessionID == session.id }) else { return false }
        let priorDocument = loadedDocument
        let priorSchedule = scheduleState
        if !loadedDocument.entries.contains(where: { $0.sessionID == session.id }), let first = session.segments.first, let last = session.segments.last {
            guard let title = session.block?.title ?? session.standalone?.title,
                  let category = session.block?.category ?? session.standalone?.category else { return false }
            var entry = TimeEntry(id: "session-" + session.id, title: title, start: first.start, end: last.end,
                                  category: category, source: .timer, todoID: session.block?.todoID ?? session.standalone?.todoID, timeBlockID: session.block?.id)
            entry.sessionID = session.id; entry.activeSegments = session.segments
            loadedDocument.entries.append(entry)
        }
        loadedDocument.activeSession = nil
        loadedDocument.widgetTimerToken = UUID().uuidString
        var next = scheduleState
        if let blockID = session.block?.id, let index = next.blocks.firstIndex(where: { $0.id == blockID }) {
            next.blocks[index].completed = true; next.blocks[index].actualSeconds = session.duration
        }
        scheduleState = next
        if hasUnsavedChanges {
            loading = true; loadedDocument = priorDocument; scheduleState = priorSchedule; loading = false
            return false
        }
        return true
    }
    func exportBackup() throws -> Data {
        guard let storage, !loadFailed, !hasUnsavedChanges else { throw BackupError.unavailable }
        guard activeSession == nil else { throw BackupError.activeSession }
        return try storage.encoded(loadedDocument)
    }
    func validateBackup(_ data: Data) throws -> TempoDocument {
        guard let storage else { throw BackupError.unavailable }
        let document = try storage.decode(data)
        guard document.activeSession == nil else { throw BackupError.activeSession }
        return document
    }
    @discardableResult func restoreBackup(_ document: TempoDocument, confirmed: Bool) throws -> URL {
        guard confirmed else { throw BackupError.confirmationRequired }
        guard let storage, !loadFailed, !hasUnsavedChanges else { throw BackupError.unavailable }
        guard activeSession == nil, document.activeSession == nil else { throw BackupError.activeSession }
        var document = document
        document.widgetTimerToken = UUID().uuidString
        try document.validate()
        let original = try storage.encoded(loadedDocument)
        try FileManager.default.createDirectory(at: storage.directory, withIntermediateDirectories: true)
        let recovery = storage.directory.appendingPathComponent("before-restore-\(UUID().uuidString).json")
        try original.write(to: recovery, options: .atomic)
        try storage.save(document)
        loading = true
        loadedDocument = document; durableSession = nil
        scheduleState = ScheduleState(items: document.todos, blocks: document.blocks)
        loading = false; storageError = nil; hasUnsavedChanges = false
        dismissInspector(); objectWillChange.send()
        publishWidgets()
        return recovery
    }
    var importReceipts: [ImportReceipt] { loadedDocument.importReceipts }
    func importDisposition(_ event: CalendarImportEvent, calendar: Calendar = .current) -> ImportDisposition {
        CalendarImportIndex(receipts: importReceipts, liveIDs: Set(blocks.map(\.id))).disposition(event, calendar: calendar)
    }
    /// Construct from CURRENT authoritative data after provider awaits; save once, publish only on success.
    func importCalendarEvents(_ events: [CalendarImportEvent], categories: [String: Category],
                              allowDeleted: Set<String> = [], now: Date = Date(), calendar: Calendar = .current) throws -> CalendarImportResult {
        guard let storage, !loadFailed, !hasUnsavedChanges else { throw CalendarImportError.storage }
        var candidate = loadedDocument
        candidate.todos = items; candidate.blocks = blocks
        var result = CalendarImportResult()
        let groups = Dictionary(grouping: events, by: \.id)
        let collisions = Set(groups.filter { group in group.value.dropFirst().contains { $0 != group.value.first! } }.keys)
        var index = CalendarImportIndex(receipts: candidate.importReceipts, liveIDs: Set(candidate.blocks.map(\.id)))
        var receiptPositions = Dictionary(uniqueKeysWithValues: candidate.importReceipts.enumerated().map { ($0.element.provenance.key, $0.offset) })
        for event in events {
            if collisions.contains(event.id) {
                result.skipped += 1; result.details[event.id] = "Conflicting source occurrences need review"; continue
            }
            let status = index.disposition(event, calendar: calendar)
            switch status {
            case .alreadyImported: result.alreadyImported += 1; continue
            case .deleted where !allowDeleted.contains(event.id):
                result.skipped += 1; result.details[event.id] = "Previously deleted; not recreated"; continue
            case .invalid(let reason), .review(let reason):
                result.skipped += 1; result.details[event.id] = reason; continue
            default: break
            }
            guard let category = categories[event.calendarID] else {
                result.skipped += 1; result.details[event.id] = "Choose a category for the source calendar"; continue
            }
            let block = event.block(category: category, importedAt: now)
            candidate.blocks.append(block)
            let receipt = ImportReceipt(provenance: block.importProvenance!, blockID: block.id)
            if let position = receiptPositions[event.id] { candidate.importReceipts[position] = receipt }
            else { receiptPositions[event.id] = candidate.importReceipts.count; candidate.importReceipts.append(receipt) }
            index.record(receipt)
            result.imported += 1; result.firstDate = min(result.firstDate ?? block.start, block.start)
        }
        if result.imported > 0 {
            try candidate.validate()
            try storage.save(candidate) // failure leaves all visible/authoritative records untouched
            loading = true; loadedDocument = candidate; durableSession = candidate.activeSession
            scheduleState = ScheduleState(items: candidate.todos, blocks: candidate.blocks)
            loading = false; objectWillChange.send()
            publishWidgets()
        }
        return result
    }
    func retrySave() { persist() }
    var canQuitSafely: Bool { !hasUnsavedChanges }
    func retryBeforeQuit() -> Bool { retrySave(); return canQuitSafely }
    private func persist() {
        guard let storage, !loading, !loadFailed else { return }
        var document = loadedDocument
        document.todos = items; document.blocks = blocks
        hasUnsavedChanges = true
        do {
            #if WIDGET_QA
            if simulateSaveFailure { throw CocoaError(.fileWriteNoPermission) }
            #endif
            try storage.save(document)
            loadedDocument = document; durableSession = document.activeSession; hasUnsavedChanges = false; storageError = nil
            publishWidgets()
        } catch { storageError = error.localizedDescription }
    }
    func enableWidgetPublication(_ publisher: WidgetPublisher? = nil) {
        guard widgetPublisher == nil else { return }
        widgetPublisher = publisher ?? WidgetSnapshot.container(role: "host").map { WidgetPublisher(directory: $0) }
        publishWidgets()
    }

    func publishCommittedWidgets() throws {
        guard let widgetPublisher, storage != nil, !loadFailed, !hasUnsavedChanges else {
            throw BackupError.unavailable
        }
        try widgetPublisher.publish(loadedDocument)
    }

    func publishWidgets() {
        guard let widgetPublisher, storage != nil else { return }
        guard !hasUnsavedChanges else {
            WidgetSnapshot.logger.debug("Host skipped snapshot publication while primary save is pending")
            return
        }
        do { try widgetPublisher.publish(loadFailed ? nil : loadedDocument) }
        catch {
            let error = error as NSError
            WidgetSnapshot.logger.error("Snapshot publication failed: domain=\(error.domain, privacy: .public) code=\(error.code, privacy: .public)")
        }
    }

    var items: [TodoItem] { get { scheduleState.items } set { guard !loadFailed else { return }; scheduleState.items = newValue } }
    var blocks: [TimeBlock] { get { scheduleState.blocks } set { guard !loadFailed else { return }; scheduleState.blocks = newValue } }
    @Published var onlyUnscheduled = false
    @Published var selectedID: String?
    @Published var scope: TodoScope = .today
    @Published var hoveredID: String?
    @Published var selectionSource: TodoSelectionSource = .list
    @Published var inspectorMode: TodoInspectorMode = .details
    @Published private(set) var draggingID: String?
    @Published var sort: TodoSort {
        didSet { preferences.set(sort.rawValue, forKey: "tempo.todo.sort") }
    }
    private let preferences: UserDefaults
    private var frozenOrder: [String]?
    @Published var rangeStart = Calendar.current.startOfDay(for: Date())
    @Published var rangeEnd = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
    let today = Calendar.current.startOfDay(for: Date())

    init(preferences: UserDefaults = .standard, fixture: CalendarQAFixture? = nil) {
        self.preferences = preferences
        self.sort = TodoSort(rawValue: preferences.string(forKey: "tempo.todo.sort") ?? "") ?? .priority
        if let fixture { scheduleState = ScheduleState(items: fixture.items, blocks: fixture.blocks); return }
        let data: [(String, String, Category, Double, Double, Double, Int?)] = [
            ("project", "Finish CS Project", .study, 180, 0.83, 0.88, 3),
            ("read", "Read Chapter 6", .study, 60, 0.25, 0.68, 0),
            ("email", "Email Professor", .personal, 15, 0.87, 0.55, 0),
            ("midterm", "Midterm Review", .study, 360, 0.40, 0.94, 8),
            ("room", "Clean Room", .personal, 30, 0.19, 0.24, nil),
            ("walk", "Walk by the lake", .health, 45, 0.55, 0.34, nil),
            ("book", "Return library books", .class, 15, 0.79, 0.16, 0),
            ("slides", "Prepare presentation", .class, 120, 0.62, 0.73, 2)
        ]
        items = data.map { id, title, category, minutes, u, i, day in
            TodoItem(id: id, title: title, category: category,
                     deadline: day.map { Calendar.current.date(byAdding: .day, value: $0, to: today)! },
                     plannedMinutes: minutes, urgency: u, importance: i)
        }
        items[0].notes = "Finish implementation and write the project summary."
        items[0].location = "Allen Library"
        items[2].deadline = today.addingTimeInterval(17 * 3600)
        items[2].hasDeadlineTime = true
        for (id, hour, duration) in [("project", 14.0, 120.0), ("midterm", 9.0, 240.0)] {
            schedule(id, start: today.addingTimeInterval(hour * 3600), minutes: duration)
        }
    }
    func select(_ id: String, from source: TodoSelectionSource) {
        if selectedID != id { inspectorMode = .details }
        selectedID = id
        selectionSource = source
    }
    func dismissInspector() { selectedID = nil; inspectorMode = .details }
    func beginPriorityDrag(_ id: String) {
        guard draggingID == nil else { return }
        frozenOrder = sortedVisible.map(\.id)
        draggingID = id
    }
    func commitPriorityDrag(_ id: String, position: PriorityDragPosition) {
        guard draggingID == id, let todo = item(id),
              todo.urgency != position.urgency || todo.importance != position.importance else { return }
        edit(id) { $0.urgency = position.urgency; $0.importance = position.importance }
    }
    func endPriorityDrag() { draggingID = nil; frozenOrder = nil }
    var sortedVisible: [TodoItem] {
        let candidates = visible
        if let frozenOrder = frozenOrder {
            return candidates.sorted {
                (frozenOrder.firstIndex(of: $0.id) ?? Int.max) < (frozenOrder.firstIndex(of: $1.id) ?? Int.max)
            }
        }
        return candidates.sorted { lhs, rhs in
            switch sort {
            case .priority:
                if lhs.attention != rhs.attention { return lhs.attention > rhs.attention }
            case .deadline:
                let left = deadlineOrder(lhs), right = deadlineOrder(rhs)
                if left != right { return left < right }
            }
            return (items.firstIndex(where: { $0.id == lhs.id }) ?? 0) < (items.firstIndex(where: { $0.id == rhs.id }) ?? 0)
        }
    }
    private func deadlineOrder(_ item: TodoItem) -> Date {
        guard let date = item.deadline else { return .distantFuture }
        if item.hasDeadlineTime { return date }
        return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date))!.addingTimeInterval(-1)
    }
    func item(_ id: String) -> TodoItem? { items.first { $0.id == id } }
    func edit(_ id: String, _ change: (inout TodoItem) -> Void) {
        guard !loadFailed, let index = items.firstIndex(where: { $0.id == id }) else { return }
        var next = items[index]
        change(&next)
        next.urgency = min(1, max(0, next.urgency))
        next.importance = min(1, max(0, next.importance))
        if next.isCompleted != items[index].isCompleted {
            next.completionToken = UUID().uuidString
            next.completedAt = next.isCompleted ? Date() : nil
        }
        items[index] = next
    }
    func linked(_ id: String) -> [TimeBlock] { blocks.filter { $0.todoID == id }.sorted { $0.start < $1.start } }
    func scheduled(_ id: String) -> Double { linked(id).reduce(0) { $0 + $1.duration / 60 } }
    func remaining(_ id: String) -> Double { max(0, (item(id)?.plannedMinutes ?? 0) - scheduled(id)) }
    @discardableResult func create(_ title: String, urgency: Double = 0.5, importance: Double = 0.5) -> String? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = UUID().uuidString
        items.append(TodoItem(id: id, title: name, urgency: min(1, max(0, urgency)), importance: min(1, max(0, importance))))
        return id
    }
    func schedule(_ id: String, start: Date, minutes: Double) {
        guard let todo = item(id), minutes.isFinite, minutes > 0 else { return }
        _ = saveBlock(TimeBlock(id: UUID().uuidString, title: todo.title, category: todo.category,
                                start: start, end: start.addingTimeInterval(minutes * 60), todoID: id, trackActual: true))
    }
    func loadCalendarFixture(_ fixture: CalendarQAFixture) {
        guard storage == nil else { return }
        dismissInspector(); onlyUnscheduled = false
        scheduleState = ScheduleState(items: fixture.items, blocks: fixture.blocks)
    }
    var unscheduledCount: Int { scopedItems.filter { scheduled($0.id) == 0 }.count }
    func remainingAllocation(_ id: String) -> Double? {
        item(id)?.plannedMinutes.map { max(0, $0 - scheduled(id)) }
    }
    func block(_ id: String) -> TimeBlock? { blocks.first { $0.id == id } }
    @discardableResult func saveBlock(_ block: TimeBlock, calendar: Calendar = .current) -> Bool {
        guard block.isValid(calendar: calendar), block.todoID == nil || item(block.todoID!) != nil else { return false }
        if let i = blocks.firstIndex(where: { $0.id == block.id }) {
            var edited = block; edited.importProvenance = blocks[i].importProvenance; blocks[i] = edited
        }
        else { blocks.append(block) }
        return true
    }
    func deleteBlock(_ id: String) { blocks.removeAll { $0.id == id } }
    func deleteTodo(_ id: String) {
        guard !loadFailed else { return }
        var next = scheduleState
        next.items.removeAll { $0.id == id }
        next.blocks.removeAll { $0.todoID == id }
        scheduleState = next
        if selectedID == id { dismissInspector() }
        if draggingID == id { endPriorityDrag() }
    }
    var interval: DateInterval {
        let cal = Calendar.current
        switch scope {
        case .today: return DateInterval(start: today, end: cal.date(byAdding: .day, value: 1, to: today)!)
        case .week: return cal.dateInterval(of: .weekOfYear, for: today)!
        case .range:
            let start = cal.startOfDay(for: min(rangeStart, rangeEnd))
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(rangeStart, rangeEnd)))!
            return DateInterval(start: start, end: end)
        }
    }
    var visible: [TodoItem] { scopedItems.filter { !onlyUnscheduled || scheduled($0.id) == 0 } }
    private var scopedItems: [TodoItem] {
        let period = interval
        return items.filter { todo in
            if todo.deadline == nil { return true }
            if let due = todo.deadline, due < period.end && (due >= period.start || !todo.isCompleted) { return true }
            return linked(todo.id).contains { $0.start < period.end && $0.end > period.start }
        }
    }
}

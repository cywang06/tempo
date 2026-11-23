import SwiftUI

enum CalendarScope: String, CaseIterable { case day = "Day", week = "Week", month = "Month" }
struct CalendarEditing: Identifiable {
    var id: String { block.id }
    var block: TimeBlock
    var isNew: Bool
}

@MainActor final class CalendarStore: ObservableObject {
    @Published var scope: CalendarScope = .week
    @Published var reference: Date {
        didSet {
            miniMonth = calendar.dateInterval(of: .month, for: reference)!.start
            if !calendar.isDate(oldValue, inSameDayAs: reference) { cancel() }
        }
    }
    @Published private(set) var miniMonth: Date
    var usesContextPanel: Bool { scope == .day }
    var selectedID: String? { editor.flatMap { $0.isNew ? nil : $0.id } }
    @Published var editor: CalendarEditing? { didSet { if let editor, editor.isNew { preview = editor.block } } }
    private(set) var interactionRevision = 0
    @Published var preview: TimeBlock?
    @Published var anchorID: String?
    @Published var anchor = CGRect(x: 300, y: 170, width: 100, height: 40)
    @Published var recenter = 0
    @Published var overflowDate: Date?
    @Published var lastCategory: Category = .personal
    let calendar: Calendar
    private let clock: () -> Date
    var now: Date { clock() }
    init(calendar: Calendar = .current, clock: @escaping () -> Date = Date.init) {
        let initial = clock()
        self.calendar = calendar; self.clock = clock; reference = initial
        miniMonth = calendar.dateInterval(of: .month, for: initial)!.start
    }
    var pendingWidgetRoute: WidgetRoute?

    func openWidgetDestination(_ route: WidgetRoute, in store: TodoStore) {
        scope = .day
        switch route {
        case .calendarEvent(let id):
            guard let block = store.block(id) else { return }
            reference = calendar.isDate(now, inSameDayAs: block.start) || (block.start <= now && now < block.end)
                ? now : block.start
            inspect(block)
        case .newEvent(let date):
            reference = date ?? now
            newBlock(start: date)
        default: break
        }
        recenter += 1
    }

    var interval: DateInterval {
        calendar.dateInterval(of: scope == .day ? .day : scope == .week ? .weekOfYear : .month, for: reference)!
    }
    var dates: [Date] {
        scope == .month ? CalendarLayout.monthDates(reference, calendar: calendar) : CalendarLayout.dates(from: interval.start, to: interval.end, calendar: calendar)
    }
    func navigate(_ direction: Int, in store: TodoStore? = nil) {
        if let store { saveExisting(in: store) }
        reference = calendar.date(byAdding: scope == .day ? .day : scope == .week ? .weekOfYear : .month, value: direction, to: reference)!
        cancel()
    }
    func today(in store: TodoStore? = nil) {
        if let store { saveExisting(in: store) }
        reference = now; cancel(); recenter += 1
    }
    func browseMonth(_ direction: Int) {
        miniMonth = calendar.date(byAdding: .month, value: direction, to: miniMonth)!
    }
    func selectDay(_ date: Date, in store: TodoStore) {
        saveExisting(in: store); cancel(); reference = date
    }
    func deselect(in store: TodoStore) { saveExisting(in: store); cancel() }
    // Escape reverts pending existing edits before a subsequent Escape deselects.
    @discardableResult func escape(in store: TodoStore) -> Bool {
        if let editing = editor, !editing.isNew, let saved = store.block(editing.id), saved != editing.block {
            editor = CalendarEditing(block: saved, isNew: false)
            return true
        }
        cancel(); return false
    }
    // Native popover dismissal must not discard an invalid existing edit.
    @discardableResult func dismissInspector(in store: TodoStore) -> Bool {
        if let editing = editor, !editing.isNew {
            guard editing.block.isValid(calendar: calendar) else { return false }
            saveExisting(in: store)
        }
        cancel()
        return true
    }
    func commitGesture(_ block: TimeBlock, in store: TodoStore) {
        guard store.block(block.id) != nil, store.saveBlock(block, calendar: calendar) else { return }
        if selectedID == block.id { editor = CalendarEditing(block: block, isNew: false) }
    }
    func cancel() { interactionRevision += 1; editor = nil; preview = nil; overflowDate = nil }
    func newBlock(start: Date? = nil, end: Date? = nil, allDay: Bool = false) {
        let start = start ?? calendar.date(bySettingHour: calendar.component(.hour, from: now), minute: 0, second: 0, of: reference)!
        let first = allDay ? calendar.startOfDay(for: start) : start
        let end = end ?? (allDay ? calendar.date(byAdding: .day, value: 1, to: first)! : first.addingTimeInterval(3600))
        anchorID = nil
        editor = CalendarEditing(block: TimeBlock(id: UUID().uuidString, title: "", category: lastCategory, start: first, end: end, allDay: allDay), isNew: true)
        preview = editor?.block
    }
    func inspect(_ block: TimeBlock, anchor: CGRect? = nil, anchorID: String? = nil) {
        self.anchorID = anchorID
        if let anchor { self.anchor = anchor }; preview = nil; overflowDate = nil
        editor = CalendarEditing(block: block, isNew: false)
    }
    @discardableResult func confirm(in store: TodoStore) -> Bool {
        guard let editing = editor, editing.isNew, store.block(editing.id) == nil,
              store.saveBlock(editing.block, calendar: calendar) else { return false }
        editor = usesContextPanel ? CalendarEditing(block: editing.block, isNew: false) : nil
        preview = nil; return true
    }
    func associate(_ id: String?, in store: TodoStore) {
        guard var editing = editor else { return }
        if id != editing.block.todoID, let id, let todo = store.item(id) {
            editing.block.category = todo.category
            if !editing.block.trackingExplicit && !editing.block.isAllDay { editing.block.trackActual = true }
        }
        editing.block.todoID = id; editor = editing
    }
    func saveExisting(in store: TodoStore) {
        guard let editing = editor, !editing.isNew, store.block(editing.id) != nil else { return }
        _ = store.saveBlock(editing.block, calendar: calendar)
    }
    func refresh() { objectWillChange.send() }
}

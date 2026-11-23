import SwiftUI

@MainActor final class CalendarImportModel: ObservableObject {
    enum Stage { case sources, preview, result }
    struct Row: Identifiable {
        let event: CalendarImportEvent
        let status: ImportDisposition
        var id: String { event.id }
    }
    @Published private(set) var access: CalendarImportAccess = .notDetermined
    @Published private(set) var sources: [ImportCalendarSource] = []
    @Published var selectedSources: Set<String> = []
    @Published var categories: [String: Category] = [:]
    @Published var selectedEvents: Set<String> = []
    @Published var from: Date
    @Published var through: Date
    @Published private(set) var rows: [Row] = []
    @Published private(set) var stage: Stage = .sources
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    @Published private(set) var result: CalendarImportResult?
    private let provider: any AppleCalendarProviding
    let calendar: Calendar
    private var previewInterval: DateInterval?
    private var previewSources: Set<String> = []
    private var generation = 0

    init(provider: any AppleCalendarProviding = CalendarImportModel.defaultProvider(), calendar: Calendar = .current, now: Date = Date()) {
        self.provider = provider; self.calendar = calendar
        from = calendar.startOfDay(for: now)
        through = calendar.date(byAdding: .day, value: 30, to: calendar.startOfDay(for: now))!
    }
    nonisolated static func defaultProvider() -> any AppleCalendarProviding {
        #if CALENDAR_IMPORT_QA
        return CalendarImportQA.provider
        #elseif CALENDAR_VISUAL_QA || TIME_VISUAL_QA
        return SyntheticCalendarProvider(access: .denied, sources: [], events: [])
        #else
        return EventKitCalendarProvider()
        #endif
    }
    func sourceDetail(_ id: String) -> String {
        guard let source = sources.first(where: { $0.id == id }) else { return "Unavailable calendar" }
        let twins = sources.filter { $0.title == source.title && $0.sourceTitle == source.sourceTitle }.sorted { $0.id < $1.id }
        let origin = source.sourceTitle.isEmpty ? "Calendar source" : source.sourceTitle
        return twins.count > 1 ? origin + " · Calendar \(twins.firstIndex(where: { $0.id == id })! + 1)" : origin
    }
    func sourceLabel(_ id: String) -> String {
        guard let source = sources.first(where: { $0.id == id }) else { return "Unavailable calendar" }
        return source.title + " · " + sourceDetail(id)
    }
    func cancel() { generation += 1; busy = false }
    func back() { generation += 1; busy = false; rows = []; selectedEvents = []; result = nil; stage = .sources; error = nil }
    private func check(_ token: Int) throws {
        guard token == generation, !Task.isCancelled else { throw CancellationError() }
    }
    private func requireAccess() async throws {
        access = await provider.authorization()
        guard access == .authorized else { throw access == .restricted ? CalendarImportError.restricted : CalendarImportError.permission }
    }
    func loadSources() async {
        guard !busy else { return }
        let token = generation; busy = true; error = nil
        defer { if token == generation { busy = false } }
        do {
            access = try await provider.requestAccess(); try check(token)
            try await requireAccess(); try check(token)
            let available = try await provider.calendars(); try check(token)
            sources = available
            selectedSources.formIntersection(Set(available.map(\.id)))
            for source in available where categories[source.id] == nil { categories[source.id] = .personal }
        } catch is CancellationError {} catch {
            let latest = await provider.authorization()
            guard token == generation else { return }
            access = latest; self.error = error.localizedDescription
        }
    }
    func preview(in store: TodoStore) async {
        guard !busy else { return }
        let token = generation; busy = true; error = nil
        defer { if token == generation { busy = false } }
        do {
            let interval = try CalendarImportRange.interval(from: from, through: through, calendar: calendar)
            guard !selectedSources.isEmpty else { throw CalendarImportError.sources }
            let chosen = selectedSources
            try await requireAccess(); try check(token)
            let available = try await provider.calendars(); try check(token)
            guard chosen.isSubset(of: Set(available.map(\.id))) else { throw CalendarImportError.sources }
            let fetched = try await provider.events(calendarIDs: chosen, interval: interval); try check(token)
            try await requireAccess(); try check(token)
            guard fetched.count <= 5_000 else { throw CalendarImportError.tooMany }
            let index = CalendarImportIndex(receipts: store.importReceipts, liveIDs: Set(store.blocks.map(\.id)))
            let groups = Dictionary(grouping: fetched.filter { chosen.contains($0.calendarID) && CalendarImportRange.overlaps($0, interval) }, by: \.id)
            rows = groups.values.compactMap { values in
                guard let event = values.first else { return nil }
                let status: ImportDisposition = values.dropFirst().contains(where: { $0 != event }) ? .review("Conflicting source occurrences need review") : index.disposition(event, calendar: calendar)
                return Row(event: event, status: status)
            }.sorted { ($0.event.start, $0.id) < ($1.event.start, $1.id) }
            selectedEvents = Set(rows.filter { $0.status == .ready }.map(\.id))
            previewInterval = interval; previewSources = chosen; stage = .preview
        } catch is CancellationError {} catch {
            let latest = await provider.authorization()
            guard token == generation else { return }
            access = latest; self.error = error.localizedDescription
        }
    }
    func commit(in store: TodoStore) async {
        guard !busy, stage == .preview, let interval = previewInterval else { return }
        let token = generation; busy = true; error = nil
        defer { if token == generation { busy = false } }
        do {
            guard previewSources == selectedSources,
                  try CalendarImportRange.interval(from: from, through: through, calendar: calendar) == interval else { throw CalendarImportError.changed }
            let selection = selectedEvents
            let mapping = categories
            try await requireAccess(); try check(token)
            let available = try await provider.calendars(); try check(token)
            guard previewSources.isSubset(of: Set(available.map(\.id))) else { throw CalendarImportError.sources }
            let refreshed = try await provider.events(calendarIDs: previewSources, interval: interval); try check(token)
            try await requireAccess(); try check(token)
            guard refreshed.count <= 5_000 else { throw CalendarImportError.tooMany }
            guard selection == selectedEvents, mapping == categories else { throw CalendarImportError.changed }
            let currentIndex = CalendarImportIndex(receipts: store.importReceipts, liveIDs: Set(store.blocks.map(\.id)))
            let byID = Dictionary(grouping: refreshed, by: \.id)
            var candidates: [CalendarImportEvent] = []
            var summary = CalendarImportResult()
            for row in rows {
                let currentStatus = currentIndex.disposition(row.event, calendar: calendar)
                if currentStatus == .alreadyImported { summary.alreadyImported += 1; continue }
                if row.status == .alreadyImported && currentStatus == .deleted {
                    summary.skipped += 1; summary.details[row.id] = "Deleted since preview; not recreated"; continue
                }
                guard row.status.selectable else { summary.skipped += 1; summary.details[row.id] = row.status.message; continue }
                guard selection.contains(row.id) else {
                    if row.status == .deleted { summary.skipped += 1; summary.details[row.id] = "Previously deleted; not recreated" }
                    else { summary.deselected += 1 }
                    continue
                }
                guard let current = byID[row.id], !current.isEmpty, current.allSatisfy({ $0 == row.event }),
                      CalendarImportRange.overlaps(row.event, interval), previewSources.contains(row.event.calendarID) else {
                    summary.skipped += 1; summary.details[row.id] = "Event changed or became unavailable; preview again"; continue
                }
                candidates.append(row.event)
            }
            // No await after this point: current TodoStore data and selection commit as one main-actor operation.
            let imported = try store.importCalendarEvents(candidates, categories: mapping,
                allowDeleted: Set(rows.filter { $0.status == .deleted && selection.contains($0.id) }.map(\.id)), calendar: calendar)
            summary.imported = imported.imported; summary.alreadyImported += imported.alreadyImported
            summary.skipped += imported.skipped; summary.details.merge(imported.details, uniquingKeysWith: { _, new in new })
            summary.firstDate = max(interval.start, imported.firstDate ?? rows.first?.event.start ?? interval.start)
            result = summary; stage = .result
        } catch is CancellationError {} catch {
            let latest = await provider.authorization()
            guard token == generation else { return }
            access = latest
            self.error = "Nothing was imported. " + error.localizedDescription + " Retry Import, or preview again."
        }
    }
}

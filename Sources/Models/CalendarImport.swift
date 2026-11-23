import Foundation

enum CalendarImportAccess: String, Sendable { case notDetermined, authorized, denied, restricted }
struct ImportCalendarSource: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    var sourceTitle = ""
    var colorHex: UInt32 = 0x91A691
}

struct ImportProvenance: Codable, Equatable, Sendable {
    var provider = "apple-eventkit"
    var calendarID: String
    var itemID: String
    var eventID: String?
    var externalID: String?
    // Original series occurrence, not the moved exception's effective start.
    var occurrence: Date?
    var occurrenceDay: String? = nil
    var importedAt: Date
    var key: String {
        let parts = [provider, calendarID, itemID, occurrenceDay ?? occurrence.map { String($0.timeIntervalSinceReferenceDate.bitPattern, radix: 16) } ?? "single"]
        return String(data: try! JSONEncoder().encode(parts), encoding: .utf8)!
    }
    var isValid: Bool {
        (occurrenceDay.map { occurrence != nil && $0.range(of: "^[0-9]{1,4}-[0-9]{1,2}-[0-9]{1,2}$", options: .regularExpression) != nil } ?? true) &&
        provider == "apple-eventkit" && !calendarID.isEmpty && !itemID.isEmpty && importedAt.timeIntervalSinceReferenceDate.isFinite &&
        (occurrence?.timeIntervalSinceReferenceDate.isFinite ?? true)
    }
}
struct ImportReceipt: Codable, Equatable {
    var provenance: ImportProvenance
    var blockID: String
}

struct CalendarImportEvent: Equatable, Identifiable, Sendable {
    var calendarID: String
    var itemID: String
    var eventID: String? = nil
    var externalID: String? = nil
    var occurrence: Date? = nil
    var occurrenceDay: String? = nil
    var recurring = false
    var title: String = ""
    var start: Date
    var end: Date
    var allDay = false
    var location = ""
    var notes = ""
    var cancelled = false
    var id: String { provenance(at: .distantPast).key }
    var displayTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Event" : title }
    func provenance(at date: Date) -> ImportProvenance {
        ImportProvenance(calendarID: calendarID, itemID: itemID, eventID: eventID, externalID: externalID,
                         occurrence: recurring ? (occurrence ?? start) : nil, occurrenceDay: recurring && allDay ? occurrenceDay : nil, importedAt: date)
    }
    func validationIssue(calendar: Calendar) -> String? {
        if cancelled { return "Cancelled occurrence" }
        if calendarID.isEmpty || itemID.isEmpty { return "Source identity unavailable" }
        if recurring && occurrence == nil { return "Original recurrence date unavailable — review in Apple Calendar" }
        if !start.timeIntervalSinceReferenceDate.isFinite || !end.timeIntervalSinceReferenceDate.isFinite || end <= start { return "Invalid event dates" }
        if allDay && (start != calendar.startOfDay(for: start) || end != calendar.startOfDay(for: end)) { return "All-day boundaries need review" }
        return nil
    }
    func block(category: Category, importedAt: Date) -> TimeBlock {
        var block = TimeBlock(id: UUID().uuidString, title: displayTitle, category: category, start: start, end: end, allDay: allDay)
        block.location = location; block.notes = notes; block.trackingExplicit = true
        block.importProvenance = provenance(at: importedAt)
        return block
    }
}

enum ImportDisposition: Equatable {
    case ready, alreadyImported, deleted, review(String), invalid(String)
    var message: String {
        switch self {
        case .ready: return "Ready to import"
        case .alreadyImported: return "Already imported · Tempo edits are preserved"
        case .deleted: return "Previously deleted · select to deliberately import a new copy"
        case .review(let reason), .invalid(let reason): return reason
        }
    }
    var selectable: Bool { self == .ready || self == .deleted }
}

struct CalendarImportResult {
    var imported = 0
    var alreadyImported = 0
    var deselected = 0
    var skipped = 0
    var details: [String: String] = [:]
    var firstDate: Date?
}

enum CalendarImportError: LocalizedError {
    case permission, restricted, sources, range, tooMany, unavailable, changed, storage
    var errorDescription: String? {
        switch self {
        case .permission: return "Calendar access is needed to preview events for import. Allow Full Access for Tempo in System Settings → Privacy & Security → Calendars, then retry."
        case .restricted: return "Calendar access is restricted on this Mac. Contact the administrator if you need access."
        case .sources: return "A selected calendar is no longer available. Reload calendars and choose your sources again."
        case .range: return "Choose an inclusive date range of at most 366 calendar days."
        case .tooMany: return "More than 5,000 events were found. Choose fewer calendars or a shorter range; nothing was truncated or imported."
        case .unavailable: return "Calendar events couldn’t be read. Retry the preview. Nothing has been imported."
        case .changed: return "Calendar access or events changed. Preview again before importing."
        case .storage: return "Resolve Tempo’s pending saves or load error before importing. Nothing has been imported."
        }
    }
}

/// EventKit can expose an all-day inclusive end at 23:59:59, while Tempo stores
/// exclusive local midnights. Only this exact representation is converted;
/// arbitrary non-midnight boundaries still fail validation rather than guessing.
enum CalendarImportDates {
    static func exclusiveAllDayEnd(_ end: Date, calendar: Calendar) -> Date {
        guard end.timeIntervalSinceReferenceDate.isFinite,
              let day = calendar.dateInterval(of: .day, for: end),
              day.end.timeIntervalSince(end) == 1 else { return end }
        return day.end
    }
}

enum CalendarImportRange {
    static func interval(from start: Date, through end: Date, calendar: Calendar) throws -> DateInterval {
        let first = calendar.startOfDay(for: start), last = calendar.startOfDay(for: end)
        guard first.timeIntervalSinceReferenceDate.isFinite, last.timeIntervalSinceReferenceDate.isFinite,
              last >= first, let exclusive = calendar.date(byAdding: .day, value: 1, to: last),
              let days = calendar.dateComponents([.day], from: first, to: exclusive).day, days <= 366 else { throw CalendarImportError.range }
        return DateInterval(start: first, end: exclusive)
    }
    static func overlaps(_ event: CalendarImportEvent, _ interval: DateInterval) -> Bool { event.start < interval.end && event.end > interval.start }
}

protocol AppleCalendarProviding: Sendable {
    func authorization() async -> CalendarImportAccess
    func requestAccess() async throws -> CalendarImportAccess
    func calendars() async throws -> [ImportCalendarSource]
    func events(calendarIDs: Set<String>, interval: DateInterval) async throws -> [CalendarImportEvent]
}

struct CalendarImportIndex {
    private var exact: [String: ImportReceipt] = [:]
    private var external: Set<String> = []
    private var itemKinds: [String: Set<Bool>] = [:]
    private var liveIDs: Set<String>
    init(receipts: [ImportReceipt], liveIDs: Set<String>) {
        self.liveIDs = liveIDs
        for receipt in receipts { record(receipt, live: liveIDs.contains(receipt.blockID)) }
    }
    private func joined(_ parts: [String]) -> String { String(data: try! JSONEncoder().encode(parts), encoding: .utf8)! }
    private func itemKey(_ p: ImportProvenance) -> String { joined([p.calendarID, p.itemID]) }
    private func alias(_ p: ImportProvenance) -> String? {
        guard let id = p.externalID, !id.isEmpty else { return nil }
        return joined([p.calendarID, id, p.occurrenceDay ?? p.occurrence.map { String($0.timeIntervalSinceReferenceDate.bitPattern, radix: 16) } ?? "single"])
    }
    mutating func record(_ receipt: ImportReceipt, live: Bool = true) {
        let p = receipt.provenance; exact[p.key] = receipt
        if let key = alias(p) { external.insert(key) }
        itemKinds[itemKey(p), default: []].insert(p.occurrence != nil)
        if live { liveIDs.insert(receipt.blockID) }
    }
    func disposition(_ event: CalendarImportEvent, calendar: Calendar) -> ImportDisposition {
        if let issue = event.validationIssue(calendar: calendar) { return .invalid(issue) }
        let incoming = event.provenance(at: .distantPast)
        if let receipt = exact[incoming.key] { return liveIDs.contains(receipt.blockID) ? .alreadyImported : .deleted }
        if alias(incoming).map({ external.contains($0) }) == true ||
            itemKinds[itemKey(incoming)]?.contains(incoming.occurrence == nil) == true {
            return .review("Source identity changed or collided — review in Apple Calendar; no copy will be imported")
        }
        return .ready
    }
}

import Foundation

/// Value-only, isolated provider. Used explicitly by tests and CALENDAR_IMPORT_QA; never by production.
actor SyntheticCalendarProvider: AppleCalendarProviding {
    var access: CalendarImportAccess
    var sourceValues: [ImportCalendarSource]
    var eventValues: [CalendarImportEvent]
    var requestCount = 0
    var eventReadCount = 0
    var failReads = false
    var failRequests = false
    init(access: CalendarImportAccess = .authorized, sources: [ImportCalendarSource], events: [CalendarImportEvent]) {
        self.access = access; sourceValues = sources; eventValues = events
    }
    func authorization() -> CalendarImportAccess { access }
    func requestAccess() throws -> CalendarImportAccess {
        requestCount += 1
        if failRequests { throw CalendarImportError.unavailable }
        if access == .notDetermined { access = .authorized }
        return access
    }
    func calendars() throws -> [ImportCalendarSource] {
        guard access == .authorized else { throw CalendarImportError.permission }
        if failReads { throw CalendarImportError.unavailable }
        return sourceValues
    }
    func events(calendarIDs: Set<String>, interval: DateInterval) throws -> [CalendarImportEvent] {
        eventReadCount += 1
        guard access == .authorized else { throw CalendarImportError.permission }
        if failReads { throw CalendarImportError.unavailable }
        guard !calendarIDs.isEmpty, calendarIDs.isSubset(of: Set(sourceValues.map(\.id))) else { throw CalendarImportError.sources }
        return eventValues.filter { calendarIDs.contains($0.calendarID) && CalendarImportRange.overlaps($0, interval) }
    }
    func setAccess(_ value: CalendarImportAccess) { access = value }
    func setEvents(_ values: [CalendarImportEvent]) { eventValues = values }
    func setSources(_ values: [ImportCalendarSource]) { sourceValues = values }
    func setRequestFailure(_ value: Bool) { failRequests = value }
    func setReadFailure(_ value: Bool) { failReads = value }
    static func acceptance(now: Date = Date()) -> SyntheticCalendarProvider {
        let cal = Calendar.current
        let day = cal.startOfDay(for: now)
        let start = cal.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
        return SyntheticCalendarProvider(access: .notDetermined,
            sources: [ImportCalendarSource(id: "qa-study", title: "Tempo Import QA", sourceTitle: "Synthetic · no Apple Calendar access"),
                      ImportCalendarSource(id: "qa-other", title: "Tempo Import QA", sourceTitle: "Second synthetic source")],
            events: [CalendarImportEvent(calendarID: "qa-study", itemID: "lecture", title: "QA · Morning study", start: start, end: start.addingTimeInterval(3600)),
                     CalendarImportEvent(calendarID: "qa-study", itemID: "walk", title: "QA · Leave this one out", start: start.addingTimeInterval(7200), end: start.addingTimeInterval(9000)),
                     CalendarImportEvent(calendarID: "qa-study", itemID: "all-day", title: "QA · All-day marker", start: day, end: cal.date(byAdding: .day, value: 1, to: day)!, allDay: true)])
    }
}

#if CALENDAR_IMPORT_QA
enum CalendarImportQA {
    // Even a direct compile with this QA flag cannot use personal Tempo storage.
    static let storageDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("Tempo-Import-QA", isDirectory: true)
    static let provider = SyntheticCalendarProvider.acceptance()
}
#endif

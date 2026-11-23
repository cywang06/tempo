import EventKit
import AppKit

/// This actor owns all EventKit objects. Only immutable value snapshots cross its boundary.
/// Intentionally exposes no EventKit save/remove API and never reads attendees, alarms or attachments.
actor EventKitCalendarProvider: AppleCalendarProviding {
    private let store = EKEventStore()
    func authorization() -> CalendarImportAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .authorized
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        default: return .denied // write-only access cannot preview existing events
        }
    }
    func requestAccess() async throws -> CalendarImportAccess {
        let current = authorization()
        guard current == .notDetermined else { return current }
        do { _ = try await store.requestFullAccessToEvents() }
        catch { throw CalendarImportError.unavailable }
        return authorization()
    }
    private func requireAccess() throws {
        switch authorization() {
        case .authorized: return
        case .restricted: throw CalendarImportError.restricted
        default: throw CalendarImportError.permission
        }
    }
    func calendars() throws -> [ImportCalendarSource] {
        try requireAccess()
        return store.calendars(for: .event).map { source in
            let color = source.cgColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
            let hex = color.map { UInt32($0.redComponent * 255) << 16 | UInt32($0.greenComponent * 255) << 8 | UInt32($0.blueComponent * 255) } ?? 0x91A691
            return ImportCalendarSource(id: source.calendarIdentifier, title: source.title, sourceTitle: source.source.title, colorHex: hex)
        }.sorted { ($0.title, $0.id) < ($1.title, $1.id) }
    }
    func events(calendarIDs: Set<String>, interval: DateInterval) throws -> [CalendarImportEvent] {
        try requireAccess()
        guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
              interval.duration > 0, let maximum = Calendar.current.date(byAdding: .day, value: 366, to: interval.start),
              interval.end <= maximum else { throw CalendarImportError.range }
        guard !calendarIDs.isEmpty else { throw CalendarImportError.sources }
        let available = store.calendars(for: .event)
        let selected = available.filter { calendarIDs.contains($0.calendarIdentifier) }
        guard selected.count == calendarIDs.count else { throw CalendarImportError.sources }
        // The public predicate expands recurring occurrences inside the bounded interval.
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: selected)
        let events = store.events(matching: predicate)
        guard events.count <= 5_000 else { throw CalendarImportError.tooMany }
        try requireAccess()
        return events.compactMap { event in
            guard let start = event.startDate, let rawEnd = event.endDate, let source = event.calendar,
                  calendarIDs.contains(source.calendarIdentifier) else { return nil }
            let end = event.isAllDay ? CalendarImportDates.exclusiveAllDayEnd(rawEnd, calendar: .current) : rawEnd
            guard start < interval.end, end > interval.start else { return nil }
            var day: String? = nil
            if event.isAllDay, let original = event.occurrenceDate {
                var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = .current
                let parts = gregorian.dateComponents([.year, .month, .day], from: original)
                day = "\(parts.year!)-\(parts.month!)-\(parts.day!)"
            }
            return CalendarImportEvent(calendarID: source.calendarIdentifier, itemID: event.calendarItemIdentifier,
                eventID: event.eventIdentifier, externalID: event.calendarItemExternalIdentifier,
                occurrence: event.occurrenceDate, occurrenceDay: day, recurring: event.hasRecurrenceRules || event.isDetached || event.occurrenceDate != nil,
                title: event.title ?? "", start: start, end: end, allDay: event.isAllDay,
                location: event.location ?? "", notes: event.notes ?? "", cancelled: event.status == .canceled)
        }
    }
}

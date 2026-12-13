import Foundation

// A scheduled allocation of time. Completion never implies completion of a future Todo.
enum BlockTiming: Equatable, Codable {
    case timed(start: Date, end: Date)
    // Exclusive calendar-date boundary, not a timed allocation.
    case allDay(start: Date, exclusiveEnd: Date)
    var start: Date { switch self { case let .timed(start, _), let .allDay(start, _): return start } }
    var end: Date { switch self { case let .timed(_, end), let .allDay(_, end): return end } }
}

struct TimeBlock: Identifiable, Equatable, Codable {
    let id: String
    var title: String
    var category: Category
    var timing: BlockTiming
    var completed = false
    var actualSeconds: TimeInterval = 0
    var todoID: String? = nil
    var trackActual = false
    var trackingExplicit = false
    var location = ""
    var notes = ""
    var importProvenance: ImportProvenance? = nil
    var isAllDay: Bool { if case .allDay = timing { return true }; return false }
    var start: Date {
        get { timing.start }
        set { timing = isAllDay ? .allDay(start: newValue, exclusiveEnd: end) : .timed(start: newValue, end: end) }
    }
    var end: Date {
        get { timing.end }
        set { timing = isAllDay ? .allDay(start: start, exclusiveEnd: newValue) : .timed(start: start, end: newValue) }
    }
    var duration: TimeInterval { isAllDay ? 0 : max(0, end.timeIntervalSince(start)) }
    init(id: String, title: String, category: Category, start: Date, end: Date,
         completed: Bool = false, actualSeconds: TimeInterval = 0, todoID: String? = nil,
         allDay: Bool = false, trackActual: Bool = false) {
        self.id = id; self.title = title; self.category = category
        timing = allDay ? .allDay(start: start, exclusiveEnd: end) : .timed(start: start, end: end)
        self.completed = completed; self.actualSeconds = actualSeconds; self.todoID = todoID
        self.trackActual = trackActual
    }
    func scheduled(in interval: DateInterval) -> TimeInterval {
        isAllDay ? 0 : max(0, min(end, interval.end).timeIntervalSince(max(start, interval.start)))
    }
    // Persisted boundaries are absolute instants. A local midnight in the calendar
    // that created an all-day block may be another time of day after travel.
    var hasValidTitleAndInterval: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        start.timeIntervalSinceReferenceDate.isFinite && end.timeIntervalSinceReferenceDate.isFinite && end > start
    }
    func isValid(calendar: Calendar) -> Bool {
        hasValidTitleAndInterval &&
        (!isAllDay || (start == calendar.startOfDay(for: start) && end == calendar.startOfDay(for: end)))
    }
}

enum Category: String, CaseIterable, Codable {
    case study = "Study", personal = "Personal", health = "Health", `class` = "Class"
    var symbol: String {
        switch self {
        case .study: return "sparkle"
        case .personal: return "cup.and.saucer"
        case .health: return "figure.run"
        case .class: return "book.closed"
        }
    }
}

struct TimerSession {
    let blockID: String
    var accumulated: TimeInterval
    var resumedAt: Date?
    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (resumedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
}

enum TimeText {
    static func clock(_ seconds: TimeInterval) -> String {
        let n = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
    }
    static func duration(_ seconds: TimeInterval) -> String {
        let m = max(0, Int(seconds / 60))
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }
    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
    static func range(_ block: TimeBlock) -> String { "\(time(block.start)) – \(time(block.end))" }
}

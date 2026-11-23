import Foundation
import OSLog

struct WidgetSnapshot: Codable, Equatable {
    static let filename = "tempo-widget-v1.json"
    static let kinds = ["tempo.now", "tempo.todo", "tempo.time", "tempo.hub"]
    let version: Int
    let generated: Date
    let validUntil: Date
    let timeZone: String
    let day: DateInterval
    let events: [Event]
    let tasks: [Task]
    var completedTasks: [Task]? = nil
    let time: TimeSummary

    struct Event: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let category: String
        let start: Date
        let end: Date
        let allDay: Bool
    }
    struct Task: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let deadline: Date?
        let hasDeadlineTime: Bool
        let priority: String
        let urgency: Double
        let importance: Double
        var completionToken: String? = nil
    }
    struct TodoRow: Identifiable {
        var id: String { task.id }
        let task: Task
        let completed: Bool
    }

    /// Reserve a place for the most recent completion even in a Medium widget.
    func todoRows(large: Bool, interactive: Bool) -> [TodoRow] {
        let done = interactive ? Array((completedTasks ?? []).prefix(large ? 2 : 1)) : []
        let open = tasks.prefix((large ? 5 : 2) - done.count)
        return open.map { TodoRow(task: $0, completed: false) } + done.map { TodoRow(task: $0, completed: true) }
    }

    struct TimeSummary: Codable, Equatable {
        let actual: Double
        let scheduled: Double
        let planned: Double
        let covered: Double
        let categories: [CategoryTotal]
        let focus: Focus?
        var controlToken: String? = nil
    }
    struct CategoryTotal: Codable, Equatable, Identifiable {
        var id: String { name }
        let name: String
        let seconds: Double
    }
    struct Focus: Codable, Equatable {
        let id: String
        let title: String
        let running: Bool
        let confirmedSeconds: Double
        var runningSince: Date? = nil
        var checkpoint: Date? = nil

        func estimate(at date: Date) -> ClosedRange<Date>? {
            guard running, let runningSince, let checkpoint,
                  confirmedSeconds.isFinite, confirmedSeconds >= 0 else { return nil }
            let start = runningSince.addingTimeInterval(-confirmedSeconds)
            let end = checkpoint.addingTimeInterval(90)
            guard start.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
                  start <= end, date < end else { return nil }
            return start...end
        }
    }

    enum ReadFailure: String, Error, Equatable {
        case containerUnavailable, notInitialized, fileReadFailed, invalidPayload
        case incompatibleSchema, timeZoneChanged, clockChanged, stale

        var message: String {
            switch self {
            case .containerUnavailable: return "Shared widget storage is unavailable."
            case .notInitialized: return "Open Tempo to set up widget data."
            case .fileReadFailed: return "The widget couldn’t read its data."
            case .invalidPayload: return "Widget data couldn’t be decoded."
            case .incompatibleSchema: return "Widget data needs a compatible Tempo version."
            case .timeZoneChanged, .clockChanged: return "Open Tempo to refresh local time."
            case .stale: return "Open Tempo to refresh expired widget data."
            }
        }
    }

    static let logger = Logger(subsystem: "local.tempo.widgets", category: "snapshot")

    static func read(from directory: URL?, at date: Date? = nil,
                     calendar: Calendar) -> Result<Self, ReadFailure> {
        guard let directory else { return .failure(.containerUnavailable) }
        let file = directory.appendingPathComponent(filename)
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            logger.info("Snapshot not initialized")
            return .failure(.notInitialized)
        } catch {
            let error = error as NSError
            logger.error("Snapshot read failed: domain=\(error.domain, privacy: .public) code=\(error.code, privacy: .public)")
            return .failure(.fileReadFailed)
        }
        let decoder = JSONDecoder()
        struct Header: Decodable { let version: Int }
        guard let header = try? decoder.decode(Header.self, from: data) else { return .failure(.invalidPayload) }
        guard header.version == 1 else {
            logger.error("Unsupported snapshot schema=\(header.version, privacy: .public)")
            return .failure(.incompatibleSchema)
        }
        guard let snapshot = try? decoder.decode(Self.self, from: data) else { return .failure(.invalidPayload) }
        // Sample the clock after the atomic read so a simultaneous publication is not seen as future data.
        let date = date ?? Date()
        let age = date.timeIntervalSince(snapshot.generated)
        logger.info("Decoded schema=\(snapshot.version, privacy: .public) ageSeconds=\(age, privacy: .public) bytes=\(data.count, privacy: .public)")
        guard snapshot.timeZone == calendar.timeZone.identifier else { return .failure(.timeZoneChanged) }
        guard age >= 0 else { return .failure(.clockChanged) }
        guard date < snapshot.validUntil else { return .failure(.stale) }
        return .success(snapshot)
    }

    func events(on day: DateInterval) -> [Event] {
        events.filter { $0.start < day.end && $0.end > day.start }
    }
    func current(at date: Date, on day: DateInterval) -> [Event] {
        events(on: day).filter { !$0.allDay && $0.start <= date && date < $0.end }
    }
    func upcoming(after date: Date, on day: DateInterval) -> [Event] {
        events(on: day).filter { !$0.allDay && $0.start > date }
    }
    func transitions(after date: Date, calendar: Calendar) -> [Date] {
        guard let today = calendar.dateInterval(of: .day, for: date) else { return [] }
        let end = min(today.end, validUntil)
        return Set(events(on: today).filter { !$0.allDay }.flatMap { [$0.start, $0.end] })
            .filter { $0 > date && $0 < end }.sorted() + [end]
    }

    static func container(role: String, bundle: Bundle = .main) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: "TempoWidgetGroup") as? String,
              !group.isEmpty else {
            logger.error("\(role, privacy: .public): App Group is not configured")
            return nil
        }
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            logger.error("\(role, privacy: .public): App Group denied or unavailable, group=\(group, privacy: .public)")
            return nil
        }
        logger.info("\(role, privacy: .public): resolved group=\(group, privacy: .public) path=\(url.path, privacy: .private)")
        return url
    }
}

enum WidgetRoute: Equatable {
    case today, calendarEvent(String), newEvent(Date?), todoList, todo(String), newTodo, focus, time

    func url(scheme: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        switch self {
        case .today: parts.host = "today"
        case .calendarEvent(let id): parts.host = "event"; parts.queryItems = [.init(name: "id", value: id)]
        case .newEvent(let date):
            parts.host = "new-event"
            if let date { parts.queryItems = [.init(name: "at", value: String(date.timeIntervalSince1970))] }
        case .todoList: parts.host = "todos"
        case .todo(let id): parts.host = "todo"; parts.queryItems = [.init(name: "id", value: id)]
        case .newTodo: parts.host = "new-todo"
        case .focus: parts.host = "focus"
        case .time: parts.host = "time"
        }
        return parts.url
    }

    init?(url: URL, scheme: String) {
        guard url.absoluteString.utf8.count <= 4096,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.path.isEmpty, parts.fragment == nil,
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        let items = parts.queryItems ?? []
        if parts.host == "todo" || parts.host == "event" {
            guard items.count == 1, items[0].name == "id", let id = items[0].value,
                  !id.isEmpty, id.utf8.count <= 512, id.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            self = parts.host == "todo" ? .todo(id) : .calendarEvent(id)
            return
        }
        if parts.host == "new-event", items.count == 1 {
            guard items[0].name == "at", let raw = items[0].value, let seconds = Double(raw),
                  (0...4_102_444_800).contains(seconds) else { return nil }
            self = .newEvent(Date(timeIntervalSince1970: seconds))
            return
        }
        guard items.isEmpty else { return nil }
        switch parts.host {
        case "today": self = .today
        case "new-event": self = .newEvent(nil)
        case "todos": self = .todoList
        case "new-todo": self = .newTodo
        case "focus": self = .focus
        case "time": self = .time
        default: return nil
        }
    }
}

/// Fixed elapsed-time geometry, including when the next three hours cross DST or midnight.
struct WidgetNowWindow {
    let interval: DateInterval
    let events: [WidgetSnapshot.Event]
    let live: [WidgetSnapshot.Event]
    let upcoming: [WidgetSnapshot.Event]

    init(snapshot: WidgetSnapshot, now: Date) {
        interval = DateInterval(start: now, duration: 3 * 3600)
        let timed = snapshot.events.filter { !$0.allDay && $0.end > now }.sorted {
            ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id)
        }
        events = timed.filter { $0.start < now.addingTimeInterval(10800) }
        live = timed.filter { $0.start <= now }
        upcoming = timed.filter { $0.start > now }
    }

    func fraction(_ instant: Date) -> Double {
        min(1, max(0, instant.timeIntervalSince(interval.start) / interval.duration))
    }

    var ticks: [Date] {
        (0...6).map { interval.start.addingTimeInterval(Double($0) * 1800) }
    }

    /// Refresh the rolling window at bounded five-minute steps and real event boundaries.
    static func timelineDates(snapshot: WidgetSnapshot, now: Date) -> [Date] {
        let end = min(snapshot.validUntil, now.addingTimeInterval(3600))
        let steps = stride(from: 300.0, through: end.timeIntervalSince(now), by: 300).map { now.addingTimeInterval($0) }
        let boundaries = snapshot.events.filter { !$0.allDay }.flatMap { [$0.start, $0.end] }
            .filter { $0 > now && $0 <= end }
        return Set([now, end] + steps + boundaries).sorted()
    }
}

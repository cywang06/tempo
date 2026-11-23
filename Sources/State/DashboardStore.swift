import SwiftUI
import Combine
import AppKit

@MainActor
final class DashboardStore: ObservableObject {
    @Published var blocks = DemoDay.blocks()
    @Published var session: TimerSession?
    @Published var now = DemoDay.initialNow
    @Published var selectedID: String?
    @Published var navigation = "Today"
    @Published private(set) var focused = false
    @Published private(set) var isFinishing = false
    @Published var hoveredID: String?
    private var completionToken = UUID()
    private var anchor = Date()
    private var ticker: Timer?
    private var observers: [NSObjectProtocol] = []
    private var shared: TodoStore?
    private let clock: () -> Date
    private let monotonic: () -> TimeInterval
    private var lastWall: Date?
    private var lastMonotonic: TimeInterval?
    func refresh() {
        now = clock()
        let tick = monotonic()
        if let wall = lastWall, let prior = lastMonotonic,
           abs(now.timeIntervalSince(wall) - (tick - prior)) > 2,
           shared?.activeSession?.runningSince != nil {
            // A discontinuity cannot be attributed precisely: retain confirmed segments only.
            if var active = shared?.activeSession {
                active.runningSince = nil
                shared?.updateSession(active)
                session = TimerSession(blockID: active.displayID, accumulated: active.duration, resumedAt: nil)
                recovered = true
            }
        }
        lastWall = now; lastMonotonic = tick
        synchronize()
        if let active = shared?.activeSession, active.runningSince != nil,
           now.timeIntervalSince(active.checkpoint) >= 30 { checkpoint(at: now) }
    }
    func observedSleep() { checkpoint(at: clock(), pause: true); recovered = true }
    func checkpoint(at date: Date, pause: Bool = false) {
        guard let shared, var active = shared.activeSession else { return }
        if let start = active.runningSince, date < start { active.runningSince = nil }
        active.pause(at: date)
        if !pause && session?.resumedAt != nil { active.runningSince = date }
        shared.updateSession(active)
        session = TimerSession(blockID: active.displayID, accumulated: active.duration, resumedAt: active.runningSince)
    }
    private var subscription: AnyCancellable?
    @Published private(set) var recovered = false
    func connect(to store: TodoStore) {
        guard shared == nil else { return }
        shared = store; now = clock(); session = nil
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.observedSleep() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in if let self { self.checkpoint(at: self.clock()) } }
        })
        for name in [NSApplication.didBecomeActiveNotification, Notification.Name.NSSystemClockDidChange, Notification.Name.NSSystemTimeZoneDidChange, Notification.Name.NSCalendarDayChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshPresentation() }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshPresentation() }
        })
        if var active = store.activeSession {
            // Checkpoint is the last confirmed boundary, never count app downtime.
            active.pause(at: active.checkpoint)
            store.updateSession(active); recovered = true
            session = TimerSession(blockID: active.displayID, accumulated: active.duration, resumedAt: nil)
        }
        synchronize()
        subscription = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor [weak self] in self?.synchronize() }
        }
    }
    private func synchronize() {
        guard let shared else { return }
        let day = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        blocks = shared.blocks.filter { $0.start < end && $0.end > day }
        if let active = shared.activeSession, let block = active.block,
           !blocks.contains(where: { $0.id == block.id }) { blocks.append(block) }
    }

    init(ticking: Bool = true, demo: Bool = true, clock: @escaping () -> Date = Date.init, monotonic: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.demoMode = demo
        self.monotonic = monotonic
        self.clock = clock
        if demo { session = TimerSession(blockID: "deep-work", accumulated: 5077, resumedAt: now) }
        else { blocks = []; now = clock(); session = nil }
        if ticking {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if self.isDemo { self.now = DemoDay.initialNow.addingTimeInterval(Date().timeIntervalSince(self.anchor)) } else { self.refresh() }
                }
            }
        }
    }
    deinit { ticker?.invalidate() }
    var isDemo: Bool { shared == nil && demoMode }
    private let demoMode: Bool
    var day: Date { isDemo ? DemoDay.day : now }
    var dayStart: Date { isDemo ? DemoDay.start : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: now)! }
    var dayEnd: Date { isDemo ? DemoDay.end : Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: now)! }
    var live: TimeBlock? { blocks.first { $0.id == session?.blockID } }
    var upcoming: [TimeBlock] { blocks.filter { !$0.completed && $0.id != session?.blockID }.sorted { $0.start < $1.start } }
    var completed: [TimeBlock] { blocks.filter(\.completed) }
    // Schedule phases describe wall time, independently of tracking and completion.
    var timedBlocks: [TimeBlock] { blocks.filter { !$0.isAllDay }.sorted { $0.start < $1.start } }
    var scheduledPast: [TimeBlock] { timedBlocks.filter { $0.end <= now } }
    var scheduledLive: [TimeBlock] { timedBlocks.filter { $0.start <= now && now < $0.end } }
    var scheduledFuture: [TimeBlock] { timedBlocks.filter { $0.start > now } }
    func refreshPresentation() { refresh() }
    var elapsed: TimeInterval { session?.elapsed(at: now) ?? 0 }
    var paused: Bool { session?.resumedAt == nil }
    var planned: TimeInterval {
        let interval = Calendar.current.dateInterval(of: .day, for: day)!
        return blocks.reduce(0) { $0 + $1.scheduled(in: interval) }
    }
    var free: TimeInterval { freeIntervals.reduce(0) { $0 + $1.duration } }
    var remainingFree: TimeInterval {
        freeIntervals.reduce(0) { total, interval in
            total + max(0, interval.end.timeIntervalSince(max(now, interval.start)))
        }
    }
    var nextOpenWindow: DateInterval? {
        guard let interval = freeIntervals.first(where: { $0.end > now }) else { return nil }
        return DateInterval(start: max(now, interval.start), end: interval.end)
    }
    var insightTitle: String {
        guard let interval = nextOpenWindow else { return "No open windows ahead" }
        return interval.start <= now ? "Open time now" : "Next open window"
    }
    var insightDetail: String {
        guard let interval = nextOpenWindow else { return "Within your 9 AM–9 PM day" }
        return "\(TimeText.time(interval.start)) – \(TimeText.time(interval.end)) · \(TimeText.duration(interval.duration))"
    }
    var plannedProgress: Double {
        guard let block = live, block.duration > 0 else { return 0 }
        return min(1, max(0, elapsed / block.duration))
    }
    var plannedTimeStatus: String {
        guard let block = live else { return "" }
        if elapsed > block.duration { return "+\(TimeText.duration(elapsed - block.duration)) over planned" }
        return "\(TimeText.duration(block.duration - elapsed)) remaining"
    }
    func togglePause() {
        if let shared, var active = shared.activeSession {
            if active.runningSince != nil { active.pause(at: now) } else { active.runningSince = now; active.checkpoint = now; recovered = false }
            shared.updateSession(active)
            session = TimerSession(blockID: active.displayID, accumulated: active.duration, resumedAt: active.runningSince)
            return
        }
        guard !isFinishing else { return }
        guard var current = session else { return }
        if current.resumedAt != nil {
            current.accumulated = current.elapsed(at: now)
            current.resumedAt = nil
        } else { current.resumedAt = now }
        session = current
    }
    func finish() {
        if let shared, var active = shared.activeSession {
            active.pause(at: now); guard shared.finishSession(active) else { return }
            session = nil; focused = false; isFinishing = false; recovered = false; synchronize(); return
        }
        guard let current = session, let index = blocks.firstIndex(where: { $0.id == current.blockID }) else { return }
        blocks[index].actualSeconds = current.elapsed(at: now)
        blocks[index].completed = true
        session = nil
        focused = false
        isFinishing = false
        hoveredID = nil
        completionToken = UUID()
    }
    func setFocus(_ value: Bool) {
        guard !value || (live != nil && !isFinishing) else { return }
        focused = value
    }
    // Freeze the measured session at the click, acknowledge, then move its existing view upward.
    func finishAnimated(reduceMotion: Bool) async {
        if shared != nil { checkpoint(at: now, pause: true); finish(); return }
        guard var current = session, !isFinishing else { return }
        let token = UUID()
        completionToken = token
        current.accumulated = current.elapsed(at: now)
        current.resumedAt = nil
        session = current
        isFinishing = true
        if !reduceMotion { try? await Task.sleep(nanoseconds: 260_000_000) }
        guard completionToken == token else { return }
        withAnimation(.timingCurve(0.22, 0.7, 0.2, 1, duration: reduceMotion ? 0 : 0.65)) {
            finish()
        }
    }
    // The complement of occupied intervals: free time uses the same scale as scheduled time.
    var freeIntervals: [DateInterval] {
        var cursor = dayStart
        var result: [DateInterval] = []
        for block in blocks.filter({ !$0.isAllDay }).sorted(by: { $0.start < $1.start }) {
            let start = max(dayStart, min(block.start, dayEnd))
            if start > cursor { result.append(DateInterval(start: cursor, end: start)) }
            cursor = max(cursor, min(block.end, dayEnd))
        }
        if cursor < dayEnd { result.append(DateInterval(start: cursor, end: dayEnd)) }
        return result
    }
    var activePersistentSession: PersistentSession? { shared?.activeSession }
    func startStandalone(title: String, category: Category, todoID: String?, widgetStartToken: String? = nil) {
        guard let shared, !shared.loadFailed, shared.activeSession == nil else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = StandaloneSession(title: trimmed.isEmpty ? "Focus Session" : trimmed,
                                        category: category, todoID: todoID.flatMap { shared.item($0) == nil ? nil : $0 })
        let active = PersistentSession(block: nil, standalone: details, runningSince: now, widgetStartToken: widgetStartToken, checkpoint: now)
        shared.updateSession(active)
        session = TimerSession(blockID: active.displayID, accumulated: 0, resumedAt: now)
        recovered = false
    }
    func start(_ block: TimeBlock) {
        if let shared {
            guard shared.activeSession == nil, block.trackActual, !block.isAllDay, !block.completed else { return }
            let active = PersistentSession(block: block, runningSince: now, checkpoint: now)
            shared.updateSession(active)
            session = TimerSession(blockID: block.id, accumulated: 0, resumedAt: now); return
        }
        guard session == nil, let stored = blocks.first(where: { $0.id == block.id }), !stored.completed else { return }
        session = TimerSession(blockID: block.id, accumulated: 0, resumedAt: now)
    }
    func reset() {
        guard isDemo else { return }
        blocks = DemoDay.blocks()
        now = DemoDay.initialNow
        anchor = Date()
        session = TimerSession(blockID: "deep-work", accumulated: 5077, resumedAt: now)
        selectedID = nil
        focused = false
        isFinishing = false
        hoveredID = nil
        completionToken = UUID()
    }
}

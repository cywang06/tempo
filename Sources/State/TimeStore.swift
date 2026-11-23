import SwiftUI
import Combine

@MainActor final class TimeStore: ObservableObject {
    private var shared: TodoStore?
    private var subscription: AnyCancellable?
    private var localEntries: [TimeEntry] = []
    var entries: [TimeEntry] {
        get { shared?.actualEntries ?? localEntries }
        set { if let shared { shared.actualEntries = newValue } else { localEntries = newValue }; objectWillChange.send() }
    }
    func connect(to store: TodoStore) {
        shared = store
        subscription = store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        objectWillChange.send()
    }
    @Published var scope: TimeScope = .today
    @Published var selectedDay: Date
    @Published var lens: TimeLens = .category
    @Published var rangeStart: Date
    @Published var rangeEnd: Date
    @Published var rangeSelection: RangeSelection = .complete
    @Published var rangeMonth: Date
    @Published var returnScope: TimeScope?
    @Published var selectedID: String?
    @Published var composing = false
    @Published var hoveredGroup: String?
    @Published private(set) var scrollRequest = TimeScrollRequest()
    private func requestScroll(_ destination: TimeScrollRequest.Destination = .overview) {
        scrollRequest = TimeScrollRequest(revision: scrollRequest.revision + 1, destination: destination)
    }
    private let clock: () -> Date
    var now: Date { clock() }
    func refreshClock() { objectWillChange.send() }
    var today: Date { calendar.startOfDay(for: now) }
    private var localBlocks: [TimeBlock]
    var blocks: [TimeBlock] { shared?.blocks ?? localBlocks }
    let calendar: Calendar

    init(today: Date? = nil, calendar: Calendar = .current, clock: (() -> Date)? = nil, fixture: TimeQAFixture? = nil) {
        self.calendar = calendar
        self.clock = clock ?? today.map { fixed in { fixed } } ?? { Date() }
        let base = calendar.startOfDay(for: clock?() ?? today ?? Date())
        self.selectedDay = fixture?.referenceDate ?? base
        rangeMonth = calendar.dateInterval(of: .month, for: base)!.start
        rangeStart = base
        rangeEnd = base
        func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)! }
        localBlocks = fixture?.blocks ?? [
            TimeBlock(id: "time-study-am", title: "CS Project", category: .study, start: at(9), end: at(10, 30), todoID: "project"),
            TimeBlock(id: "time-class", title: "Seminar", category: .class, start: at(13), end: at(14, 30)),
            TimeBlock(id: "time-study-pm", title: "Project implementation", category: .study, start: at(15), end: at(16, 30), todoID: "project"),
            TimeBlock(id: "time-health", title: "Gym & walk", category: .health, start: at(17), end: at(19))
        ]
        entries = fixture?.entries ?? [
            TimeEntry(title: "CS Project", start: at(9, 8), end: at(10, 22), category: .study, source: .timer, todoID: "project", timeBlockID: "time-study-am"),
            TimeEntry(title: "Seminar reading", start: at(10, 41), end: at(11, 11), category: .class),
            TimeEntry(title: "Lunch", start: at(12, 16), end: at(12, 58), category: .personal),
            TimeEntry(title: "Seminar", start: at(13, 10), end: at(14, 35), category: .class, source: .timer, timeBlockID: "time-class"),
            TimeEntry(title: "Project implementation", start: at(15), end: at(16, 26), category: .study, source: .timer, todoID: "project", timeBlockID: "time-study-pm"),
            TimeEntry(title: "Gym & walk", start: at(17, 15), end: at(18, 20), category: .health, source: .timer, timeBlockID: "time-health"),
            TimeEntry(title: "Dinner with friends", start: at(19, 20), end: at(20, 18), category: .personal)
        ]
    }
    enum RangeSelection: Equatable { case complete, start, end(Date) }
    func inspect(_ day: Date) {
        if scope != .today { returnScope = scope }
        selectedDay = calendar.startOfDay(for: day); scope = .today; dismiss(); requestScroll()
    }
    func switchScope(_ newScope: TimeScope) {
        scope = newScope; returnScope = nil; hoveredGroup = nil; dismiss(); requestScroll()
    }
    func returnToCalendar() {
        guard let origin = returnScope else { return }
        scope = origin; returnScope = nil; dismiss(); requestScroll(origin == .range ? .rangeCalendar : .overview)
    }
    func resetToToday() {
        if scope == .range { rangeMonth = calendar.dateInterval(of: .month, for: today)!.start }
        else { selectedDay = today }
        returnScope = nil; dismiss(); requestScroll()
    }
    func cancelRangeSelection() { rangeSelection = .complete }
    var rangeSelectionLabel: String {
        switch rangeSelection {
        case .complete: return rangeLabel
        case .start: return "Select a start date"
        case .end(let start): return "Starting \(start.formatted(.dateTime.month(.abbreviated).day().year()))"
        }
    }
    func beginRangeSelection() { rangeSelection = .start; dismiss() }
    func selectRangeDate(_ date: Date) {
        let day = calendar.startOfDay(for: date)
        switch rangeSelection {
        case .complete: inspect(day)
        case .start: rangeSelection = .end(day)
        case .end(let start):
            rangeStart = min(start, day); rangeEnd = max(start, day); rangeSelection = .complete; requestScroll()
        }
    }
    func navigate(_ direction: Int) {
        returnScope = nil
        if scope == .range {
            rangeMonth = calendar.date(byAdding: .month, value: direction, to: rangeMonth)!
        } else {
            let component: Calendar.Component = scope == .today ? .day : (scope == .week ? .weekOfYear : .month)
            selectedDay = calendar.date(byAdding: component, value: direction, to: selectedDay)!
        }
        dismiss()
        if scope != .range { requestScroll() }
    }
    func analysis(in interval: DateInterval) -> TimeAnalysis {
        TimeAnalysis(interval: interval, entries: entries, blocks: blocks, calendar: calendar)
    }
    var week: TimeWeekComparison {
        TimeWeekComparison(interval: calendar.dateInterval(of: .weekOfYear, for: selectedDay)!, entries: entries, blocks: blocks, calendar: calendar, now: now)
    }
    var recent: TimeAnalysis { analysis(in: TimeAnalysis.recentInterval(ending: selectedDay, calendar: calendar)) }
    var difference: TimeDifference { analysis(in: interval).difference }
    func monthDays(_ month: Date) -> [TimeDay] { analysis(in: calendar.dateInterval(of: .month, for: month)!).days }
    var rangeLabel: String {
        "\(min(rangeStart, rangeEnd).formatted(.dateTime.month(.abbreviated).day().year())) – \(max(rangeStart, rangeEnd).formatted(.dateTime.month(.abbreviated).day().year()))"
    }
    var interval: DateInterval {
        TimeReviewPeriod.resolve(scope: scope, reference: selectedDay, rangeStart: rangeStart, rangeEnd: rangeEnd, calendar: calendar)
    }
    var overview: TimeOverviewSnapshot {
        TimeOverviewSnapshot(period: TimeReviewPeriod(interval: interval, now: now), entries: entries, blocks: blocks, calendar: calendar)
    }
    var days: [TimeDay] { analysis(in: interval).days }
    var visible: [TimeEntry] { entries.filter { $0.duration(in: interval) > 0 }.sorted { $0.start < $1.start } }
    var actual: TimeInterval { analysis(in: interval).actual }
    var scheduled: TimeInterval { analysis(in: interval).scheduled }
    var untracked: TimeInterval { days.reduce(0) { $0 + $1.untracked } }
    func group(_ entry: TimeEntry) -> String { lens == .category ? entry.category.rawValue : (entry.timeBlockID == nil ? "Unlinked" : "Linked") }
    var groups: [(name: String, seconds: TimeInterval)] {
        let facts = analysis(in: interval)
        if lens == .category { return facts.categories }
        return [("Linked", facts.scheduledActual), ("Unlinked", facts.unscheduledActual)].filter { $0.1 > 0 }
    }
    func update(_ id: String, _ edit: (inout TimeEntry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var changed = entries[i]; edit(&changed)
        guard changed.end > changed.start else { return }
        entries[i] = changed
    }
    func dismiss() { selectedID = nil; composing = false }
}

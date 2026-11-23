import Foundation

struct TimeEntry: Identifiable, Equatable, Codable {
    var id = UUID().uuidString
    var title: String
    var start: Date
    var end: Date
    var category: Category
    var source: Source = .manual
    var todoID: String? = nil
    var timeBlockID: String? = nil
    enum Source: String, Codable { case timer = "Timer", manual = "Manual" }
    var sessionID: String? = nil
    var activeSegments: [DateInterval]? = nil
    var intervals: [DateInterval] { activeSegments ?? [DateInterval(start: start, end: max(start, end))] }
    var duration: TimeInterval { intervals.reduce(0) { $0 + $1.duration } }
    func duration(in interval: DateInterval) -> TimeInterval {
        intervals.reduce(0) { $0 + max(0, min($1.end, interval.end).timeIntervalSince(max($1.start, interval.start))) }
    }
}

enum TimeScope: String, CaseIterable { case today = "Today", week = "Week", month = "Month", range = "Range" }
enum TimeLens: String, CaseIterable { case category = "Category", planning = "Planning" }

struct TimeDay: Identifiable {
    let interval: DateInterval
    let entries: [TimeEntry]
    let blocks: [TimeBlock]
    var id: Date { interval.start }
    var actual: TimeInterval { entries.reduce(0) { $0 + $1.duration(in: interval) } }
    var scheduled: TimeInterval {
        blocks.reduce(0) { $0 + $1.scheduled(in: interval) }
    }
    // Coverage is the union of intervals, so overlapping records never make unknown time negative.
    var covered: TimeInterval {
        let spans = entries.flatMap(\.intervals).filter { $0.end > interval.start && $0.start < interval.end }.map {
            DateInterval(start: max($0.start, interval.start), end: min($0.end, interval.end))
        }.sorted { $0.start < $1.start }
        var end = interval.start
        var total: TimeInterval = 0
        for span in spans { total += max(0, span.end.timeIntervalSince(max(end, span.start))); end = max(end, span.end) }
        return total
    }
    var untracked: TimeInterval { max(0, interval.duration - covered) }
}

/// One factual vocabulary shared by the day summary and every calendar cell.
struct TimeDifference {
    let actual: TimeInterval
    let scheduled: TimeInterval
    var value: String {
        if actual == 0 && scheduled == 0 { return "No record" }
        if actual == scheduled { return "On schedule" }
        if scheduled == 0 { return TimeText.duration(actual) }
        return "\(actual > scheduled ? "+" : "−")\(TimeText.duration(abs(actual - scheduled)))"
    }
    var detail: String {
        if actual == scheduled { return "" }
        return scheduled == 0 ? "unscheduled" : "from schedule"
    }
    var description: String { [value, detail].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// A value snapshot of facts. No cached totals or duplicate record storage.
struct TimeAnalysis {
    let interval: DateInterval
    let entries: [TimeEntry]
    let blocks: [TimeBlock]
    let calendar: Calendar
    var actual: TimeInterval { entries.reduce(0) { $0 + $1.duration(in: interval) } }
    var scheduled: TimeInterval { TimeDay(interval: interval, entries: entries, blocks: blocks).scheduled }
    var scheduledActual: TimeInterval { entries.filter { $0.timeBlockID != nil }.reduce(0) { $0 + $1.duration(in: interval) } }
    var unscheduledActual: TimeInterval { actual - scheduledActual }
    var categories: [(name: String, seconds: TimeInterval)] {
        Category.allCases.map { category in
            (category.rawValue, entries.filter { $0.category == category }.reduce(0) { $0 + $1.duration(in: interval) })
        }.filter { $0.1 > 0 }
    }
    // Equal totals keep the established Category.allCases order.
    var topCategory: (name: String, seconds: TimeInterval)? {
        categories.reduce(nil) { best, next in
            guard let best else { return next }
            return next.seconds > best.seconds ? next : best
        }
    }
    var linkedShare: Double? { actual > 0 ? scheduledActual / actual : nil }
    var topShare: Double? { guard let top = topCategory, actual > 0 else { return nil }; return top.seconds / actual }
    var days: [TimeDay] {
        var result: [TimeDay] = []
        var date = interval.start
        while date < interval.end {
            let wholeDay = calendar.dateInterval(of: .day, for: date)!
            result.append(TimeDay(interval: DateInterval(start: max(wholeDay.start, interval.start), end: min(wholeDay.end, interval.end)), entries: entries, blocks: blocks))
            date = wholeDay.end
        }
        return result
    }
    var daysAboveSchedule: Int { days.filter { $0.actual > $0.scheduled }.count }
    var dailyAverage: TimeInterval { actual / Double(max(1, days.count)) }
    var difference: TimeDifference { TimeDifference(actual: actual, scheduled: scheduled) }
    static func recentInterval(ending date: Date, calendar: Calendar) -> DateInterval {
        let endDay = calendar.startOfDay(for: date)
        return DateInterval(start: calendar.date(byAdding: .day, value: -6, to: endDay)!, end: calendar.date(byAdding: .day, value: 1, to: endDay)!)
    }
}

enum TimeLedgerScale {
    // One point per minute until the shared 230-point cap; no per-row normalization.
    static func width(_ seconds: TimeInterval) -> Double { min(230, max(0, seconds / 60)) }
}


/// Comparison uses only elapsed time; future schedules remain available as upcoming allocations.
struct TimeWeekComparison {
    let interval: DateInterval
    let entries: [TimeEntry]
    let blocks: [TimeBlock]
    let calendar: Calendar
    let now: Date
    var cutoff: Date { min(interval.end, max(interval.start, now)) }
    var analysis: TimeAnalysis {
        TimeAnalysis(interval: TimeReviewPeriod(interval: interval, now: now).elapsed, entries: entries, blocks: blocks, calendar: calendar)
    }
    var days: [TimeWeekDay] {
        TimeAnalysis(interval: interval, entries: entries, blocks: blocks, calendar: calendar).days.map { day in
            TimeWeekDay(full: day, now: now)
        }
    }
    var maximumDuration: TimeInterval { days.map { max($0.scheduled, $0.actual) }.max() ?? 0 }
    // A four-hour floor prevents a lone five-minute record from filling its column.
    func fraction(_ duration: TimeInterval) -> Double { max(0, min(1, duration / max(4 * 3600, maximumDuration))) }
}

struct TimeWeekDay: Identifiable {
    let full: TimeDay
    let elapsed: TimeDay
    let upcoming: Bool
    let inProgress: Bool
    init(full: TimeDay, now: Date) {
        self.full = full
        elapsed = TimeDay(interval: TimeReviewPeriod(interval: full.interval, now: now).elapsed, entries: full.entries, blocks: full.blocks)
        upcoming = full.id > now
        inProgress = full.id <= now && now < full.interval.end
    }
    var id: Date { full.id }
    var scheduled: TimeInterval { upcoming ? full.scheduled : elapsed.scheduled }
    var actual: TimeInterval { elapsed.actual }
    var difference: TimeDifference { TimeDifference(actual: actual, scheduled: elapsed.scheduled) }
}

/// Explicit opt-in data for tests and the separate visual-QA build. Never injected into the default store.
struct TimeQAFixture {
    let referenceDate: Date
    let entries: [TimeEntry]
    let blocks: [TimeBlock]
    static func week(calendar: Calendar, populated: Bool) -> TimeQAFixture {
        let start = calendar.date(from: DateComponents(year: 2026, month: 9, day: 20))!
        var entries: [TimeEntry] = []
        var blocks: [TimeBlock] = []
        let scheduled = [0, 240, 300, 390, 0, 120, 120]
        let actual = [0, 210, 300, 440, 90, 0, 160]
        for index in 0..<7 where populated || index == 3 {
            let day = calendar.date(byAdding: .day, value: index, to: start)!
            let begin = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
            let id = "qa-block-\(index)"
            if scheduled[index] > 0 {
                blocks.append(TimeBlock(id: id, title: "QA scheduled allocation", category: .study, start: begin, end: begin.addingTimeInterval(Double(scheduled[index]) * 60)))
            }
            if actual[index] > 0 {
                let linked = scheduled[index] > 0 ? min(actual[index], scheduled[index]) : 0
                if linked > 0 {
                    entries.append(TimeEntry(title: "QA focused work", start: begin, end: begin.addingTimeInterval(Double(linked) * 60), category: index == 2 ? .class : .study, timeBlockID: id))
                }
                if actual[index] > linked {
                    entries.append(TimeEntry(title: "QA personal time", start: begin.addingTimeInterval(Double(linked) * 60), end: begin.addingTimeInterval(Double(actual[index]) * 60), category: .personal))
                }
            }
        }
        return TimeQAFixture(referenceDate: calendar.date(byAdding: .day, value: 3, to: start)!, entries: entries, blocks: blocks)
    }
}

/// The selected calendar interval and its temporal basis, derived from one clock instant.
struct TimeReviewPeriod: Equatable {
    enum Status { case completed, inProgress, upcoming }
    let interval: DateInterval
    let now: Date
    var status: Status {
        if now < interval.start { return .upcoming }
        return now >= interval.end ? .completed : .inProgress
    }
    var elapsed: DateInterval {
        DateInterval(start: interval.start, end: min(interval.end, max(interval.start, now)))
    }
    static func resolve(scope: TimeScope, reference: Date, rangeStart: Date, rangeEnd: Date, calendar: Calendar) -> DateInterval {
        switch scope {
        case .today: return calendar.dateInterval(of: .day, for: reference)!
        case .week: return calendar.dateInterval(of: .weekOfYear, for: reference)!
        case .month: return calendar.dateInterval(of: .month, for: reference)!
        case .range:
            let start = calendar.startOfDay(for: min(rangeStart, rangeEnd))
            let last = calendar.startOfDay(for: max(rangeStart, rangeEnd))
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: last)!)
        }
    }
}

/// Materialized presentation facts; child views never aggregate authoritative records.
struct TimeOverviewSnapshot {
    let period: TimeReviewPeriod
    let actual: TimeInterval
    let scheduled: TimeInterval
    let fullScheduled: TimeInterval
    let categories: [(name: String, seconds: TimeInterval)]
    let linked: TimeInterval
    let unlinked: TimeInterval
    let calendar: Calendar
    init(period: TimeReviewPeriod, entries: [TimeEntry], blocks: [TimeBlock], calendar: Calendar) {
        self.period = period
        self.calendar = calendar
        let facts = TimeAnalysis(interval: period.elapsed, entries: entries, blocks: blocks, calendar: calendar)
        actual = facts.actual
        categories = facts.categories
        linked = facts.scheduledActual
        unlinked = facts.unscheduledActual
        fullScheduled = TimeDay(interval: period.interval, entries: [], blocks: blocks).scheduled
        scheduled = period.status == .upcoming ? fullScheduled : facts.scheduled
    }
    var difference: TimeDifference? {
        period.status == .upcoming ? nil : TimeDifference(actual: actual, scheduled: scheduled)
    }
    var comparisonDescription: String { difference?.description ?? (scheduled > 0 ? "Upcoming schedule" : "No scheduled time") }
    var isEmpty: Bool { actual == 0 && scheduled == 0 }
    func groups(for lens: TimeLens) -> [(name: String, seconds: TimeInterval)] {
        lens == .category ? categories : [("Linked", linked), ("Unlinked", unlinked)].filter { $0.1 > 0 }
    }
    var basis: String {
        switch period.status {
        case .completed: return "Full selected period"
        case .inProgress: return "Through \(dateLabel(period.now, time: true)) · elapsed portion only"
        case .upcoming: return "Future period · scheduled allocation preview"
        }
    }
    var periodLabel: String {
        let last = calendar.date(byAdding: .day, value: -1, to: period.interval.end)!
        return "\(dateLabel(period.interval.start)) – \(dateLabel(last))"
    }
    private func dateLabel(_ date: Date, time: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(time ? "MMMdhmma" : "yMMMd")
        return formatter.string(from: date)
    }
}

/// A navigation intent, distinct from lens/record changes and inner calendar scrolling.
struct TimeScrollRequest: Equatable {
    enum Destination { case overview, rangeCalendar }
    var revision = 0
    var destination: Destination = .overview
}

extension TimeQAFixture {
    /// Multi-week history plus current/future allocations, explicitly opted into by QA only.
    static func review(calendar: Calendar) -> TimeQAFixture {
        let base = week(calendar: calendar, populated: true)
        let earlierEntries = base.entries.map { entry -> TimeEntry in
            var copy = entry; copy.id = "earlier-" + entry.id
            copy.start = calendar.date(byAdding: .day, value: -14, to: entry.start)!
            copy.end = calendar.date(byAdding: .day, value: -14, to: entry.end)!
            copy.timeBlockID = entry.timeBlockID.map { "earlier-" + $0 }
            return copy
        }
        let earlierBlocks = base.blocks.map { block in
            TimeBlock(id: "earlier-" + block.id, title: block.title, category: block.category,
                      start: calendar.date(byAdding: .day, value: -14, to: block.start)!,
                      end: calendar.date(byAdding: .day, value: -14, to: block.end)!)
        }
        func date(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))! }
        let currentBlocks = [
            TimeBlock(id: "qa-current", title: "Current allocation", category: .study, start: date(9, 9), end: date(9, 17)),
            TimeBlock(id: "qa-future", title: "Upcoming allocation", category: .study, start: date(20, 9), end: date(20, 17))
        ]
        let currentEntries = [
            TimeEntry(title: "Morning review", start: date(9, 9), end: date(9, 12), category: .study, timeBlockID: "qa-current"),
            TimeEntry(title: "Walk", start: date(9, 13), end: date(9, 14), category: .health)
        ]
        return TimeQAFixture(referenceDate: date(9, 0), entries: base.entries + earlierEntries + currentEntries, blocks: base.blocks + earlierBlocks + currentBlocks)
    }
}

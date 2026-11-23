import Foundation

struct CalendarSegment: Identifiable {
    var id: String { block.id }
    let block: TimeBlock
    let start: Date
    let end: Date
    var lane = 0
    var lanes = 1
    func y(day: Date, hourHeight: Double) -> Double { start.timeIntervalSince(day) / 3600 * hourHeight }
    func height(hourHeight: Double) -> Double { end.timeIntervalSince(start) / 3600 * hourHeight }
}

enum CalendarLayout {
    static func day(_ date: Date, calendar: Calendar) -> DateInterval { calendar.dateInterval(of: .day, for: date)! }
    static func events(_ blocks: [TimeBlock], on date: Date, calendar: Calendar) -> [TimeBlock] {
        let period = day(date, calendar: calendar)
        return blocks.filter { $0.start < period.end && $0.end > period.start }.sorted {
            if $0.isAllDay != $1.isAllDay { return $0.isAllDay }
            return $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start
        }
    }
    // Connected overlap groups receive deterministic interval-partition lanes.
    static func segments(_ blocks: [TimeBlock], on date: Date, calendar: Calendar) -> [CalendarSegment] {
        let period = day(date, calendar: calendar)
        let sorted = events(blocks, on: date, calendar: calendar).filter { !$0.isAllDay }.map {
            CalendarSegment(block: $0, start: max($0.start, period.start), end: min($0.end, period.end))
        }
        var result: [CalendarSegment] = [], group: [CalendarSegment] = [], laneEnds: [Date] = []
        var groupEnd = Date.distantPast
        func flush() {
            result += group.map { var value = $0; value.lanes = laneEnds.count; return value }
            group = []; laneEnds = []
        }
        for var segment in sorted {
            if segment.start >= groupEnd { flush() }
            if let lane = laneEnds.firstIndex(where: { $0 <= segment.start }) {
                segment.lane = lane; laneEnds[lane] = segment.end
            } else { segment.lane = laneEnds.count; laneEnds.append(segment.end) }
            group.append(segment); groupEnd = max(groupEnd, segment.end)
        }
        flush(); return result
    }
    static func overlaps(_ proposed: TimeBlock, blocks: [TimeBlock]) -> Bool {
        !proposed.isAllDay && blocks.contains { !$0.isAllDay && $0.id != proposed.id && $0.start < proposed.end && $0.end > proposed.start }
    }
    static func adjusted(_ block: TimeBlock, seconds: Double, days: Int, edge: Int, calendar: Calendar) -> TimeBlock {
        var next = block
        let delta = snapped(seconds)
        if edge == 0 {
            next.start = calendar.date(byAdding: .day, value: days, to: block.start)!.addingTimeInterval(delta)
            next.end = next.start.addingTimeInterval(block.duration)
        } else if edge < 0 { next.start = min(block.end.addingTimeInterval(-900), block.start.addingTimeInterval(delta)) }
        else { next.end = max(block.start.addingTimeInterval(900), block.end.addingTimeInterval(delta)) }
        return next
    }
    static func snapped(_ seconds: Double) -> Double { (seconds / 900).rounded() * 900 }
    static func date(at y: Double, on day: Date, hourHeight: Double, calendar: Calendar) -> Date {
        let period = self.day(day, calendar: calendar)
        return period.start.addingTimeInterval(min(period.duration, max(0, snapped(y / hourHeight * 3600))))
    }
    static func monthDates(_ date: Date, calendar: Calendar) -> [Date] {
        let month = calendar.dateInterval(of: .month, for: date)!
        let first = calendar.dateInterval(of: .weekOfYear, for: month.start)!.start
        let last = calendar.dateInterval(of: .weekOfYear, for: calendar.date(byAdding: .day, value: -1, to: month.end)!)!.end
        return dates(from: first, to: last, calendar: calendar)
    }
    static func dates(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        var dates: [Date] = [], cursor = start
        while cursor < end { dates.append(cursor); cursor = calendar.date(byAdding: .day, value: 1, to: cursor)! }
        return dates
    }
}

/// Geometry is measured in the scroll content, so the viewport offset is not added twice.
enum TodayTimelineGeometry {
    static func free(in period: DateInterval, blocks: [TimeBlock]) -> TimeInterval {
        let spans = blocks.filter { !$0.isAllDay && $0.start < period.end && $0.end > period.start }
            .sorted { $0.start < $1.start }
        var occupied: TimeInterval = 0
        var cursor = period.start
        for block in spans {
            let start = max(period.start, block.start), end = min(period.end, block.end)
            occupied += max(0, end.timeIntervalSince(max(start, cursor)))
            cursor = max(cursor, end)
        }
        return max(0, period.duration - occupied)
    }
    static func initialHour(now: Date, day: Date, calendar: Calendar, visibleHours: Int = 12) -> Int {
        let period = CalendarLayout.day(day, calendar: calendar)
        let count = Int(ceil(period.duration / 3600))
        guard period.contains(now) else { return 0 }
        return min(max(0, Int(now.timeIntervalSince(period.start) / 3600) - 2), max(0, count - visibleHours))
    }
    static func start(at y: Double, day: Date, hourHeight: Double, calendar: Calendar) -> Date {
        let period = CalendarLayout.day(day, calendar: calendar)
        let raw = CalendarLayout.date(at: y, on: day, hourHeight: hourHeight, calendar: calendar)
        return min(raw, period.end.addingTimeInterval(-900))
    }
}

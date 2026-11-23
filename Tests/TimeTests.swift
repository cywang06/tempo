import Foundation

enum TimeTests {
    @MainActor static func run() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = cal.date(from: DateComponents(year: 2026, month: 10, day: 5))!
        let store = TimeStore(today: date, calendar: cal)
        assert(store.actual == 440 * 60 && store.scheduled == 390 * 60)
        assert(store.untracked == 1000 * 60)
        assert(store.groups.reduce(0) { $0 + $1.seconds } == store.actual)
        store.lens = .planning
        assert(store.groups.first { $0.name == "Linked" }!.seconds == 310 * 60)
        assert(store.groups.first { $0.name == "Unlinked" }!.seconds == 130 * 60)
        let original = store.entries[0]
        store.update(original.id) { $0.end = $0.end.addingTimeInterval(-600) }
        assert(store.actual == 430 * 60 && store.scheduled == 390 * 60)
        store.update(original.id) { $0.end = $0.start }
        assert(store.actual == 430 * 60, "Invalid edits do not corrupt analysis")
        let crossing = TimeEntry(title: "Late reading", start: date.addingTimeInterval(23.5 * 3600), end: date.addingTimeInterval(25 * 3600), category: .study)
        store.entries = [crossing]
        assert(store.actual == 1800)
        store.scope = .range; store.rangeStart = date.addingTimeInterval(86400); store.rangeEnd = store.rangeStart
        assert(store.actual == 3600, "Cross-midnight attribution clips to each day")
        store.entries.append(crossing)
        assert(store.actual == 7200 && store.untracked == 23 * 3600, "Coverage unions overlaps")
        store.entries = []
        assert(store.actual == 0 && store.untracked == 24 * 3600)
        store.entries = [crossing, crossing]
        store.scope = .week
        assert(store.days.count == 7)
        store.scope = .month
        assert(store.days.count == 31)
        let octoberFive = store.days.first { cal.component(.day, from: $0.interval.start) == 5 }!
        let octoberSix = store.days.first { cal.component(.day, from: $0.interval.start) == 6 }!
        assert(octoberFive.actual == 3600 && octoberSix.actual == 7200, "Month cells share day attribution")
        store.inspect(octoberSix.interval.start)
        assert(store.scope == .today && store.actual == 7200, "Calendar cell opens its day review")
        contextAndNavigation()
        hierarchyAndTemporalNavigation()
        sharedReview()
        print("PASS: Time totals, planning lens, edits, invalid intervals, midnight clipping, overlap coverage, empty data, daily aggregation")
    }
}


extension TimeTests {
    @MainActor static func contextAndNavigation() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: minute))!
        }
        let end = date(2026, 1, 3)
        let interval = TimeAnalysis.recentInterval(ending: end, calendar: cal)
        assert(interval.start == date(2025, 12, 28) && interval.end == date(2026, 1, 4))
        let entries = [
            TimeEntry(title: "Study", start: date(2026, 1, 2, 10), end: date(2026, 1, 2, 12), category: .study, timeBlockID: "scheduled"),
            TimeEntry(title: "Personal", start: date(2026, 1, 3, 10), end: date(2026, 1, 3, 11), category: .personal)
        ]
        let blocks = [TimeBlock(id: "scheduled", title: "Study", category: .study, start: date(2026, 1, 2, 10), end: date(2026, 1, 2, 12))]
        let a = TimeAnalysis(interval: interval, entries: entries, blocks: blocks, calendar: cal)
        assert(a.days.count == 7 && a.actual == 10800 && a.scheduled == 7200)
        assert(a.topCategory?.name == "Study" && abs(a.topShare! - 2.0 / 3.0) < 0.00001)
        assert(a.dailyAverage == 10800 / 7.0 && a.daysAboveSchedule == 1)
        assert(a.scheduledActual + a.unscheduledActual == a.actual)
        var tiedEntries = entries
        tiedEntries[1].end = date(2026, 1, 3, 12)
        let tied = TimeAnalysis(interval: interval, entries: tiedEntries.reversed(), blocks: [], calendar: cal)
        assert(tied.topCategory?.name == "Study", "Category ties follow stable category order, not record order")
        let empty = TimeAnalysis(interval: interval, entries: [], blocks: [], calendar: cal)
        assert(empty.topCategory == nil && empty.topShare == nil && empty.daysAboveSchedule == 0)
        let cases: [(Double, Double, String)] = [(3000, 0, "50m unscheduled"), (0, 0, "No record"), (3600, 3600, "On schedule"), (6600, 3600, "+50m from schedule"), (1500, 3600, "−35m from schedule"), (0, 7200, "−2h from schedule")]
        for (actual, scheduled, expected) in cases {
            assert(TimeDifference(actual: actual, scheduled: scheduled).description == expected)
        }
        let store = TimeStore(today: end, calendar: cal)
        store.entries = entries
        let before = store.recent.actual
        store.update(entries[0].id) { $0.end = $0.end.addingTimeInterval(1800) }
        assert(store.recent.actual == before + 1800)
        store.scope = .range; store.beginRangeSelection()
        store.selectRangeDate(date(2026, 2, 10)); store.navigate(-1)
        store.selectRangeDate(date(2025, 12, 21))
        assert(store.rangeStart == date(2025, 12, 21) && store.rangeEnd == date(2026, 2, 10))
        let selected = store.interval
        store.navigate(1); assert(store.interval == selected && store.rangeSelection == .complete)
        store.selectRangeDate(date(2026, 1, 5))
        assert(store.scope == .today && store.returnScope == .range && store.rangeStart == selected.start)
        store.scope = .range; store.beginRangeSelection()
        store.selectRangeDate(end); store.selectRangeDate(end)
        assert(store.interval.start == end && store.interval.end == date(2026, 1, 4))
        store.beginRangeSelection(); store.selectRangeDate(date(2026, 1, 2)); store.selectRangeDate(date(2026, 1, 9))
        assert(store.days.count == 8)
        let dst = TimeAnalysis.recentInterval(ending: date(2026, 3, 8), calendar: cal)
        assert(dst.duration == 167 * 3600)
        let fall = TimeAnalysis.recentInterval(ending: date(2026, 11, 1), calendar: cal)
        assert(fall.duration == 169 * 3600)
        let crossing = TimeEntry(title: "Midnight", start: date(2024, 2, 28, 23, 30), end: date(2024, 2, 29, 1), category: .study)
        let leap = TimeAnalysis(interval: TimeAnalysis.recentInterval(ending: date(2024, 2, 29), calendar: cal), entries: [crossing], blocks: [], calendar: cal)
        assert(leap.days.count == 7 && leap.days[5].actual == 1800 && leap.days[6].actual == 3600)
        let overlap = TimeAnalysis(interval: leap.interval, entries: [crossing, crossing], blocks: [], calendar: cal)
        assert(overlap.actual == 10800 && overlap.days.reduce(0) { $0 + $1.covered } == 5400)
        assert(TimeLedgerScale.width(1800) * 2 == TimeLedgerScale.width(3600))
        assert(TimeLedgerScale.width(3600) * 2 == TimeLedgerScale.width(7200))
        assert(TimeLedgerScale.width(24 * 3600) == 230)
        store.lens = .category; assert(store.group(entries[0]) == "Study")
        store.lens = .planning; assert(store.group(entries[0]) == "Linked" && store.group(entries[1]) == "Unlinked")
        print("PASS: seven-date context, year/leap/DST boundaries, shares, fixed averages, difference states, range selection/navigation, reactive edits and linear ledger geometry")
    }
}


extension TimeTests {
    @MainActor static func hierarchyAndTemporalNavigation() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        cal.firstWeekday = 1
        func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        var clock = date(10, 9, 15)
        let fixture = TimeQAFixture.week(calendar: cal, populated: true)
        let store = TimeStore(calendar: cal, clock: { clock }, fixture: fixture)
        store.switchScope(.week)
        let week = store.week
        assert(week.days.count == 7 && week.days.first!.id == date(9, 20) && week.days.last!.id == date(9, 26))
        assert(week.analysis.scheduled == week.days.reduce(0) { $0 + $1.scheduled })
        assert(week.analysis.actual == week.days.reduce(0) { $0 + $1.actual })
        assert(week.analysis.difference.actual - week.analysis.difference.scheduled == 30 * 60)
        assert(week.fraction(3600) * 2 == week.fraction(7200) && week.fraction(0) == 0)
        let emptyWeek = TimeWeekComparison(interval: week.interval, entries: [], blocks: [], calendar: cal, now: clock)
        assert(emptyWeek.fraction(300) < 0.03 && emptyWeek.fraction(0) == 0)
        assert(week.days[0].difference.description == "No record")
        assert(week.days[1].difference.description == "−30m from schedule")
        assert(week.days[2].difference.description == "On schedule")
        assert(week.days[3].difference.description == "+50m from schedule")
        assert(week.days[4].difference.description == "1h 30m unscheduled")
        assert(week.days[5].difference.description == "−2h from schedule")
        let sparse = TimeStore(today: clock, calendar: cal, fixture: .week(calendar: cal, populated: false))
        assert(sparse.week.days.filter { $0.actual > 0 || $0.scheduled > 0 }.count == 1)
        // Injected current time intersects a scheduled/recorded day at 10 AM.
        clock = date(9, 23, 10)
        let elapsed = store.week
        assert(elapsed.analysis.scheduled == (240 + 300 + 60) * 60)
        assert(elapsed.analysis.actual == (210 + 300 + 60) * 60)
        assert(elapsed.days[3].inProgress && elapsed.days[3].actual == 3600)
        assert(elapsed.days[5].upcoming && elapsed.days[5].scheduled == 7200 && elapsed.days[5].actual == 0)
        assert(elapsed.analysis.actual == elapsed.days.reduce(0) { $0 + $1.actual })
        assert(store.blocks == fixture.blocks, "Elapsed comparisons never delete future schedules")
        clock = date(9, 19)
        assert(store.week.analysis.actual == 0 && store.week.analysis.scheduled == 0)
        clock = date(10, 9, 15)
        store.switchScope(.range)
        store.rangeMonth = date(8, 1)
        store.beginRangeSelection(); store.selectRangeDate(date(8, 28)); store.selectRangeDate(date(8, 1))
        let confirmed = store.interval
        store.beginRangeSelection()
        assert(store.rangeSelectionLabel == "Select a start date")
        store.selectRangeDate(date(7, 10))
        assert(store.rangeSelectionLabel.hasPrefix("Starting") && !store.rangeSelectionLabel.contains("Aug"))
        store.cancelRangeSelection()
        assert(store.interval == confirmed && store.rangeSelection == .complete)
        store.inspect(date(8, 14))
        assert(store.returnScope == .range)
        store.returnToCalendar()
        assert(store.scope == .range && store.interval == confirmed && store.rangeMonth == date(8, 1))
        store.inspect(date(8, 14)); store.switchScope(.week)
        assert(store.interval.contains(date(8, 14)) && store.returnScope == nil)
        store.switchScope(.month)
        assert(store.interval.start == date(8, 1))
        for scope in [TimeScope.today, .week, .month] {
            store.switchScope(scope); store.selectedDay = date(8, 14); store.resetToToday()
            assert(store.selectedDay == date(10, 9) && store.interval.contains(date(10, 9)))
        }
        store.switchScope(.range); store.resetToToday()
        assert(store.rangeMonth == date(10, 1) && store.interval == confirmed)
        store.inspect(date(8, 14)); store.resetToToday()
        assert(store.returnScope == nil && store.rangeStart == confirmed.start && store.today == date(10, 9))
        clock = date(10, 10, 1); store.resetToToday()
        assert(store.today == date(10, 10) && store.selectedDay == date(10, 10), "Today follows the clock across midnight")
        store.selectedDay = fixture.referenceDate
        let context = store.recent
        assert(context.linkedShare != nil && context.scheduledActual + context.unscheduledActual == context.actual)
        assert(context.linkedShare! == context.scheduledActual / context.actual)
        store.selectedDay = date(8, 1)
        assert(store.recent.linkedShare == nil)
        store.lens = .planning; store.selectedDay = fixture.referenceDate
        assert(store.groups.map(\.name).contains("Linked") && store.groups.map(\.name).contains("Unlinked"))
        let previous = store.recent.actual
        let record = store.entries.first { $0.timeBlockID != nil }!
        store.update(record.id) { $0.end = $0.end.addingTimeInterval(600) }
        assert(store.recent.actual == previous + 600)
        print("PASS: weekly scale and elapsed comparison, isolated sparse/populated fixtures, linked semantics, clock rollover, scope navigation, range cancellation/restoration and Today reset")
    }
}

extension TimeTests {
    @MainActor static func sharedReview() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
        }
        var now = date(2026, 10, 10, 12)
        let fixture = TimeQAFixture.week(calendar: cal, populated: true)
        let store = TimeStore(calendar: cal, clock: { now }, fixture: fixture)
        store.selectedDay = date(2026, 9, 23)
        for scope in TimeScope.allCases {
            store.rangeStart = date(2026, 9, 20); store.rangeEnd = date(2026, 9, 26)
            store.switchScope(scope)
            let snapshot = store.overview
            let facts = store.analysis(in: store.interval)
            assert(snapshot.period.status == .completed)
            assert(snapshot.actual == facts.actual && snapshot.scheduled == facts.scheduled)
            assert(snapshot.categories.reduce(0) { $0 + $1.seconds } == snapshot.actual)
            assert(snapshot.linked + snapshot.unlinked == snapshot.actual)
            assert(snapshot.difference!.actual - snapshot.difference!.scheduled == facts.actual - facts.scheduled)
            assert(snapshot.groups(for: .planning).reduce(0) { $0 + $1.seconds } == snapshot.actual)
            let reference = store.selectedDay, interval = store.interval, request = store.scrollRequest
            store.lens = .planning
            assert(store.interval == interval && store.selectedDay == reference && store.scrollRequest == request)
            store.switchScope(.week)
            assert(store.lens == .planning && store.scrollRequest.destination == .overview && store.scrollRequest != request)
        }
        store.switchScope(.today)
        assert(store.interval.start == date(2026, 9, 23) && store.interval.end == date(2026, 9, 24))
        let entry = store.entries.first { cal.isDate($0.start, inSameDayAs: store.selectedDay) }!
        let prior = store.overview.actual
        store.update(entry.id) { $0.end = $0.end.addingTimeInterval(600) }
        assert(store.overview.actual == prior + 600)
        store.switchScope(.week)
        assert(store.overview.actual == 20 * 3600 + 600)
        assert(store.overview.scheduled == store.week.analysis.scheduled)
        assert(store.overview.actual == store.week.days.reduce(0) { $0 + $1.actual })
        store.switchScope(.month)
        assert(store.interval.start == date(2026, 9, 1) && store.interval.end == date(2026, 10, 1))
        assert(store.overview.actual == 20 * 3600 + 600)
        store.switchScope(.range)
        let confirmed = store.overview.actual, confirmedPeriod = store.interval
        store.rangeMonth = date(2027, 2, 1)
        assert(store.overview.actual == confirmed && store.interval == confirmedPeriod)
        store.beginRangeSelection(); store.selectRangeDate(date(2026, 9, 22))
        assert(store.overview.actual == confirmed)
        store.cancelRangeSelection()
        assert(store.overview.actual == confirmed)
        store.beginRangeSelection(); store.selectRangeDate(date(2026, 9, 24)); store.selectRangeDate(date(2026, 9, 22))
        assert(store.interval.start == date(2026, 9, 22) && store.interval.end == date(2026, 9, 25))
        assert(store.overview.actual == (300 + 440 + 90) * 60 + 600)
        let range = store.interval
        store.inspect(date(2026, 9, 23)); store.returnToCalendar()
        assert(store.interval == range && store.scrollRequest.destination == .rangeCalendar)
        assert(store.rangeMonth == date(2027, 2, 1))
        store.resetToToday()
        assert(store.interval == range && store.rangeMonth == date(2026, 10, 1) && store.scrollRequest.destination == .overview)
        store.switchScope(.today); store.resetToToday()
        let reset = store.scrollRequest
        store.resetToToday()
        assert(store.scrollRequest != reset, "Repeated Today still requests the Overview top")
        store.navigate(-1)
        assert(store.selectedDay == date(2026, 10, 9) && store.scrollRequest.destination == .overview)

        // Shared boundary resolver: inclusive ranges become half-open via calendar days.
        func interval(_ start: Date, _ end: Date) -> DateInterval {
            TimeReviewPeriod.resolve(scope: .range, reference: start, rangeStart: start, rangeEnd: end, calendar: cal)
        }
        assert(interval(date(2025, 12, 31), date(2026, 1, 1)).end == date(2026, 1, 2))
        assert(interval(date(2024, 2, 28), date(2024, 2, 29)).end == date(2024, 3, 1))
        assert(interval(date(2026, 3, 8), date(2026, 3, 8)).duration == 23 * 3600)
        assert(interval(date(2026, 11, 1), date(2026, 11, 1)).duration == 25 * 3600)
        let crossing = TimeEntry(title: "Across midnight", start: date(2026, 9, 30, 23), end: date(2026, 10, 1, 2), category: .study)
        let september = TimeReviewPeriod.resolve(scope: .month, reference: date(2026, 9, 23), rangeStart: now, rangeEnd: now, calendar: cal)
        let clipped = TimeOverviewSnapshot(period: .init(interval: september, now: now), entries: [crossing], blocks: [], calendar: cal)
        assert(clipped.actual == 3600 && clipped.unlinked == 3600 && clipped.scheduled == 0)
        var tokyo = cal; tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let tokyoDay = TimeReviewPeriod.resolve(scope: .today, reference: crossing.start, rangeStart: now, rangeEnd: now, calendar: tokyo)
        assert(tokyoDay != cal.dateInterval(of: .day, for: crossing.start)!)

        let blocks = [
            TimeBlock(id: "elapsed", title: "Morning", category: .study, start: date(2026, 10, 10, 9), end: date(2026, 10, 10, 15)),
            TimeBlock(id: "future", title: "Later", category: .study, start: date(2026, 10, 20, 9), end: date(2026, 10, 20, 17))
        ]
        let records = [TimeEntry(title: "Morning", start: date(2026, 10, 10, 10), end: date(2026, 10, 10, 14), category: .study, timeBlockID: "elapsed")]
        for scope in TimeScope.allCases {
            let i = TimeReviewPeriod.resolve(scope: scope, reference: now, rangeStart: date(2026, 10, 1), rangeEnd: date(2026, 10, 31), calendar: cal)
            let snapshot = TimeOverviewSnapshot(period: .init(interval: i, now: now), entries: records, blocks: blocks, calendar: cal)
            assert(snapshot.period.status == .inProgress && snapshot.actual == 2 * 3600 && snapshot.scheduled == 3 * 3600)
            assert(snapshot.linked == snapshot.actual && snapshot.linked != snapshot.scheduled)
            assert(snapshot.categories.first!.seconds / snapshot.actual == 1)
            assert(snapshot.basis.contains("elapsed portion only"))
        }
        let futurePeriod = interval(date(2026, 10, 20), date(2026, 10, 20))
        let future = TimeOverviewSnapshot(period: .init(interval: futurePeriod, now: now), entries: records, blocks: blocks, calendar: cal)
        assert(future.actual == 0 && future.scheduled == 8 * 3600 && future.categories.isEmpty && future.difference == nil)
        assert(future.groups(for: .planning).isEmpty && future.comparisonDescription == "Upcoming schedule")
        now = date(2026, 10, 21)
        let elapsed = TimeOverviewSnapshot(period: .init(interval: futurePeriod, now: now), entries: [], blocks: blocks, calendar: cal)
        assert(elapsed.period.status == .completed && elapsed.difference!.actual == 0 && elapsed.difference!.scheduled == 8 * 3600)
        let empty = TimeOverviewSnapshot(period: .init(interval: futurePeriod, now: now), entries: [], blocks: [], calendar: cal)
        assert(empty.isEmpty && empty.comparisonDescription == "No record" && empty.groups(for: .category).isEmpty)
        let equal = TimeOverviewSnapshot(period: .init(interval: interval(date(2026, 10, 10), date(2026, 10, 10)), now: now), entries: [TimeEntry(title: "Equal", start: blocks[0].start, end: blocks[0].end, category: .study)], blocks: blocks, calendar: cal)
        assert(equal.comparisonDescription == "On schedule")
        print("PASS: shared overview across four scopes, calendar boundaries, elapsed/future semantics, partition invariants, reactive edits, lens preservation, navigation intents and Range restoration")
    }
}

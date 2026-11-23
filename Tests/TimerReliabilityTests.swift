import Foundation

@MainActor enum TimerReliabilityTests {
    static func run() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let records = TodoStore.persistent(directory: root)
        var now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(9 * 3600)
        let dashboard = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        dashboard.connect(to: records)
        assert(dashboard.blocks.isEmpty && dashboard.session == nil)
        let id = records.create("Shared test")!
        records.schedule(id, start: now, minutes: 60)
        dashboard.refresh()
        let block = records.blocks[0]
        assert(dashboard.blocks[0].id == block.id)
        dashboard.start(block)
        let identity = records.activeSession!.id
        now.addTimeInterval(29); dashboard.refresh()
        assert(records.activeSession!.segments.isEmpty)
        now.addTimeInterval(1); dashboard.refresh()
        assert(records.activeSession!.duration == 30)
        now.addTimeInterval(10); dashboard.refresh(); dashboard.togglePause()
        assert(records.activeSession!.duration == 40)
        now.addTimeInterval(60); dashboard.refresh(); dashboard.togglePause()
        now.addTimeInterval(20); dashboard.refresh(); dashboard.observedSleep()
        assert(records.activeSession!.duration == 60 && dashboard.paused)
        now.addTimeInterval(3600); dashboard.refresh()
        assert(dashboard.elapsed == 60)
        let reloaded = TodoStore.persistent(directory: root)
        let recovered = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        recovered.connect(to: reloaded)
        assert(recovered.recovered && recovered.paused && reloaded.activeSession!.id == identity)
        recovered.finish(); recovered.finish()
        assert(reloaded.actualEntries.count == 1 && reloaded.actualEntries[0].duration == 60)
        let day = DateInterval(start: Calendar.current.startOfDay(for: now), duration: 86400)
        assert(TimeDay(interval: day, entries: reloaded.actualEntries, blocks: []).covered == 60)
        let time = TimeStore(); time.connect(to: reloaded)
        assert(time.analysis(in: day).actual == 60 && time.analysis(in: day).scheduledActual == 60)
        reloaded.deleteTodo(id)
        assert(reloaded.blocks.isEmpty && reloaded.actualEntries.count == 1)
        assert(TodoStore.persistent(directory: root).actualEntries[0].sessionID == identity)
        print("PASS: timer integration checkpoints, pauses, sleep, recovery, idempotency, coverage, analytics and historical deletion")
    }
}

@MainActor enum StandaloneFocusTests {
    static func run() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(23 * 3600 + 59 * 60)
        let records = TodoStore.persistent(directory: root)
        let dashboard = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        dashboard.connect(to: records)
        dashboard.startStandalone(title: "Focus Session", category: .study, todoID: nil)
        let id = records.activeSession!.id
        assert(records.blocks.isEmpty && records.activeSession!.block == nil)
        dashboard.finish(); assert(records.activeSession?.id == id && records.actualEntries.isEmpty)
        now.addTimeInterval(30); dashboard.refresh(); dashboard.togglePause()
        now.addTimeInterval(90); dashboard.refresh(); dashboard.togglePause()
        now.addTimeInterval(30); dashboard.refresh(); dashboard.finish(); dashboard.finish()
        let saved = TodoStore.persistent(directory: root)
        assert(saved.actualEntries.count == 1 && saved.blocks.isEmpty)
        let entry = saved.actualEntries[0]
        assert(entry.sessionID == id && entry.timeBlockID == nil && entry.todoID == nil && entry.duration == 60 && entry.activeSegments?.count == 2)
        let interval = Calendar.current.dateInterval(of: .day, for: now)!
        let analysis = TimeAnalysis(interval: interval, entries: saved.actualEntries, blocks: [], calendar: .current)
        assert(analysis.scheduledActual == 0 && analysis.unscheduledActual > 0)
        let backup = try! saved.exportBackup(); let restored = try! saved.validateBackup(backup)
        assert(restored.entries.first?.sessionID == id && restored.entries.first?.activeSegments == entry.activeSegments)
        _ = saved.create("Temporary before restore")
        _ = try! saved.restoreBackup(restored, confirmed: true)
        assert(saved.items.isEmpty && saved.actualEntries.first?.sessionID == id && saved.actualEntries.first?.activeSegments == entry.activeSegments)
        let todoID = saved.create("Optional source")!
        let second = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        second.connect(to: saved); second.startStandalone(title: "Linked Todo", category: .health, todoID: todoID)
        let identity = saved.activeSession!.id
        second.startStandalone(title: "Must not start", category: .study, todoID: nil)
        assert(saved.activeSession!.id == identity)
        now.addTimeInterval(30); second.refresh(); saved.deleteTodo(todoID)
        let relaunched = TodoStore.persistent(directory: root)
        let recovered = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        recovered.connect(to: relaunched)
        assert(recovered.recovered && recovered.paused && relaunched.activeSession?.id == identity)
        recovered.togglePause(); assert(!recovered.recovered && !recovered.paused)
        now.addTimeInterval(5); recovered.refresh(); recovered.finish(); recovered.finish()
        let final = TodoStore.persistent(directory: root)
        assert(final.actualEntries.count == 2 && final.actualEntries.last?.todoID == todoID && final.actualEntries.last?.timeBlockID == nil)
        print("PASS: standalone timer, cross-midnight pauses, no scheduled blocks, Todo history, recovery, idempotency and backup")
        failureAndRetry()
        geometry()
    }
    static func failureAndRetry() {
        for operation in ["checkpoint", "finish"] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let records = TodoStore.persistent(directory: root)
            var now = Date()
            let timer = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
            timer.connect(to: records); timer.startStandalone(title: "Failure QA", category: .personal, todoID: nil)
            let id = records.activeSession!.id, durable = records.durableSession!
            let disk = try! Data(contentsOf: root.appendingPathComponent("records.json"))
            try! FileManager.default.removeItem(at: root); try! Data("blocked".utf8).write(to: root)
            now.addTimeInterval(30); timer.refresh()
            if operation == "finish" { timer.finish() }
            assert(records.hasUnsavedChanges && records.durableSession == durable && records.activeSession?.id == id)
            try! FileManager.default.removeItem(at: root); try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try! disk.write(to: root.appendingPathComponent("records.json"))
            let diskStore = TodoStore.persistent(directory: root)
            assert(diskStore.activeSession == durable && diskStore.actualEntries.isEmpty)
            records.retrySave(); assert(!records.hasUnsavedChanges)
            timer.finish(); timer.finish()
            let reloaded = TodoStore.persistent(directory: root)
            assert(reloaded.actualEntries.count == 1 && reloaded.actualEntries.first?.sessionID == id && reloaded.actualEntries.first?.timeBlockID == nil)
        }
        print("PASS: standalone checkpoint and Finish failures retain durable boundary and retry without duplicates")
    }
    static func geometry() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for (month, day, count) in [(3, 8, 23), (10, 27, 24), (11, 1, 25)] {
            let date = cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
            let period = CalendarLayout.day(date, calendar: cal)
            assert(period.duration == Double(count * 3600))
            assert(TodayTimelineGeometry.initialHour(now: period.start.addingTimeInterval(11 * 3600), day: date, calendar: cal) == 9)
            assert(TodayTimelineGeometry.start(at: 0, day: date, hourHeight: 40, calendar: cal) == period.start)
            assert(TodayTimelineGeometry.start(at: Double(count * 40), day: date, hourHeight: 40, calendar: cal) == period.end.addingTimeInterval(-900))
            assert(TodayTimelineGeometry.start(at: 420, day: date, hourHeight: 40, calendar: cal) == period.start.addingTimeInterval(10.5 * 3600))
        }
        var halfHour = Calendar(identifier: .gregorian); halfHour.timeZone = TimeZone(identifier: "Australia/Lord_Howe")!
        for (month, day, expected) in [(4, 5, 24.5), (10, 4, 23.5)] {
            let date = halfHour.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
            let period = CalendarLayout.day(date, calendar: halfHour)
            assert(period.duration == expected * 3600)
            assert(TodayTimelineGeometry.start(at: expected * 40, day: date, hourHeight: 40, calendar: halfHour) == period.end.addingTimeInterval(-900))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let records = TodoStore.persistent(directory: root)
        let date = cal.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: 12))!
        let period = CalendarLayout.day(date, calendar: cal)
        let one = TimeBlock(id: "a", title: "A", category: .personal, start: date, end: date.addingTimeInterval(3600))
        let two = TimeBlock(id: "b", title: "B", category: .personal, start: date.addingTimeInterval(1800), end: date.addingTimeInterval(5400))
        assert(TodayTimelineGeometry.free(in: period, blocks: [one, two]) == period.duration - 5400)
        let calendarStore = CalendarStore(calendar: cal, clock: { date })
        let start = TodayTimelineGeometry.start(at: 440, day: date, hourHeight: 40, calendar: cal)
        calendarStore.newBlock(start: start, end: start.addingTimeInterval(1800))
        assert(records.blocks.isEmpty && calendarStore.preview != nil)
        calendarStore.cancel(); assert(records.blocks.isEmpty && calendarStore.preview == nil)
        calendarStore.newBlock(start: start, end: start.addingTimeInterval(1800))
        calendarStore.editor?.block.title = "QA quick block"
        assert(calendarStore.confirm(in: records) && records.blocks.count == 1)
        assert(records.blocks[0].category == .personal && !records.blocks[0].trackActual && records.blocks[0].duration == 1800)
        assert(TodoStore.persistent(directory: root).blocks.first?.id == records.blocks[0].id)
        print("PASS: full-day timeline geometry, DST, draft cancellation and shared block creation")
    }
}

@MainActor enum TodayPhaseTests {
    static func run() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let records = TodoStore.persistent(directory: root)
        var now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36000)
        let base = now
        let dashboard = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        dashboard.connect(to: records)
        assert(dashboard.scheduledPast.isEmpty && dashboard.scheduledLive.isEmpty && dashboard.scheduledFuture.isEmpty)
        let a = TimeBlock(id: "a", title: "A", category: .study, start: base.addingTimeInterval(10), end: base.addingTimeInterval(20), trackActual: true)
        let b = TimeBlock(id: "b", title: "B", category: .study, start: base.addingTimeInterval(15), end: base.addingTimeInterval(30), trackActual: true)
        records.blocks = [a,b]
        dashboard.refresh()
        assert(dashboard.scheduledFuture.map(\.id) == ["a", "b"] && dashboard.session == nil)
        now = base.addingTimeInterval(10); dashboard.refresh()
        assert(dashboard.scheduledLive.map(\.id) == ["a"] && dashboard.scheduledFuture.first?.id == "b")
        now = base.addingTimeInterval(15); dashboard.refresh()
        assert(dashboard.scheduledLive.map(\.id) == ["a", "b"])
        dashboard.start(a); dashboard.togglePause()
        assert(dashboard.paused && dashboard.scheduledLive.count == 2)
        now = base.addingTimeInterval(20); dashboard.refresh()
        assert(dashboard.scheduledPast.map(\.id) == ["a"] && dashboard.scheduledLive.map(\.id) == ["b"] && dashboard.session?.blockID == "a")
        now = base.addingTimeInterval(30); dashboard.refreshPresentation()
        assert(dashboard.scheduledLive.isEmpty && dashboard.scheduledFuture.isEmpty && dashboard.scheduledPast.count == 2)
        assert(records.actualEntries.isEmpty && records.activeSession != nil)
        records.blocks = []
        dashboard.refresh()
        assert(dashboard.scheduledFuture.isEmpty)
        print("PASS: clock-driven schedule phases, overlaps and timer independence")
    }
}

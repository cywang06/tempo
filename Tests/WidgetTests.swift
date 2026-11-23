import Foundation

@MainActor enum WidgetTests {
    static func run() throws {
        try timeline()
        try publication()
        todoRows()
        focusEstimate()
        routes()
        rollingWindow()
    }

    private static func timeline() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
            let midnight = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
            let now = midnight.addingTimeInterval(600)
            let day = calendar.dateInterval(of: .day, for: now)!
            assert(day.duration == Double(hours * 3600))
            var document = TempoDocument()
            let empty = WidgetSnapshot(document: document, now: now, calendar: calendar)
            assert(empty.current(at: now, on: day).isEmpty && empty.upcoming(after: now, on: day).isEmpty)
            document.blocks = [
                TimeBlock(id: "overnight", title: "Overnight", category: .study,
                          start: midnight.addingTimeInterval(-1800), end: now.addingTimeInterval(600)),
                TimeBlock(id: "overlap", title: "Overlap", category: .class,
                          start: now, end: now.addingTimeInterval(1200)),
                TimeBlock(id: "next", title: "Next", category: .health,
                          start: now.addingTimeInterval(1200), end: now.addingTimeInterval(1800)),
                TimeBlock(id: "all-day", title: "All day", category: .personal,
                          start: midnight, end: day.end, allDay: true)
            ]
            document.entries = [
                TimeEntry(title: "Actual", start: midnight.addingTimeInterval(-60), end: now,
                          category: .study, activeSegments: [DateInterval(start: midnight.addingTimeInterval(-60), end: midnight.addingTimeInterval(60)),
                                                            DateInterval(start: now.addingTimeInterval(-60), end: now)])
            ]
            let snapshot = WidgetSnapshot(document: document, now: now, calendar: calendar)
            assert(snapshot.current(at: now, on: day).map(\.id) == ["overnight", "overlap"])
            assert(snapshot.upcoming(after: now, on: day).map(\.id) == ["next"])
            assert(snapshot.current(at: now.addingTimeInterval(1200), on: day).map(\.id) == ["next"])
            assert(snapshot.transitions(after: now, calendar: calendar) == [600, 1200, 1800].map { now.addingTimeInterval($0) } + [day.end])
            assert(snapshot.time.actual == 120 && snapshot.time.covered == 120 && snapshot.time.scheduled == 3000)
        }
        print("PASS: widget empty/live/next, overlap, cross-midnight clipping, Actual segments and 23/25-hour timeline boundaries")
    }

    private static func publication() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let shared = root.appendingPathComponent("group")
        let records = root.appendingPathComponent("records")
        let now = Date()
        let calendar = Calendar.current
        var reloads: [String] = []
        let publisher = WidgetPublisher(directory: shared) { reloads.append($0) }
        let store = TodoStore.persistent(directory: records)
        let id = store.create("Original")!
        let backup = try store.validateBackup(store.exportBackup())
        store.enableWidgetPublication(publisher)
        assert(reloads.isEmpty && store.storageError == nil)
        assert(WidgetSnapshot.read(from: nil, at: now, calendar: calendar) == .failure(.containerUnavailable))
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        store.edit(id) { $0.title = "Edited" }
        let changed = try WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar).get()
        assert(changed.tasks.first?.title == "Edited" && Set(reloads) == Set(WidgetSnapshot.kinds))
        reloads.removeAll()
        _ = try store.restoreBackup(backup, confirmed: true)
        let restored = try WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar).get()
        assert(restored.tasks.first?.title == "Original")
        assert(Set(reloads) == Set(["tempo.todo", "tempo.hub", "tempo.time"]), "Restore invalidates idle timer controls as well as Todo presentation")
        let session = PersistentSession(block: nil, standalone: StandaloneSession(title: "QA focus", category: .study, todoID: id),
                                        segments: [DateInterval(start: now.addingTimeInterval(-60), end: now)], checkpoint: now)
        store.updateSession(session)
        let active = try WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar).get()
        assert(active.time.focus?.id == session.id)
        reloads.removeAll()
        var checkpoint = session
        checkpoint.segments.append(DateInterval(start: now, end: now.addingTimeInterval(30)))
        checkpoint.checkpoint = now.addingTimeInterval(30)
        store.updateSession(checkpoint)
        let sampled = try WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar).get()
        assert(sampled.time.focus?.confirmedSeconds == 90 && reloads.isEmpty,
               "A duration checkpoint updates the snapshot without reloading every Hub instance")
        assert(store.finishSession(session) && store.finishSession(session))
        assert(store.actualEntries.count == 1)
        let finished = try WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar).get()
        assert(finished.time.focus == nil)
        assert(WidgetSnapshot.read(from: shared, at: finished.validUntil, calendar: calendar) == .failure(.stale))
        var otherZone = calendar
        otherZone.timeZone = TimeZone(identifier: calendar.timeZone.identifier == "Asia/Tokyo" ? "Europe/London" : "Asia/Tokyo")!
        assert(WidgetSnapshot.read(from: shared, at: Date(), calendar: otherZone) == .failure(.timeZoneChanged))
        let file = shared.appendingPathComponent(WidgetSnapshot.filename)
        var json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        json["version"] = 99
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        assert(WidgetSnapshot.read(from: shared, at: Date(), calendar: calendar) == .failure(.incompatibleSchema))
        try Data("broken".utf8).write(to: file)
        assert(WidgetSnapshot.read(from: shared, calendar: calendar) == .failure(.invalidPayload))
        try FileManager.default.removeItem(at: file)
        assert(WidgetSnapshot.read(from: shared, calendar: calendar) == .failure(.notInitialized))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        assert(WidgetSnapshot.read(from: shared, calendar: calendar) == .failure(.fileReadFailed))
        try FileManager.default.removeItem(at: file)
        reloads.removeAll()
        store.publishWidgets()
        let repaired = try WidgetSnapshot.read(from: shared, calendar: calendar).get()
        assert(repaired.tasks == finished.tasks && repaired.time == finished.time)
        assert(Set(reloads) == Set(WidgetSnapshot.kinds))
        assert(WidgetSnapshot.read(from: shared, at: repaired.generated.addingTimeInterval(-1), calendar: calendar) == .failure(.clockChanged))
        try publisher.publish(nil)
        assert(!FileManager.default.fileExists(atPath: file.path))
        print("PASS: widget atomic publication, missing container, write failure isolation, scoped reload, restore, schema/staleness, session identity and idempotent Finish")
    }

    private static func todoRows() {
        let now = Date()
        var document = TempoDocument()
        document.todos = [
            TodoItem(id: "open-a", title: "Open A"),
            TodoItem(id: "open-b", title: "Open B"),
            TodoItem(id: "a-older", title: "Earlier completion", isCompleted: true, completedAt: now.addingTimeInterval(-60)),
            TodoItem(id: "z-recent", title: "Latest completion", isCompleted: true, completionToken: "reopen-token", completedAt: now)
        ]
        let snapshot = WidgetSnapshot(document: document, now: now, calendar: .current)
        let medium = snapshot.todoRows(large: false, interactive: true)
        assert(medium.map(\.id) == ["open-a", "z-recent"] && medium[1].completed)
        assert(medium[1].task.completionToken == "reopen-token")
        assert(snapshot.todoRows(large: true, interactive: true).filter(\.completed).map(\.id) == ["z-recent", "a-older"])
        assert(snapshot.todoRows(large: false, interactive: false).map(\.id) == ["open-a", "open-b"])
        document.todos.removeAll { !$0.isCompleted }
        let allDone = WidgetSnapshot(document: document, now: now, calendar: .current)
        assert(allDone.todoRows(large: false, interactive: true).first?.completed == true)
        print("PASS: completed Todo stays visible and reopenable on Medium and Large")
    }

    private static func focusEstimate() {
        let now = Date()
        let focus = WidgetSnapshot.Focus(id: "qa", title: "QA", running: true, confirmedSeconds: 7,
                                         runningSince: now, checkpoint: now)
        let estimate = focus.estimate(at: now)
        assert(estimate?.lowerBound == now.addingTimeInterval(-7))
        assert(estimate?.upperBound == now.addingTimeInterval(90))
        assert(focus.estimate(at: now.addingTimeInterval(90)) == nil)
        assert(WidgetSnapshot.Focus(id: "qa", title: "QA", running: false, confirmedSeconds: 7).estimate(at: now) == nil)
        assert(WidgetSnapshot.Focus(id: "qa", title: "QA", running: true, confirmedSeconds: .infinity,
                                    runningSince: now, checkpoint: now).estimate(at: now) == nil)
        assert(WidgetSnapshot.Focus(id: "qa", title: "QA", running: true, confirmedSeconds: 0,
                                    runningSince: now.addingTimeInterval(91), checkpoint: now).estimate(at: now) == nil)
        print("PASS: widget running timer estimate, safe interval bounds, paused and expiry fallbacks")
    }

    private static func rollingWindow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for parts in [(3, 8, 1), (11, 1, 0), (11, 17, 23)] {
            let now = calendar.date(from: DateComponents(year: 2026, month: parts.0, day: parts.1, hour: parts.2))!
            var document = TempoDocument()
            document.blocks = [
                TimeBlock(id: "live", title: "Live", category: .study, start: now.addingTimeInterval(-60), end: now.addingTimeInterval(1800)),
                TimeBlock(id: "overlap", title: "Overlap", category: .class, start: now.addingTimeInterval(600), end: now.addingTimeInterval(1200)),
                TimeBlock(id: "edge", title: "Edge", category: .health, start: now.addingTimeInterval(7200), end: now.addingTimeInterval(14400)),
                TimeBlock(id: "later", title: "Later", category: .personal, start: now.addingTimeInterval(18000), end: now.addingTimeInterval(21600)),
                TimeBlock(id: "all", title: "All day", category: .class, start: calendar.startOfDay(for: now),
                          end: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!, allDay: true)
            ]
            let snapshot = WidgetSnapshot(document: document, now: now, calendar: calendar)
            let window = WidgetNowWindow(snapshot: snapshot, now: now)
            assert(window.interval.duration == 10800 && window.ticks.count == 7)
            assert(window.events.map(\.id) == ["live", "overlap", "edge"])
            assert(window.live.map(\.id) == ["live"] && window.upcoming.last?.id == "later")
            assert(window.fraction(document.blocks[0].start) == 0 && window.fraction(document.blocks[2].end) == 1)
            let dates = WidgetNowWindow.timelineDates(snapshot: snapshot, now: now)
            assert(dates.first == now && dates.count <= 20 && dates.contains(now.addingTimeInterval(600)))
            document.blocks = [document.blocks[3]]
            let distant = WidgetNowWindow(snapshot: WidgetSnapshot(document: document, now: now, calendar: calendar), now: now)
            assert(distant.events.isEmpty && distant.upcoming.first?.id == "later")
            document.blocks[0].start = now.addingTimeInterval(3 * 86400)
            document.blocks[0].end = now.addingTimeInterval(3 * 86400 + 3600)
            let far = WidgetNowWindow(snapshot: WidgetSnapshot(document: document, now: now, calendar: calendar), now: now)
            assert(far.events.isEmpty && far.upcoming.first?.id == "later")
        }
        print("PASS: rolling three-hour widget geometry, clipping, overlap, all-day exclusion, distant next event, DST and midnight")
    }

    private static func routes() {
        let scheme = "tempo-widget-qa"
        for route: WidgetRoute in [.today, .calendarEvent("QA / 1#"), .newEvent(nil),
                                   .newEvent(Date(timeIntervalSince1970: 1_800_000_000)), .todoList,
                                   .todo("todo + 2"), .newTodo, .focus, .time] {
            assert(WidgetRoute(url: route.url(scheme: scheme)!, scheme: scheme) == route)
        }
        for raw in ["tempo://today", "\(scheme)://delete?id=1", "\(scheme)://event?id=1&id=2",
                    "\(scheme)://todo?id=", "\(scheme)://new-event?at=nan", "\(scheme)://today/path"] {
            assert(WidgetRoute(url: URL(string: raw)!, scheme: scheme) == nil)
        }
        let store = TodoStore(fixture: CalendarQAFixture(reference: Date(), items: [], blocks: []))
        let calendar = CalendarStore()
        calendar.openWidgetDestination(.calendarEvent("deleted"), in: store)
        assert(calendar.editor == nil)
        let start = Date()
        calendar.openWidgetDestination(.newEvent(start), in: store)
        assert(calendar.editor?.block.start == start && calendar.editor?.isNew == true && store.blocks.isEmpty)
        print("PASS: widget route validation, deleted event fallback and explicit event draft creation")
    }
}

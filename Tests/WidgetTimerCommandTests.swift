import Foundation

private final class WidgetSaveFailureManager: FileManager, @unchecked Sendable {
    var calls = 0
    var failAt: Int?
    override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool,
                                  attributes: [FileAttributeKey: Any]? = nil) throws {
        calls += 1
        if calls == failAt { throw CocoaError(.fileWriteNoPermission) }
        try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
    }
}

@MainActor enum WidgetTimerCommandTests {
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let primary = root.appendingPathComponent("primary")
        let manager = WidgetSaveFailureManager()
        let todos = TodoStore.persistent(directory: primary, manager: manager)
        var now = Date(timeIntervalSince1970: 1_900_000_000)
        let dashboard = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        dashboard.connect(to: todos)
        todos.enableWidgetPublication(WidgetPublisher(directory: root, reload: { _ in }))
        let coordinator = WidgetCommandCoordinator(todos: todos, dashboard: dashboard, directory: root,
                                                   publish: { try todos.publishCommittedWidgets() })
        func action(_ action: WidgetCommand.Action) -> WidgetCommand {
            .init(action: action, target: todos.activeSession?.id ?? "standalone", expectedToken: todos.widgetTimerToken)
        }
        let start = action(.start)
        manager.failAt = manager.calls + 1
        do { try coordinator.execute(start); assertionFailure("Failed Start reported success") } catch { }
        assert(todos.hasUnsavedChanges && todos.activeSession != nil && todos.durableSession == nil)
        let pendingID = todos.activeSession!.id
        manager.failAt = nil
        try coordinator.retry()
        assert(todos.activeSession?.id == pendingID && !todos.hasUnsavedChanges)
        print("PASS: failed widget Start retains the same unsaved session and confirms it exactly once on Retry")
        try coordinator.execute(start)
        let id = todos.activeSession!.id
        try coordinator.execute(start)
        assert(todos.activeSession?.id == id && todos.actualEntries.isEmpty)
        let emptyFinish = action(.finish)
        do { try coordinator.execute(emptyFinish); assertionFailure("Empty Finish reported success") }
        catch StorageErrorForWidgetCommand.emptySession { }
        assert(todos.activeSession?.runningSince != nil && !todos.hasUnsavedChanges)
        assert(try! coordinator.journal.read()?.phase == .rejected)
        try coordinator.retry()
        now.addTimeInterval(10)
        let pause = action(.pause)
        try coordinator.execute(pause); try coordinator.execute(pause)
        assert(todos.activeSession?.duration == 10 && todos.activeSession?.runningSince == nil)
        now.addTimeInterval(100)
        let resume = action(.resume)
        try coordinator.execute(resume); try coordinator.execute(resume)
        now.addTimeInterval(5)
        let finish = action(.finish)
        try coordinator.execute(finish); try coordinator.execute(finish)
        assert(todos.activeSession == nil && todos.actualEntries.count == 1)
        assert(todos.actualEntries[0].activeSegments?.reduce(0, { $0 + $1.duration }) == 15)
        let restored = TodoStore.persistent(directory: primary)
        assert(restored.actualEntries == todos.actualEntries && restored.activeSession == nil)
        do { try coordinator.execute(start); assertionFailure("Old idle Start created a new session") } catch { }
        try coordinator.retry()
        let newStart = action(.start)
        try coordinator.execute(newStart)
        let secondID = todos.activeSession!.id
        try coordinator.execute(finish) // An old Finish must not affect the new active session.
        assert(todos.activeSession?.id == secondID && secondID != id && todos.actualEntries.count == 1)
        print("PASS: widget timer desired-state controls, repeated intents, one session, pause exclusion, stale Start/Finish and persistent Actual consistency")

        // Each real save path fails independently, retaining in-memory state and its old durable boundary.
        for operation in [WidgetCommand.Action.pause, .resume, .finish] {
            if todos.activeSession?.runningSince == nil { try coordinator.execute(action(.resume)) }
            if operation == .resume { try coordinator.execute(action(.pause)) }
            now.addTimeInterval(10)
            let command = action(operation)
            let durable = todos.durableSession!
            // Finish saves the pause checkpoint first, then atomically finalizes. Fail the latter save.
            manager.failAt = manager.calls + (operation == .finish ? 2 : 1)
            do { try coordinator.execute(command); assertionFailure("Failed save reported success") } catch { }
            assert(todos.hasUnsavedChanges && !todos.canQuitSafely && todos.activeSession?.id == secondID)
            if operation != .finish { assert(todos.durableSession == durable) }
            else {
                assert(todos.durableSession?.runningSince == nil)
                assert(!todos.actualEntries.contains { $0.sessionID == secondID })
            }
            let disk = TodoStore.persistent(directory: primary)
            assert(disk.activeSession == todos.durableSession)
            assert(try! coordinator.journal.read()?.phase == .failed)
            manager.failAt = nil
            try coordinator.retry()
            assert(!todos.hasUnsavedChanges && (try! coordinator.journal.read()) == nil)
        }
        assert(todos.activeSession == nil && todos.actualEntries.filter { $0.sessionID == secondID }.count == 1)
        print("PASS: independent Pause/Resume saves and Finish finalization save failures; durable-boundary reload, retained session and idempotent Retry")

        // Interrupted Start: recover the same durable session, exclude unknown downtime, retry acknowledgement only.
        let interruptedStart = action(.start)
        try coordinator.execute(interruptedStart)
        let recoveringID = todos.activeSession!.id
        now.addTimeInterval(30); dashboard.refresh()
        let tokenAfterCheckpoint = todos.widgetTimerToken
        now.addTimeInterval(30); dashboard.refresh()
        assert(todos.widgetTimerToken == tokenAfterCheckpoint)
        try coordinator.journal.write(.init(command: interruptedStart, phase: .pending, date: now))
        let relaunched = TodoStore.persistent(directory: primary)
        now.addTimeInterval(3600)
        let recovered = DashboardStore(ticking: false, demo: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
        recovered.connect(to: relaunched)
        relaunched.enableWidgetPublication(WidgetPublisher(directory: root, reload: { _ in }))
        let retry = WidgetCommandCoordinator(todos: relaunched, dashboard: recovered, directory: root,
                                             publish: { try relaunched.publishCommittedWidgets() })
        try retry.retry()
        assert(relaunched.activeSession?.id == recoveringID && relaunched.activeSession?.runningSince == nil)
        assert(relaunched.activeSession?.duration == 60 && recovered.recovered)
        let recoveredFinish = WidgetCommand(action: .finish, target: recoveringID, expectedToken: relaunched.widgetTimerToken)
        try retry.execute(recoveredFinish)
        // Finish committed, but acknowledgement was interrupted. Fresh owner detects the existing session entry.
        try retry.journal.write(.init(command: recoveredFinish, phase: .pending, date: now))
        let finishedReload = TodoStore.persistent(directory: primary)
        let finishedDashboard = DashboardStore(ticking: false, demo: false, clock: { now })
        finishedDashboard.connect(to: finishedReload)
        finishedReload.enableWidgetPublication(WidgetPublisher(directory: root, reload: { _ in }))
        try WidgetCommandCoordinator(todos: finishedReload, dashboard: finishedDashboard, directory: root,
                                     publish: { try finishedReload.publishCommittedWidgets() }).retry()
        assert(finishedReload.actualEntries.filter { $0.sessionID == recoveringID }.count == 1)
        assert(finishedReload.activeSession == nil)
        print("PASS: interrupted widget Start/Finish acknowledgements, unchanged checkpoint control token, conservative same-ID recovery and exactly one Actual")
    }
}

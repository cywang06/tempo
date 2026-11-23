import Foundation

@MainActor enum WidgetCommandTests {
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let group = root.appendingPathComponent("group"), primary = root.appendingPathComponent("primary")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        let todos = TodoStore.persistent(directory: primary)
        let id = todos.create("Inline task")!
        todos.edit(id) { $0.notes = "newer app edit"; $0.urgency = 0.8; $0.importance = 0.9; $0.deadline = Date(timeIntervalSince1970: 2_000_000_000) }
        let original = todos.item(id)!
        var publicationFails = false
        let publisher = WidgetPublisher(directory: group, reload: { _ in })
        todos.enableWidgetPublication(publisher)
        let coordinator = WidgetCommandCoordinator(todos: todos, directory: group, publish: {
            if publicationFails { throw CocoaError(.fileWriteNoPermission) }
            try todos.publishCommittedWidgets()
        })
        let complete = WidgetCommand(action: .complete, target: id, expectedToken: nil)
        try coordinator.execute(complete); try coordinator.execute(complete)
        let done = todos.item(id)!
        assert(done.isCompleted && done.completionToken != nil && done.completedAt != nil)
        assert(done.notes == original.notes && done.deadline == original.deadline && done.urgency == 0.8 && done.importance == 0.9)
        assert(TodoStore.persistent(directory: primary).item(id) == done)
        let snapshot = try WidgetSnapshot.read(from: group, calendar: .current).get()
        assert(snapshot.tasks.isEmpty && snapshot.completedTasks?.first?.id == id)
        try coordinator.execute(.init(action: .reopen, target: id, expectedToken: done.completionToken))
        do { try coordinator.execute(complete); assertionFailure("Stale completion overwrote a newer reversal") } catch { }
        assert(todos.item(id)?.isCompleted == false && todos.item(id)?.completedAt == nil)
        assert(try! coordinator.journal.read()?.phase == .rejected)
        try coordinator.retry() // Reject stale operation, reconcile presentation, permit fresh actions.
        assert(try! coordinator.journal.read() == nil)
        print("PASS: authoritative widget completion/reopen, duplicate intent, stale reversal, metadata concurrency and snapshot consistency")

        let fresh = WidgetCommand(action: .complete, target: id, expectedToken: todos.item(id)?.completionToken)
        publicationFails = true
        do { try coordinator.execute(fresh); assertionFailure("Publication failure reported success") } catch { }
        assert(todos.item(id)?.isCompleted == true && !todos.hasUnsavedChanges)
        assert(try! coordinator.journal.read()?.phase == .refreshPending)
        publicationFails = false; try coordinator.retry()
        assert(todos.item(id)?.completionToken == TodoStore.persistent(directory: primary).item(id)?.completionToken)
        assert(try! coordinator.journal.read() == nil)
        print("PASS: committed primary write with failed snapshot publication reconciles without a second mutation")

        let reopen = WidgetCommand(action: .reopen, target: id, expectedToken: todos.item(id)?.completionToken)
        let bytes = try Data(contentsOf: primary.appendingPathComponent("records.json"))
        try FileManager.default.moveItem(at: primary, to: root.appendingPathComponent("saved"))
        try Data("blocked".utf8).write(to: primary)
        do { try coordinator.execute(reopen); assertionFailure("Failed primary save reported success") } catch { }
        assert(todos.hasUnsavedChanges && !todos.canQuitSafely)
        assert(try! coordinator.journal.read()?.phase == .failed)
        try FileManager.default.removeItem(at: primary)
        try FileManager.default.createDirectory(at: primary, withIntermediateDirectories: true)
        try bytes.write(to: primary.appendingPathComponent("records.json"))
        try coordinator.retry()
        assert(!todos.hasUnsavedChanges && todos.item(id)?.isCompleted == false)
        assert(TodoStore.persistent(directory: primary).item(id)?.isCompleted == false)
        print("PASS: failed primary widget mutation retains unsaved edits, prevents silent quit and persists on Retry")

        // Crash-like acknowledgement left behind after committed mutation: fresh owner reconciles current state.
        try coordinator.journal.write(.init(command: reopen, phase: .pending, date: Date()))
        let restarted = TodoStore.persistent(directory: primary)
        restarted.enableWidgetPublication(WidgetPublisher(directory: group, reload: { _ in }))
        try WidgetCommandCoordinator(todos: restarted, directory: group, publish: { try restarted.publishCommittedWidgets() }).retry()
        assert(restarted.item(id)?.isCompleted == false && (try! coordinator.journal.read()) == nil)
        let missing = WidgetCommand(action: .complete, target: "deleted", expectedToken: nil)
        do { try coordinator.execute(missing); assertionFailure("Deleted Todo recreated") } catch { }
        try coordinator.retry()
        assert(todos.items.count == 1)
        let blocked = TodoStore.unavailable("QA load error")
        let denied = WidgetCommandCoordinator(todos: blocked, directory: group, publish: { throw CocoaError(.fileReadNoPermission) })
        do { try denied.execute(complete); assertionFailure("Load failure allowed a write") } catch { }
        assert(blocked.items.isEmpty && blocked.loadFailed)
        print("PASS: interrupted acknowledgement retry, deleted record rejection and load-failure mutation safety")
    }
}

import Foundation

/// Synchronous MainActor transaction: always acts on current authoritative records.
/// Only the main app uses this coordinator; the extension never opens records.json.
@MainActor final class WidgetCommandCoordinator {
    let todos: TodoStore
    let dashboard: DashboardStore?
    let journal: WidgetCommandJournal
    let publish: () throws -> Void
    init(todos: TodoStore, dashboard: DashboardStore? = nil, directory: URL, publish: @escaping () throws -> Void) {
        self.todos = todos; self.dashboard = dashboard; journal = WidgetCommandJournal(directory: directory); self.publish = publish
    }
    func execute(_ command: WidgetCommand) throws {
        if let pending = try journal.read(), pending.command != command { throw StorageErrorForWidgetCommand.busy }
        // Persist the acknowledgement first. Failure here must leave the authoritative records untouched.
        var status = WidgetCommandStatus(command: command, phase: .pending, date: Date())
        try journal.write(status)
        do {
            guard !todos.loadFailed else { throw StorageErrorForWidgetCommand.unavailable }
            if todos.hasUnsavedChanges { todos.retrySave() }
            guard !todos.hasUnsavedChanges else { throw StorageErrorForWidgetCommand.unavailable }
            try apply(command)
            guard !todos.hasUnsavedChanges else { throw StorageErrorForWidgetCommand.unavailable }
        } catch {
            if let error = error as? StorageErrorForWidgetCommand, [.stale, .missing, .emptySession].contains(error) {
                status.phase = .rejected
            } else { status.phase = .failed }
            try? journal.write(status)
            throw error
        }
        do {
            try publish()
            try journal.clear()
        } catch {
            status.phase = .refreshPending; try? journal.write(status)
            throw error
        }
    }
    func retry() throws {
        guard let status = try journal.read() else { try publish(); return }
        if status.phase == .rejected || status.phase == .refreshPending {
            try publish(); try journal.clear(); return
        }
        try execute(status.command)
    }
    private func applyTimer(_ command: WidgetCommand) throws {
        guard let dashboard else { throw StorageErrorForWidgetCommand.unavailable }
        dashboard.refresh() // Sample the existing monotonic/wall-clock policy, never an independent clock.
        guard !todos.hasUnsavedChanges else { throw StorageErrorForWidgetCommand.unavailable }
        if command.action == .start {
            let startKey = command.expectedToken ?? "initial-idle"
            if let active = todos.activeSession {
                guard active.widgetStartToken == startKey else { throw StorageErrorForWidgetCommand.stale }
                return // Repeated Start, including a conservatively recovered paused session.
            }
            guard todos.widgetTimerToken == command.expectedToken else { throw StorageErrorForWidgetCommand.stale }
            dashboard.startStandalone(title: "Focus Session", category: .personal, todoID: nil, widgetStartToken: startKey)
            guard todos.activeSession != nil else { throw StorageErrorForWidgetCommand.unavailable }
            return
        }
        if command.action == .finish, todos.actualEntries.contains(where: { $0.sessionID == command.target }) {
            return // Even if a different session is now active, never finalize it with an old button.
        }
        guard let active = todos.activeSession, active.id == command.target else { throw StorageErrorForWidgetCommand.stale }
        if command.action == .finish {
            guard dashboard.elapsed > 0 else { throw StorageErrorForWidgetCommand.emptySession }
            // Preserve confirmed duration at the click before attempting the existing idempotent finalization.
            dashboard.checkpoint(at: dashboard.now, pause: true)
            guard !todos.hasUnsavedChanges else { throw StorageErrorForWidgetCommand.unavailable }
            dashboard.finish()
            guard todos.actualEntries.contains(where: { $0.sessionID == command.target }), todos.activeSession == nil else {
                throw StorageErrorForWidgetCommand.unavailable
            }
        } else {
            let desiredRunning = command.action == .resume
            if (active.runningSince != nil) == desiredRunning { return }
            guard todos.widgetTimerToken == command.expectedToken else { throw StorageErrorForWidgetCommand.stale }
            dashboard.togglePause()
        }
    }
    private func apply(_ command: WidgetCommand) throws {
        guard command.action == .complete || command.action == .reopen else {
            try applyTimer(command); return
        }
        guard let current = todos.item(command.target) else { throw StorageErrorForWidgetCommand.missing }
        let desired = command.action == .complete
        if current.isCompleted == desired { return } // Repeated desired-state actions do not toggle twice.
        guard current.completionToken == command.expectedToken else { throw StorageErrorForWidgetCommand.stale }
        todos.edit(current.id) { $0.isCompleted = desired }
    }
}

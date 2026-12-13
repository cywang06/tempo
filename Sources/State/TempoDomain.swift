#if !TEMPO_WIDGET_EXTENSION && !TODAY_VISUAL_QA && !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA && !CALENDAR_IMPORT_QA
import Foundation
import Combine

/// A single retained owner for both app windows and background App Intent execution.
@MainActor final class TempoDomain {
    static let shared = TempoDomain()
    let todos: TodoStore
    let dashboard: DashboardStore
    private var ownerLease: TempoStoreLease?
    private var activity: NSObjectProtocol?
    private var observation: AnyCancellable?
    private init() {
        let directory: URL
        #if WIDGET_QA
        directory = WidgetQA.directory
        #else
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tempo", isDirectory: true)
        #endif
        // A second new-version main-app process must fail closed instead of opening a stale writer.
        do {
            ownerLease = try TempoStoreLease(directory: directory)
            todos = TodoStore.persistent(directory: directory)
        } catch { todos = TodoStore.unavailable(error.localizedDescription) }
        dashboard = DashboardStore(demo: false)
        dashboard.connect(to: todos)
        todos.enableWidgetPublication()
        updateActivity()
        observation = todos.objectWillChange.sink { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateActivity() }
        }
    }
    private func updateActivity() {
        if todos.activeSession?.runningSince != nil {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                    reason: "Confirming active Tempo Focus time")
            }
        } else if let activity {
            ProcessInfo.processInfo.endActivity(activity); self.activity = nil
        }
    }
    deinit {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }
    func widgetCoordinator() throws -> WidgetCommandCoordinator {
        guard let directory = WidgetSnapshot.container(role: "command-host") else {
            throw StorageErrorForWidgetCommand.unavailable
        }
        #if WIDGET_FOCUS_ACTIONS
        let widgetDashboard: DashboardStore? = dashboard
        #else
        let widgetDashboard: DashboardStore? = nil
        #endif
        return WidgetCommandCoordinator(todos: todos, dashboard: widgetDashboard, directory: directory, publish: { [todos] in
            try todos.publishCommittedWidgets()
        })
    }
}
#endif

#if WIDGET_INLINE_ACTIONS && compiler(>=6.0)
import Foundation
import AppIntents
import WidgetKit
import OSLog
#if WIDGET_FOCUS_ACTIONS && WIDGET_HUB_TABS_QA && !TEMPO_WIDGET_EXTENSION
import AppKit
#endif

@available(macOS 26.0, *)
struct SetTodoCompletedIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Tempo Todo completion"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    // This supported mode starts in the background; no foreground continuation is requested.
    static var supportedModes: IntentModes { [.foreground(.dynamic)] }
    @Parameter(title: "Todo ID") var todoID: String
    @Parameter(title: "Completed") var completed: Bool
    @Parameter(title: "Completion token") var token: String
    init() {}
    init(id: String, completed: Bool, token: String?) {
        todoID = id; self.completed = completed; self.token = token ?? ""
    }
    @MainActor func perform() async throws -> some IntentResult {
        let command = WidgetCommand(action: completed ? .complete : .reopen, target: todoID,
                                    expectedToken: token.isEmpty ? nil : token)
        defer { WidgetSnapshot.kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) } }
        #if TEMPO_WIDGET_EXTENSION
        // Never open or mutate the private primary store from the sandboxed extension.
        throw StorageErrorForWidgetCommand.executionTarget
        #elseif !TODAY_VISUAL_QA && !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA && !CALENDAR_IMPORT_QA
        try TempoDomain.shared.widgetCoordinator().execute(command)
        #else
        throw StorageErrorForWidgetCommand.executionTarget
        #endif
        return .result()
    }
}

@available(macOS 26.0, *)
struct RetryTempoWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Retry Tempo widget change"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var supportedModes: IntentModes { [.foreground(.dynamic)] }
    @MainActor func perform() async throws -> some IntentResult {
        defer { WidgetSnapshot.kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) } }
        #if !TEMPO_WIDGET_EXTENSION && !TODAY_VISUAL_QA && !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA && !CALENDAR_IMPORT_QA
        try TempoDomain.shared.widgetCoordinator().retry()
        #else
        throw StorageErrorForWidgetCommand.executionTarget
        #endif
        return .result()
    }
}

#if WIDGET_FOCUS_ACTIONS
@available(macOS 26.0, *)
enum WidgetFocusAction: String, AppEnum {
    case start, pause, resume, finish
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Focus action"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .start: "Start", .pause: "Pause", .resume: "Resume", .finish: "Finish"
    ]
}
@available(macOS 26.0, *)
struct ControlTempoFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "Control Tempo Focus"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var supportedModes: IntentModes { [.foreground(.dynamic)] }
    @Parameter(title: "Action") var action: WidgetFocusAction
    @Parameter(title: "Session ID") var sessionID: String
    @Parameter(title: "Control token") var token: String
    init() {}
    init(_ action: WidgetFocusAction, sessionID: String?, token: String?) {
        self.action = action; self.sessionID = sessionID ?? "standalone"; self.token = token ?? ""
    }
    @MainActor func perform() async throws -> some IntentResult {
        defer { WidgetSnapshot.kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) } }
        #if !TEMPO_WIDGET_EXTENSION && !TODAY_VISUAL_QA && !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA && !CALENDAR_IMPORT_QA
        let command = WidgetCommand(action: WidgetCommand.Action(rawValue: action.rawValue)!, target: sessionID,
                                    expectedToken: token.isEmpty ? nil : token)
        try TempoDomain.shared.widgetCoordinator().execute(command)
        #if WIDGET_HUB_TABS_QA
        let visibleWindows = NSApp?.windows.filter { $0.isVisible && $0.canBecomeMain }.count ?? 0
        WidgetSnapshot.logger.notice("QA Focus action=\(action.rawValue, privacy: .public) committed visibleMainWindows=\(visibleWindows, privacy: .public)")
        #endif
        #else
        throw StorageErrorForWidgetCommand.executionTarget
        #endif
        return .result()
    }
}
#endif

#endif

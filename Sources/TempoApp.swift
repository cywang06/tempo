import SwiftUI
import AppKit

@main
struct TempoApp: App {
    @NSApplicationDelegateAdaptor(TempoLifecycle.self) private var lifecycle
    #if WIDGET_HUB_TABS_QA
    init() {
        WidgetQA.publishLayoutFixtureIfRequested()
    }
    #endif
    #if TODAY_VISUAL_QA
    @State private var todayQADark = false
    #endif
    #if CALENDAR_VISUAL_QA
    @State private var calendarQADark = false
    #endif
    #if TIME_VISUAL_QA
    @State private var qaLabel = "POPULATED"
    @State private var time = qaStore(populated: true)
    private static func qaStore(populated: Bool) -> TimeStore {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9, hour: 15))!
        let fixture = TimeQAFixture.week(calendar: calendar, populated: populated)
        let store = TimeStore(today: now, calendar: calendar, fixture: fixture)
        store.scope = .week
        return store
    }
    private static func reviewStore(range: Bool, empty: Bool = false) -> TimeStore {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9, hour: 15))!
        let store = TimeStore(today: now, calendar: calendar, fixture: TimeQAFixture.review(calendar: calendar))
        store.scope = range ? .range : .month
        store.rangeStart = calendar.date(from: DateComponents(year: 2026, month: empty ? 8 : 9, day: 1))!
        store.rangeEnd = calendar.date(from: DateComponents(year: 2026, month: empty ? 8 : 10, day: empty ? 31 : 10))!
        store.rangeMonth = store.rangeStart
        return store
    }
    #else
    @StateObject private var time = TimeStore(fixture: TimeQAFixture(referenceDate: Date(), entries: [], blocks: []))
    #endif
    #if TODAY_VISUAL_QA
    @StateObject private var todos = TodoStore.persistent(directory: TodayVisualQA.directory)
    @StateObject private var calendar = CalendarStore()
    #elseif CALENDAR_VISUAL_QA
    @StateObject private var todos = TodoStore(preferences: UserDefaults(suiteName: "tempo.calendar.qa")!, fixture: CalendarQAFixture.make("Normal Week"))
    @StateObject private var calendar = CalendarStore(calendar: CalendarQAFixture.calendar, clock: { CalendarQAFixture.now })
    #else
    #if TIME_VISUAL_QA
    @StateObject private var todos = TodoStore()
    #elseif WIDGET_QA
    @StateObject private var todos = TempoDomain.shared.todos
    #elseif CALENDAR_IMPORT_QA
    @StateObject private var todos = TodoStore.persistent(directory: CalendarImportQA.storageDirectory)
    #else
    @StateObject private var todos = TempoDomain.shared.todos
    #endif
    @StateObject private var calendar = CalendarStore()
    #endif
    #if TODAY_VISUAL_QA
    @StateObject private var store = DashboardStore(demo: false, clock: { TodayVisualQA.now })
    #elseif TIME_VISUAL_QA || CALENDAR_VISUAL_QA
    @StateObject private var store = DashboardStore()
    #elseif CALENDAR_IMPORT_QA
    @StateObject private var store = DashboardStore(demo: false)
    #else
    @StateObject private var store = TempoDomain.shared.dashboard
    #endif
    private func openWidgetLink(_ url: URL) {
        guard let scheme = Bundle.main.object(forInfoDictionaryKey: "TempoWidgetScheme") as? String,
              let route = WidgetRoute(url: url, scheme: scheme),
              !todos.loadFailed, !todos.hasUnsavedChanges,
              !todos.creatingTodo, calendar.editor?.isNew != true else { return }
        #if WIDGET_HUB_TABS_QA
        WidgetSnapshot.logger.notice("QA widget navigation link handled")
        #endif
        if calendar.editor != nil {
            guard calendar.dismissInspector(in: todos), !todos.hasUnsavedChanges else { return }
        }
        switch route {
        case .today, .focus:
            store.navigation = "Today"
        case .time:
            time.resetToToday()
            store.navigation = "Time"
        case .todoList, .newTodo, .todo:
            store.navigation = "Todo"
            todos.dismissInspector()
            if case .newTodo = route { todos.creatingTodo = true }
            if case .todo(let id) = route, todos.item(id) != nil { todos.select(id, from: .list) }
        case .calendarEvent, .newEvent:
            if store.navigation == "Calendar" {
                calendar.openWidgetDestination(route, in: todos)
            } else {
                calendar.pendingWidgetRoute = route
                store.navigation = "Calendar"
            }
        }
    }

    var body: some Scene {
        WindowGroup(Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Tempo")) {
            ContentView()
                .onAppear {
                    lifecycle.todos = todos
                    #if !CALENDAR_VISUAL_QA && !TIME_VISUAL_QA
                    store.connect(to: todos); time.connect(to: todos)
                    todos.enableWidgetPublication()
                    #endif
                }
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .onOpenURL(perform: openWidgetLink)
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in todos.publishWidgets() }
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in todos.publishWidgets() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in todos.publishWidgets() }
                .disabled(todos.loadFailed)
                .safeAreaInset(edge: .top) {
                    if let message = todos.storageError {
                        HStack {
                            Text(todos.loadFailed ? "Tempo couldn’t load your data. " + message : "Changes aren’t saved yet. " + message)
                                .font(.system(size: 12)).textSelection(.enabled)
                            Spacer()
                            Button("Retry") {
                                if todos.loadFailed { todos.reloadPersistentData() } else { todos.retrySave() }
                            }
                        }.padding(12).background(Palette.background)
                    }
                }
                .environmentObject(store).environmentObject(todos).environmentObject(time).environmentObject(calendar)
                #if TODAY_VISUAL_QA
                .onAppear { store.navigation = "Today" }
                .overlay(alignment: .bottomTrailing) { Text("ISOLATED TODAY QA").font(.system(size: 8)).padding(5).background(Palette.background) }
                .preferredColorScheme(todayQADark ? .dark : .light)
                #endif
                #if CALENDAR_VISUAL_QA
                .preferredColorScheme(calendarQADark ? .dark : .light)
                .onAppear { store.navigation = "Calendar" }
                .overlay(alignment: .bottomTrailing) { Text("ISOLATED CALENDAR QA").font(.system(size: 8)).padding(5).background(Palette.background) }
                #endif
                #if TIME_VISUAL_QA
                .overlay(alignment: .bottomTrailing) {
                    Text("ISOLATED TIME QA · \(qaLabel)")
                        .font(.system(size: 9, weight: .medium)).padding(8).background(Palette.background)
                }
                .onAppear { store.navigation = "Time" }
                #endif
        }
        .defaultSize(width: 1260, height: 960)
        .windowStyle(.hiddenTitleBar)
        .commands {
            #if WIDGET_QA
            CommandMenu("Widget QA") {
                Toggle("Simulate failed saves", isOn: $todos.simulateSaveFailure)
                Button("Retry pending save") { todos.retrySave() }
                Divider()
                Button("Load Sample Schedule") {
                    let now = Date()
                    todos.blocks = [
                        TimeBlock(id: "widget-qa-live", title: "Reading session", category: .study,
                                  start: now.addingTimeInterval(-900), end: now.addingTimeInterval(1800)),
                        TimeBlock(id: "widget-qa-next", title: "Walk in the park", category: .health,
                                  start: now.addingTimeInterval(3600), end: now.addingTimeInterval(5400))
                    ]
                    todos.items = [TodoItem(id: "widget-qa-todo", title: "Review the outline", deadline: now.addingTimeInterval(7200))]
                }
                Button("Clear Sample Schedule") { todos.blocks = []; todos.items = [] }
            }
            #endif
            #if TODAY_VISUAL_QA
            CommandMenu("Today QA") {
                Button("Populated day") { todos.blocks = DemoDay.blocks(); store.refreshPresentation() }.disabled(store.session != nil)
                Button("Empty day") { todos.blocks = []; store.refreshPresentation() }.disabled(store.session != nil)
                Button("Transition in five seconds") {
                    let now = TodayVisualQA.now
                    todos.blocks = [TimeBlock(id: "qa-transition", title: "Transition check", category: .study, start: now.addingTimeInterval(5), end: now.addingTimeInterval(15))]
                    store.refreshPresentation()
                }.disabled(store.session != nil)
                Divider()
                Button("Light appearance") { todayQADark = false }
                Button("Dark appearance") { todayQADark = true }
                Divider()
                ForEach([1120, 1260, 1470], id: \.self) { width in
                    Button("Window width \(width) pt") {
                        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
                        var frame = window.frame
                        frame.size.width = CGFloat(width)
                        window.setFrame(frame, display: true)
                    }
                }
            }
            #endif
            #if CALENDAR_IMPORT_QA
            CommandMenu("Import QA") {
                Button("Deny Synthetic Access") { Task { await CalendarImportQA.provider.setAccess(.denied) } }
                Button("Allow Synthetic Access") { Task { await CalendarImportQA.provider.setAccess(.authorized) } }
                Button("Fail Synthetic Reads") { Task { await CalendarImportQA.provider.setReadFailure(true) } }
                Button("Allow Synthetic Reads") { Task { await CalendarImportQA.provider.setReadFailure(false) } }
            }
            #endif
            #if !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA
            CommandMenu("Backup") {
                Button("Export Backup…") { BackupPanels.export(todos) }
                Button("Restore Backup…") { BackupPanels.restore(todos, calendar: calendar) }
            }
            #endif
            #if TIME_VISUAL_QA
            CommandMenu("Time QA") {
                Button("Sparse Week") { qaLabel = "SPARSE"; time = Self.qaStore(populated: false) }
                Button("Populated Week") { qaLabel = "POPULATED"; time = Self.qaStore(populated: true) }
                Button("Current Month") { qaLabel = "CURRENT MONTH"; time = Self.reviewStore(range: false) }
                Button("Multi-week Range") { qaLabel = "MULTI-WEEK RANGE"; time = Self.reviewStore(range: true) }
                Button("Empty Range") { qaLabel = "EMPTY RANGE"; time = Self.reviewStore(range: true, empty: true) }
            }
            #endif
            #if CALENDAR_VISUAL_QA
            CommandMenu("Calendar QA") {
                Button("Light appearance") { calendarQADark = false }
                Button("Dark appearance") { calendarQADark = true }
                Divider()
                ForEach(["Empty", "Normal Week", "Overlaps", "Todo scheduling", "Cross-midnight", "Month", "Deletion"], id: \.self) { scenario in
                    Button(scenario) {
                        todos.loadCalendarFixture(CalendarQAFixture.make(scenario)); calendar.cancel()
                        calendar.reference = CalendarQAFixture.now
                        calendar.scope = scenario == "Month" ? .month : .week
                        calendar.recenter += 1; store.navigation = "Calendar"
                    }
                }
                Divider()
                ForEach([1120, 1260, 1470], id: \.self) { width in
                    Button("Window width \(width) pt") {
                        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
                        var frame = window.frame
                        frame.size.width = CGFloat(width)
                        if let screen = window.screen { frame.origin.x = screen.visibleFrame.minX }
                        window.setFrame(frame, display: true)
                    }
                }
            }
            #endif
            #if TIME_VISUAL_QA || CALENDAR_VISUAL_QA
            CommandGroup(after: .newItem) {
                Button("Reset Demo") { store.reset() }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
            #endif
        }
    }
}


@MainActor final class TempoLifecycle: NSObject, NSApplicationDelegate {
    weak var todos: TodoStore?
    func applicationWillFinishLaunching(_ notification: Notification) {
        #if !TODAY_VISUAL_QA && !TIME_VISUAL_QA && !CALENDAR_VISUAL_QA && !CALENDAR_IMPORT_QA
        todos = TempoDomain.shared.todos
        #endif
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let todos, !todos.canQuitSafely else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Your changes haven’t been saved"
        alert.informativeText = "Retry saving before quitting, or cancel to keep your changes open. " + (todos.storageError ?? "")
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Retry Saving")
        alert.addButton(withTitle: "Cancel Quit")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        return todos.retryBeforeQuit() ? .terminateNow : .terminateCancel
    }
}


@MainActor enum BackupPanels {
    static func showError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "Backup couldn’t be completed"
        alert.informativeText = error.localizedDescription; alert.runModal()
    }
    static func export(_ todos: TodoStore) {
        do {
            let data = try todos.exportBackup()
            let panel = NSSavePanel(); panel.nameFieldStringValue = "Tempo-backup.json"
            panel.title = "Export Tempo Backup"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
        } catch { showError(error) }
    }
    static func restore(_ todos: TodoStore, calendar: CalendarStore) {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false; panel.title = "Restore Tempo Backup"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let document = try todos.validateBackup(Data(contentsOf: url))
            let alert = NSAlert(); alert.alertStyle = .warning
            alert.messageText = "Replace your Tempo records?"
            alert.informativeText = "This replaces all Todos, scheduled blocks and Actual records. A recovery copy of your current records will be saved first."
            alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Replace Records")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            _ = try todos.restoreBackup(document, confirmed: true)
            calendar.cancel()
        } catch { showError(error) }
    }
}

#if TODAY_VISUAL_QA
/// Compiled only into the isolated QA target. The build script replaces this path.
private enum TodayVisualQA {
    static let directory = URL(fileURLWithPath: "/tmp/tempo-today-qa-unconfigured")
    static let anchor = Date()
    static var now: Date { DemoDay.initialNow.addingTimeInterval(Date().timeIntervalSince(anchor)) }
}
#endif


#if WIDGET_QA
enum WidgetQA {
    #if WIDGET_HUB_TABS_QA
    /// Native renderer QA on the placed desktop widgets, without loading or saving records.
    @MainActor static func publishLayoutFixtureIfRequested() {
        let args = CommandLine.arguments
        guard args.count > 1, args[1] == "--qa-widget-layout" else { return }
        guard args.count == 3, ["idle", "running", "paused"].contains(args[2]),
              Bundle.main.bundleIdentifier == "local.tempo.hubtabsqa",
              let group = WidgetSnapshot.container(role: "qa-layout-fixture") else { exit(2) }
        let mode = args[2]
        let now = Date()
        var document = TempoDocument()
        document.entries = [TimeEntry(title: "QA Actual", start: now.addingTimeInterval(-90),
                                      end: now.addingTimeInterval(-70), category: .personal)]
        if mode != "idle" {
            document.activeSession = PersistentSession(
                id: "qa-layout-fixture", standalone: StandaloneSession(title: "QA Focus", category: .personal),
                segments: [DateInterval(start: now.addingTimeInterval(-30), duration: 7)],
                runningSince: mode == "running" ? now : nil, checkpoint: now)
        }
        do {
            try WidgetPublisher(directory: group).publish(document, now: now)
            RunLoop.current.run(until: now.addingTimeInterval(1))
            print("Published QA desktop layout fixture: " + mode)
            exit(0)
        } catch {
            print("Could not publish QA desktop layout fixture: " + error.localizedDescription)
            exit(1)
        }
    }
    #endif
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if WIDGET_TAB_EXPERIMENT
        .appendingPathComponent("Tempo Tabs Experiment", isDirectory: true)
        #elseif WIDGET_HUB_TABS_QA
        .appendingPathComponent("Tempo Hub Tabs QA", isDirectory: true)
        #elseif WIDGET_HUB_QA
        .appendingPathComponent("Tempo Hub QA", isDirectory: true)
        #else
        .appendingPathComponent("Tempo Widget QA", isDirectory: true)
        #endif
}
#endif

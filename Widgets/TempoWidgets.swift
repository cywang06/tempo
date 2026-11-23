import SwiftUI
import WidgetKit
import AppIntents
import OSLog

private enum Perspective: String {
    case now, todo, time
    var title: String { rawValue.uppercased() }
    var kind: String { "tempo." + rawValue }
    var route: WidgetRoute {
        switch self {
        case .now: return .today
        case .todo: return .todoList
        case .time: return .time
        }
    }
}

private struct TempoEntry: TimelineEntry {
    let date: Date
    let day: DateInterval
    let result: Result<WidgetSnapshot, WidgetSnapshot.ReadFailure>
}

private struct TempoProvider: TimelineProvider {
    let perspective: Perspective

    private func entry(at date: Date, calendar: Calendar,
                       result: Result<WidgetSnapshot, WidgetSnapshot.ReadFailure>) -> TempoEntry {
        TempoEntry(date: date, day: calendar.dateInterval(of: .day, for: date)!, result: result)
    }

    func placeholder(in context: Context) -> TempoEntry {
        entry(at: Date(), calendar: .current, result: .failure(.notInitialized))
    }

    private func load(calendar: Calendar) -> Result<WidgetSnapshot, WidgetSnapshot.ReadFailure> {
        WidgetSnapshot.read(from: WidgetSnapshot.container(role: "extension"), calendar: calendar)
    }

    func getSnapshot(in context: Context, completion: @escaping (TempoEntry) -> Void) {
        let calendar = Calendar.current
        let result = load(calendar: calendar)
        completion(entry(at: Date(), calendar: calendar, result: result))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TempoEntry>) -> Void) {
        let calendar = Calendar.current
        let result = load(calendar: calendar)
        let now = Date()
        let midnight = calendar.dateInterval(of: .day, for: now)!.end
        switch result {
        case .failure(let error):
            WidgetSnapshot.logger.info("Timeline kind=\(perspective.kind, privacy: .public) state=\(error.rawValue, privacy: .public)")
            let retry = min(midnight, now.addingTimeInterval(15 * 60))
            completion(Timeline(entries: [entry(at: now, calendar: calendar, result: result)], policy: .after(retry)))
        case .success(let snapshot):
            var dates = [now, snapshot.validUntil]
            if let checkpoint = snapshot.time.focus?.checkpoint, snapshot.time.focus?.running == true {
                let estimateEnd = checkpoint.addingTimeInterval(90)
                if estimateEnd > now && estimateEnd < snapshot.validUntil { dates.append(estimateEnd) }
            }
            if perspective == .now {
                dates += WidgetNowWindow.timelineDates(snapshot: snapshot, now: now)
            } else {
                dates += snapshot.tasks.compactMap(\.deadline).filter { $0 > now && $0 < snapshot.validUntil }
                dates.append(midnight)
            }
            let entries = Set(dates).sorted().map {
                entry(at: $0, calendar: calendar, result: $0 < snapshot.validUntil ? result : .failure(.stale))
            }
            WidgetSnapshot.logger.info("Timeline kind=\(perspective.kind, privacy: .public) state=ready entries=\(entries.count, privacy: .public)")
            completion(Timeline(entries: entries, policy: .after(min(midnight, now.addingTimeInterval(3600)))))
        }
    }
}

private struct TempoWidgetView: View {
    let entry: TempoEntry
    let perspective: Perspective
    var isHub = false
    var widgetSlotID: String? = nil
    var slotIssue: String? = nil
    var selectionAvailable = true
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var appearance
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorSchemeContrast) private var contrast
    private var large: Bool { family == .systemLarge }
    private var ink: Color { rendering == .fullColor ? (appearance == .dark ? Color(red: 0.88, green: 0.93, blue: 0.88) : Color(red: 0.13, green: 0.22, blue: 0.17)) : .primary }
    private var accent: Color { rendering == .fullColor ? (appearance == .dark ? Color(red: 0.66, green: 0.81, blue: 0.69) : Color(red: 0.23, green: 0.40, blue: 0.30)) : .primary }
    private var muted: Color { ink.opacity(contrast == .increased ? 0.9 : 0.76) }
    private func url(_ route: WidgetRoute) -> URL {
        route.url(scheme: Bundle.main.object(forInfoDictionaryKey: "TempoWidgetScheme") as? String ?? "tempo")!
    }

    private var hasInlineControls: Bool {
        #if WIDGET_HUB_TABS_QA
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    private var commandState: Result<WidgetCommandStatus?, Error> {
        #if WIDGET_HUB_TABS_QA
        guard let directory = WidgetSnapshot.container(role: "command-view") else { return .success(nil) }
        return Result { try WidgetCommandJournal(directory: directory).read() }
        #else
        return .success(nil)
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 6) {
            HStack {
                Label("TEMPO / " + perspective.title, systemImage: "circle.lefthalf.filled")
                    .font(.system(size: 10, weight: .semibold)).tracking(1).widgetAccentable()
                if let widgetSlotID, let slot = WidgetSlotID(widgetSlotID) {
                    Text("Widget \(slot.number)").font(.system(size: 8)).foregroundStyle(muted)
                }
                Spacer()
                #if WIDGET_HUB_TABS_QA
                if isHub {
                    Text("QA " + qaRendererBuild)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(muted)
                        .accessibilityLabel("QA renderer build " + qaRendererBuild)
                }
                #endif
                Text(entry.date, format: .dateTime.weekday(.abbreviated).day())
                    .font(.system(size: 11, design: .serif)).foregroundStyle(muted)
            }
            .lineLimit(1)
            if isHub { hubTabs(widgetSlotID) }
            if let slotIssue {
                Text("Widget setup").font(.system(size: 23, design: .serif))
                Text(slotIssue).font(.caption).foregroundStyle(muted)
            } else if !selectionAvailable {
                Text("Perspective unavailable").font(.system(size: 23, design: .serif))
                Text("The saved selection could not be read. Try the tab again.").font(.caption).foregroundStyle(muted)
            } else {
                content
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            appearance == .dark ? Color(red: 0.11, green: 0.16, blue: 0.13) : Color(red: 0.97, green: 0.96, blue: 0.92)
        }
        // Keep navigation explicit on interactive surfaces. A second tap during a
        // timeline refresh must not fall through to a full-widget project link.
        .widgetURL(hasInlineControls && perspective != .now ? nil : url(perspective.route))
    }

    @ViewBuilder private var content: some View {
        switch commandState {
        case .success(let status?):
            Text(status.message).font(.caption).foregroundStyle(muted)
            #if WIDGET_HUB_TABS_QA
            if #available(macOS 26.0, *) {
                Button(status.phase == .rejected ? "Refresh" : "Retry", intent: RetryTempoWidgetIntent())
                    .buttonStyle(.plain).foregroundStyle(accent)
            }
            #endif
            Link("Open Tempo", destination: url(perspective.route)).font(.caption)
        case .failure:
            Text("The pending change could not be checked. Open Tempo before making another.").font(.caption)
            Link("Open Tempo", destination: url(perspective.route)).font(.caption)
        case .success(nil):
            switch entry.result {
            case .success(let snapshot):
                switch perspective {
                case .now: now(snapshot)
                case .todo: todo(snapshot)
                case .time: time(snapshot)
                }
            case .failure(let error):
                Spacer(minLength: 0)
                Text("Open Tempo").font(.system(size: 25, weight: .medium, design: .serif))
                Text(error.message).font(.system(size: 12)).foregroundStyle(muted)
            }
        }
    }

    private func hubTabs(_ slotID: String?) -> some View {
        HStack(spacing: 3) {
            ForEach([HubPerspective.now, .todo, .time], id: \.rawValue) { mode in
                Button(intent: SetWidgetSlotPerspective(mode, slotID: slotID ?? "")) {
                    Text(mode.rawValue.uppercased()).font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(selectionAvailable && perspective.rawValue == mode.rawValue ? accent.opacity(0.17) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).disabled(slotID == nil || slotIssue != nil)
                    .accessibilityLabel("Show \(mode.rawValue.uppercased())")
                    .accessibilityValue(selectionAvailable && perspective.rawValue == mode.rawValue ? "Selected" : "")
            }
        }
    }

    @ViewBuilder private func now(_ snapshot: WidgetSnapshot) -> some View {
        let window = WidgetNowWindow(snapshot: snapshot, now: entry.date)
        let live = window.live
        let upcoming = window.upcoming
        let event = live.first ?? upcoming.first
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: large ? 7 : 5) {
                HStack(spacing: 6) {
                    Text(live.isEmpty ? (event == nil ? "OPEN TIME" : "UP NEXT") : "LIVE")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.1).foregroundStyle(accent)
                    if !large, live.count > 1 {
                        Text("+\(live.count - 1) overlapping").font(.caption).foregroundStyle(muted)
                    }
                }.lineLimit(1)
                if let event {
                    Link(destination: url(.calendarEvent(event.id))) {
                        Text(event.title).font(.system(size: large ? 25 : 20, weight: .medium, design: .serif)).lineLimit(2)
                    }
                    Text(interval(event)).font(.system(size: 12)).monospacedDigit().foregroundStyle(muted).lineLimit(1)
                    if large, live.count > 1 {
                        Text("+\(live.count - 1) overlapping").font(.caption).foregroundStyle(muted)
                    }
                    if large {
                        Divider().padding(.vertical, 4)
                        ForEach(Array(upcoming.filter { $0.id != event.id }.prefix(3))) { next in
                            Link(destination: url(.calendarEvent(next.id))) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(next.title).font(.system(size: 13, design: .serif)).lineLimit(1)
                                    Text(next.start, style: .time).font(.caption).foregroundStyle(muted)
                                }
                            }
                        }
                    }
                } else {
                    Text("Open Time").font(.system(size: large ? 25 : 20, weight: .medium, design: .serif))
                    Text("No timed events ahead today.").font(.system(size: 12)).foregroundStyle(muted).lineLimit(1)
                }
                if let allDay = snapshot.events(on: entry.day).first(where: \.allDay) {
                    Link(destination: url(.calendarEvent(allDay.id))) {
                        Text("All day · " + allDay.title).font(.caption).lineLimit(1).foregroundStyle(muted)
                    }
                }
                if large {
                    Link("New event", destination: url(.newEvent(nil))).font(.caption).foregroundStyle(accent)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if large {
                dayMap(window)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func dayMap(_ window: WidgetNowWindow) -> some View {
        let events = window.events
        return
        VStack(alignment: .leading, spacing: 4) {
            Text("NEXT 3 HOURS").font(.system(size: 10, weight: .semibold)).tracking(1)
            GeometryReader { geo in
                let height = geo.size.height
                let width = max(1, geo.size.width - 40)
                let lanes = scheduleLanes(events)
                let count = CGFloat(max(1, (lanes.values.max() ?? -1) + 1))
                let laneWidth = width / count
                ZStack(alignment: .topLeading) {
                    ForEach(window.ticks, id: \.self) { tick in
                        let fraction = window.fraction(tick)
                        Rectangle().fill(ink.opacity(0.15)).frame(width: width, height: 1)
                            .offset(x: 40, y: height * fraction)
                        Text(tick, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                            .font(.system(size: 9)).foregroundStyle(muted).offset(y: height * fraction)
                    }
                    ForEach(events) { event in
                        let top = window.fraction(event.start) * height
                        let size = max(1, window.fraction(event.end) * height - top)
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.22))
                            if size > 22 && laneWidth > 45 {
                                Text(event.title).font(.system(size: 10, design: .serif))
                                    .lineLimit(size > 40 ? 2 : 1).padding(3)
                            }
                        }
                        .frame(width: max(1, laneWidth - 2), height: size)
                        .clipped()
                        .offset(x: 40 + CGFloat(lanes[event.id] ?? 0) * laneWidth, y: top)
                    }
                    Rectangle().fill(accent).frame(width: width, height: 1.5)
                        .offset(x: 40, y: 0).widgetAccentable()
                }.accessibilityLabel("Next three hours at the last timeline update. " + events.map { $0.title + ", " + interval($0) }.joined(separator: ". "))
            }
        }
    }

    private func scheduleLanes(_ events: [WidgetSnapshot.Event]) -> [String: Int] {
        var ends: [Date] = []
        var lanes: [String: Int] = [:]
        for event in events {
            let lane = ends.firstIndex(where: { $0 <= event.start }) ?? ends.count
            if lane == ends.count { ends.append(event.end) } else { ends[lane] = event.end }
            lanes[event.id] = lane
        }
        return lanes
    }

    private func todo(_ snapshot: WidgetSnapshot) -> some View {
        let rows = snapshot.todoRows(large: large, interactive: hasInlineControls)
        return VStack(alignment: .leading, spacing: large ? 6 : 4) {
            if rows.isEmpty {
                Text("Room to breathe").font(.system(size: large ? 24 : 20, design: .serif))
                Text("No incomplete Todos.").font(.caption).foregroundStyle(muted).lineLimit(1)
            }
            ForEach(rows) { row in
                let task = row.task
                HStack(spacing: 8) {
                    #if WIDGET_HUB_TABS_QA
                    if #available(macOS 26.0, *) {
                        Button(intent: SetTodoCompletedIntent(id: task.id, completed: !row.completed, token: task.completionToken)) {
                            Image(systemName: row.completed ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18)).frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel((row.completed ? "Reopen " : "Complete ") + task.title)
                    }
                    #endif
                    Link(destination: url(.todo(task.id))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title).font(.system(size: large ? 15 : 14, weight: .medium, design: .serif)).lineLimit(1)
                                .strikethrough(row.completed)
                            if !row.completed {
                                HStack {
                                    Text(task.priority)
                                    if let due = task.deadline {
                                        Text(due, format: task.hasDeadlineTime ? .dateTime.month().day().hour().minute() : .dateTime.month().day())
                                    }
                                }.font(.caption).foregroundStyle(muted).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(row.completed ? muted : ink)
                    }
                }
            }
            if large {
                GeometryReader { geo in
                    ZStack {
                        Rectangle().fill(ink.opacity(0.20)).frame(width: 1)
                        Rectangle().fill(ink.opacity(0.20)).frame(height: 1)
                        ForEach(snapshot.tasks) { task in
                            Circle().fill(accent).frame(width: 6, height: 6)
                                .position(x: 3 + task.urgency * max(0, geo.size.width - 6),
                                          y: 3 + (1 - task.importance) * max(0, geo.size.height - 6))
                        }
                    }
                }.frame(height: 55).accessibilityLabel("Priority landscape, urgency across and importance up")
            }
            Link("New Todo", destination: url(.newTodo)).font(.caption).foregroundStyle(accent)
        }
    }

    private func time(_ snapshot: WidgetSnapshot) -> some View {
        let summary = snapshot.time
        return VStack(alignment: .leading, spacing: large ? 10 : 5) {
            #if WIDGET_HUB_TABS_QA
            if #available(macOS 26.0, *) { focusControls(summary) }
            #endif
            if let focus = summary.focus {
                if large {
                    let title = Text(focus.title).font(.system(size: 20, weight: .medium, design: .serif)).lineLimit(1)
                    if hasInlineControls { title } else { Link(destination: url(.focus)) { title } }
                }
                focusStatus(focus)
            } else if !hasInlineControls {
                Link("Open Focus Timer", destination: url(.focus))
                    .font(.system(size: large ? 20 : 16, design: .serif)).lineLimit(1)
            }
            if snapshot.day == entry.day {
                let actual = hasInlineControls && summary.actual < 60 ? focusClock(summary.actual) : duration(summary.actual)
                Text(actual + " Actual today")
                    .font(.system(size: large ? 20 : 16, design: .serif)).lineLimit(1)
                if large {
                    Text(duration(summary.scheduled) + " Scheduled · " + duration(summary.planned) + " Planned due today")
                        .font(.caption).foregroundStyle(muted)
                    ProgressView(value: min(1, max(0, summary.covered / entry.day.duration)))
                        .tint(accent).accessibilityLabel("Daily Actual coverage").accessibilityValue(duration(summary.covered))
                    ForEach(summary.categories) { category in
                        HStack { Text(category.name); Spacer(); Text(duration(category.seconds)).monospacedDigit() }
                            .font(.system(size: 12, design: .serif))
                    }
                }
            } else {
                Text("Open Tempo to refresh today’s totals.").font(.caption).foregroundStyle(muted).lineLimit(1)
            }
        }
    }

    @ViewBuilder private func focusStatus(_ focus: WidgetSnapshot.Focus) -> some View {
        if let estimate = focus.estimate(at: entry.date) {
            // Archive the same standalone timer Text on both families. The Medium-only
            // fixed-size accessibility group went blank in the desktop renderer.
            Text(timerInterval: estimate, countsDown: false)
                .font(.system(size: large ? 28 : 17, weight: .light))
                .monospacedDigit()
            if large {
                Text("Running · estimate; " + focusClock(focus.confirmedSeconds) + " confirmed")
                    .font(.caption2).foregroundStyle(muted)
            }
        } else {
            let status = focus.running ? "awaiting Tempo" : "Paused"
            Text(focusClock(focus.confirmedSeconds) + " confirmed · " + status)
                .font(.caption).foregroundStyle(muted).lineLimit(1)
        }
    }

    #if WIDGET_HUB_TABS_QA
    @available(macOS 26.0, *)
    private func focusControls(_ summary: WidgetSnapshot.TimeSummary) -> some View {
        HStack(spacing: 8) {
            if let focus = summary.focus {
                Button(intent: ControlTempoFocusIntent(focus.running ? .pause : .resume, sessionID: focus.id,
                                                        token: summary.controlToken)) {
                    Text(focus.running ? "Pause" : "Resume").frame(minWidth: 80).contentShape(Rectangle())
                }
                Button(intent: ControlTempoFocusIntent(.finish, sessionID: focus.id, token: summary.controlToken)) {
                    Text("Finish").frame(minWidth: 44).contentShape(Rectangle())
                }
            } else {
                Button(intent: ControlTempoFocusIntent(.start, sessionID: nil, token: summary.controlToken)) {
                    Text("Start Focus").frame(minWidth: 80).contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.bordered).tint(accent)
    }
    #endif

    private func interval(_ event: WidgetSnapshot.Event) -> String {
        Date.IntervalFormatStyle(date: .omitted, time: .shortened).format(event.start..<event.end)
    }
    private func focusClock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
    }
    private func duration(_ seconds: Double) -> String {
        if seconds > 0 && seconds < 60 { return "<1m" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

private func configuration(for perspective: Perspective) -> some WidgetConfiguration {
        StaticConfiguration(kind: perspective.kind, provider: TempoProvider(perspective: perspective)) {
            TempoWidgetView(entry: $0, perspective: perspective)
        }
        .configurationDisplayName("Tempo " + perspective.title)
        .description(perspective == .now ? "See what’s live and what’s next." : perspective == .todo ? "Keep your priorities in view." : "See your confirmed focus and actual time.")
        .supportedFamilies([.systemMedium, .systemLarge])
}

private struct NowWidget: Widget {
    var body: some WidgetConfiguration { configuration(for: .now) }
}
private struct TodoWidget: Widget {
    var body: some WidgetConfiguration { configuration(for: .todo) }
}
private struct TimeWidget: Widget {
    var body: some WidgetConfiguration { configuration(for: .time) }
}

@main
struct TempoWidgetBundle: WidgetBundle {
    var body: some Widget {
        #if WIDGET_TAB_EXPERIMENT
        HubTabExperimentWidget()
        #endif
        TempoHubWidget()
        NowWidget()
        TodoWidget()
        TimeWidget()
    }
}


enum HubPerspective: String, AppEnum {
    case now, todo, time
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Perspective"
    static var caseDisplayRepresentations: [HubPerspective: DisplayRepresentation] = [
        .now: "NOW", .todo: "TODO", .time: "TIME"
    ]
}

/// Explicit configuration identity. This is not a system widget-instance ID.
enum HubPresentationChannel: String, AppEnum {
    case a, b
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Shared tab channel"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.a: "A", .b: "B"]
}
struct SetHubPerspective: AppIntent {
    static var title: LocalizedStringResource = "Switch Tempo Hub Perspective"
    static var openAppWhenRun = false
    @Parameter(title: "Perspective") var perspective: HubPerspective
    @Parameter(title: "Shared tab channel") var channel: HubPresentationChannel
    init() {}
    init(_ perspective: HubPerspective, channel: HubPresentationChannel) {
        self.perspective = perspective; self.channel = channel
    }
    func perform() async throws -> some IntentResult {
        let selection = WidgetHubSelection(directory: WidgetSnapshot.container(role: "hub-tab-intent"))
        try selection.select(HubTabMode(rawValue: perspective.rawValue)!, channel: HubTabChannel(rawValue: channel.rawValue)!)
        // The system reloads the tapped widget. Also refresh other widgets of this
        // kind, which may deliberately share its channel. Other channels retain mode.
        WidgetCenter.shared.reloadTimelines(ofKind: "tempo.hub")
        return .result()
    }
}

struct HubWidgetSlot: AppEntity {
    var id: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Widget slot"
    static var defaultQuery = HubWidgetSlotQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Widget \(WidgetSlotID(id)?.number ?? 0)")
    }
}
struct HubWidgetSlotQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [HubWidgetSlot] {
        identifiers.filter { WidgetSlotID($0) != nil }.map { HubWidgetSlot(id: $0) }
    }
    func suggestedEntities() async throws -> [HubWidgetSlot] {
        let used = Set(try await configuredSlotIDs())
        return (1...24).map { "slot-\($0)" }.filter { !used.contains($0) }.prefix(12).map { HubWidgetSlot(id: $0) }
    }
    func entities(matching string: String) async throws -> [HubWidgetSlot] {
        let digits = string.filter(\.isNumber)
        guard let number = Int(digits), let slot = WidgetSlotID("slot-\(number)") else { return [] }
        return [HubWidgetSlot(id: slot.rawValue)]
    }
}
#if WIDGET_HUB_TABS_QA
private let qaRendererBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
#endif

private func configuredSlotIDs() async throws -> [String] {
    let widgets: [WidgetInfo] = try await withCheckedThrowingContinuation { continuation in
        WidgetCenter.shared.getCurrentConfigurations { continuation.resume(with: $0) }
    }
    return widgets.filter { $0.kind == "tempo.hub" }
        .compactMap { $0.widgetConfigurationIntent(of: TempoHubConfiguration.self)?.slot?.id }
}
struct SetWidgetSlotPerspective: AppIntent {
    static var title: LocalizedStringResource = "Switch Tempo widget perspective"
    static var openAppWhenRun = false
    @Parameter(title: "Perspective") var perspective: HubPerspective
    @Parameter(title: "Widget slot") var slotID: String
    init() {}
    init(_ perspective: HubPerspective, slotID: String) { self.perspective = perspective; self.slotID = slotID }
    func perform() async throws -> some IntentResult {
        guard WidgetSlotID(slotID) != nil else { throw WidgetSlotSelection.Failure.invalidSlot }
        guard !(try await WidgetSlotID.collides(slotID, configuredIDs: configuredSlotIDs())) else {
            throw WidgetSlotSelection.Failure.invalidSlot
        }
        try WidgetSlotSelection(directory: WidgetSnapshot.container(role: "slot-intent"))
            .select(HubTabMode(rawValue: perspective.rawValue)!, for: slotID)
        #if WIDGET_HUB_TABS_QA
        WidgetSnapshot.logger.notice("QA tab committed build=\(qaRendererBuild, privacy: .public) slot=\(slotID, privacy: .public) perspective=\(perspective.rawValue, privacy: .public)")
        #endif
        // WidgetKit reloads the interacted widget when this intent returns.
        // A slot write is local presentation state; do not request a reload for every Hub.
        return .result()
    }
}
struct TempoHubConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Tempo Hub"
    static var description = IntentDescription("One-time setup: choose a different widget slot for each copy. Then switch using the tabs.")
    @Parameter(title: "Widget slot") var slot: HubWidgetSlot?
    @Parameter(title: "Initial perspective", default: .now) var perspective: HubPerspective
}
private struct HubEntry: TimelineEntry {
    let entry: TempoEntry
    let perspective: Perspective
    var slotID: String? = nil
    var slotIssue: String? = nil
    var selectionAvailable = true
    var date: Date { entry.date }
}
private struct HubProvider: AppIntentTimelineProvider {
    private func selection(_ configuration: TempoHubConfiguration, preview: Bool) async -> (HubTabMode?, String?) {
        guard let id = configuration.slot?.id, WidgetSlotID(id) != nil else {
            return (nil, "Edit Widget once and choose an unused Widget slot. Each copy needs a different slot.")
        }
        do {
            if !preview, try await WidgetSlotID.collides(id, configuredIDs: configuredSlotIDs()) {
                return (nil, "This slot is used by another copy. Choose a different slot in Edit Widget; tabs are paused to avoid linked changes.")
            }
            return (try WidgetSlotSelection(directory: WidgetSnapshot.container(role: "slot-provider"))
                .mode(for: id, initial: HubTabMode(rawValue: configuration.perspective.rawValue)!), nil)
        } catch { return (nil, "The slot could not be checked. Retry after WidgetKit refreshes.") }
    }
    func placeholder(in context: Context) -> HubEntry {
        HubEntry(entry: TempoProvider(perspective: .now).placeholder(in: context), perspective: .now,
                 slotIssue: "Choose a unique slot in Edit Widget.")
    }
    func snapshot(for configuration: TempoHubConfiguration, in context: Context) async -> HubEntry {
        let (mode, issue) = await selection(configuration, preview: context.isPreview)
        let perspective = Perspective(rawValue: mode?.rawValue ?? configuration.perspective.rawValue) ?? .now
        return await withCheckedContinuation { continuation in
            TempoProvider(perspective: perspective).getSnapshot(in: context) {
                continuation.resume(returning: HubEntry(entry: $0, perspective: perspective,
                    slotID: configuration.slot?.id, slotIssue: issue, selectionAvailable: mode != nil))
            }
        }
    }
    func timeline(for configuration: TempoHubConfiguration, in context: Context) async -> Timeline<HubEntry> {
        let (mode, issue) = await selection(configuration, preview: context.isPreview)
        #if WIDGET_HUB_TABS_QA
        let slot = configuration.slot.flatMap { WidgetSlotID($0.id)?.rawValue } ?? "unassigned"
        WidgetSnapshot.logger.notice("QA Hub timeline build=\(qaRendererBuild, privacy: .public) slot=\(slot, privacy: .public) perspective=\(mode?.rawValue ?? "unavailable", privacy: .public) preview=\(context.isPreview, privacy: .public)")
        #endif
        let perspective = Perspective(rawValue: mode?.rawValue ?? configuration.perspective.rawValue) ?? .now
        return await withCheckedContinuation { continuation in
            TempoProvider(perspective: perspective).getTimeline(in: context) { timeline in
                continuation.resume(returning: Timeline(entries: timeline.entries.map {
                    HubEntry(entry: $0, perspective: perspective, slotID: configuration.slot?.id,
                             slotIssue: issue, selectionAvailable: mode != nil)
                }, policy: timeline.policy))
            }
        }
    }
}

private struct TempoHubWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "tempo.hub", intent: TempoHubConfiguration.self, provider: HubProvider()) {
            TempoWidgetView(entry: $0.entry, perspective: $0.perspective,
                            isHub: true, widgetSlotID: $0.slotID, slotIssue: $0.slotIssue,
                            selectionAvailable: $0.selectionAvailable)
        }
        #if WIDGET_HUB_TABS_QA
        .configurationDisplayName("Tempo Widget QA · Hub")
        #else
        .configurationDisplayName("Tempo Hub")
        #endif
        .description("Choose a unique Widget slot once, then click NOW, TODO or TIME. Duplicate slots pause tab actions instead of silently linking copies.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

#if WIDGET_TAB_EXPERIMENT
// Deliberately separate from the complete Hub until desktop acceptance passes.
enum TabExperimentChannel: String, AppEnum {
    case a, b
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Channel"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.a: "A", .b: "B"]
}
struct TabExperimentConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Hub Tabs Experiment"
    @Parameter(title: "Channel", default: .a) var channel: TabExperimentChannel
}
struct SelectExperimentTab: AppIntent {
    static var title: LocalizedStringResource = "Switch QA Hub Tab"
    static var openAppWhenRun = false
    @Parameter(title: "Perspective") var perspective: HubPerspective
    @Parameter(title: "Channel") var channel: TabExperimentChannel
    init() {}
    init(_ perspective: HubPerspective, channel: TabExperimentChannel) {
        self.perspective = perspective; self.channel = channel
    }
    func perform() async throws -> some IntentResult {
        let selection = WidgetHubSelection(directory: WidgetSnapshot.container(role: "tab-intent"))
        do {
            try selection.select(HubTabMode(rawValue: perspective.rawValue)!,
                                 channel: HubTabChannel(rawValue: channel.rawValue)!)
            WidgetSnapshot.logger.info("Tab experiment committed mode=\(perspective.rawValue, privacy: .public) channel=\(channel.rawValue, privacy: .public)")
            WidgetCenter.shared.reloadTimelines(ofKind: "tempo.tabs.experiment")
        } catch {
            // Never claim the requested mode is selected after a failed write.
            WidgetSnapshot.logger.error("Tab experiment failed code=\((error as NSError).code, privacy: .public)")
            throw error
        }
        return .result()
    }
}
private struct TabExperimentEntry: TimelineEntry {
    let date: Date
    let channel: TabExperimentChannel
    let mode: HubTabMode?
}
private struct TabExperimentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TabExperimentEntry {
        TabExperimentEntry(date: Date(), channel: .a, mode: nil)
    }
    private func entry(_ configuration: TabExperimentConfiguration) -> TabExperimentEntry {
        let selection = WidgetHubSelection(directory: WidgetSnapshot.container(role: "tab-provider"))
        let mode = try? selection.mode(for: HubTabChannel(rawValue: configuration.channel.rawValue)!)
        WidgetSnapshot.logger.info("Tab experiment rendering mode=\(mode?.rawValue ?? "unavailable", privacy: .public) channel=\(configuration.channel.rawValue, privacy: .public)")
        return TabExperimentEntry(date: Date(), channel: configuration.channel, mode: mode)
    }
    func snapshot(for configuration: TabExperimentConfiguration, in context: Context) async -> TabExperimentEntry { entry(configuration) }
    func timeline(for configuration: TabExperimentConfiguration, in context: Context) async -> Timeline<TabExperimentEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }
}
private struct HubTabExperimentWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "tempo.tabs.experiment", intent: TabExperimentConfiguration.self,
                               provider: TabExperimentProvider()) { entry in
            VStack(alignment: .leading, spacing: 18) {
                Text("TEMPO / TAB EXPERIMENT").font(.caption).tracking(1)
                HStack(spacing: 4) {
                    ForEach([HubPerspective.now, .todo, .time], id: \.rawValue) { mode in
                        Button(intent: SelectExperimentTab(mode, channel: entry.channel)) {
                            Text(mode.rawValue.uppercased()).font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 7)
                                .background(entry.mode?.rawValue == mode.rawValue ? Color.green.opacity(0.24) : .clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                        }.buttonStyle(.plain)
                            .accessibilityLabel("Show \(mode.rawValue.uppercased())")
                            .accessibilityValue(entry.mode?.rawValue == mode.rawValue ? "Selected" : "")
                    }
                }
                if let mode = entry.mode {
                    Label(mode.rawValue.uppercased(), systemImage: mode == .now ? "sun.max" : mode == .todo ? "checklist" : "chart.bar")
                        .font(.system(size: 30, weight: .medium, design: .serif)).invalidatableContent()
                    Text(mode == .now ? "Now test content" : mode == .todo ? "Todo test content" : "Time test content")
                } else {
                    Text("Selection unavailable").font(.headline)
                    Text("No new perspective has been confirmed.").font(.caption)
                }
                Spacer(minLength: 0)
                Text("Channel \(entry.channel.rawValue.uppercased()) · widgets using this channel share tabs")
                    .font(.caption).foregroundStyle(.secondary)
            }.containerBackground(for: .widget) { Color(red: 0.96, green: 0.96, blue: 0.92) }
        }
        .configurationDisplayName("Hub Tabs Experiment")
        .description("QA only. Click NOW, TODO and TIME directly. Same channel shares mode; choose A/B to test independence.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
#endif

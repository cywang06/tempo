import SwiftUI

struct CalendarAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, new in new }) }
}
extension View {
    func calendarAnchor(_ id: String) -> some View {
        background(GeometryReader { geo in Color.clear.preference(key: CalendarAnchorKey.self, value: [id: geo.frame(in: .named("calendarPage"))]) })
    }
}

struct CalendarPage: View {
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    @State private var showingImport = false
    @State private var anchors: [String: CGRect] = [:]
    @State private var inspectorAnchor = CGRect(x: 300, y: 170, width: 100, height: 40)
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 18) {
                    header
                    if calendar.scope == .month { CalendarMonthView() }
                    else if calendar.usesContextPanel { CalendarDayWorkspace() }
                    else { CalendarTimeGrid() }
                    HStack(spacing: 16) {
                        ForEach(Category.allCases, id: \.self) { category in
                            HStack(spacing: 5) { Circle().fill(category.tint).frame(width: 5, height: 5); Text(category.rawValue) }
                        }
                        Spacer()
                        Text("Double-click or drag to set time aside").lineLimit(1)
                    }.font(CalendarDesign.compact).foregroundStyle(Palette.muted)
                }.padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 18)
                if let day = calendar.overflowDate, calendar.editor == nil {
                    let anchor = anchors["overflow-" + day.description] ?? calendar.anchor
                    let events = CalendarLayout.events(todos.blocks, on: day, calendar: calendar.calendar)
                    let frame = InspectorPlacement.frame(anchor: anchor, workspace: geo.size, width: 300, height: min(420, CGFloat(events.count) * 34 + 74))
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(day.formatted(.dateTime.month(.wide).day())).font(CalendarDesign.heading).monospacedDigit()
                            Spacer()
                            Button { calendar.overflowDate = nil } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).accessibilityLabel("Close date events")
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(events) { block in
                                    Button { calendar.inspect(block, anchor: anchor) } label: {
                                        HStack(spacing: 8) {
                                            Circle().fill(block.category.tint).frame(width: 6, height: 6)
                                            Text(block.title).lineLimit(2)
                                            Spacer(minLength: 0)
                                            if block.isAllDay { Text("All day").font(CalendarDesign.compact).foregroundStyle(Palette.muted) }
                                        }.font(CalendarDesign.metadata).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                                    }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(block.title).help(block.title)
                                }
                            }
                        }
                    }.padding(16).frame(width: frame.width, height: frame.height)
                        .modifier(CalendarSurface(floating: true))
                        .offset(x: frame.minX, y: frame.minY).zIndex(9)
                }
            }.coordinateSpace(name: "calendarPage")
                .onPreferenceChange(CalendarAnchorKey.self) { anchors = $0 }
                .onChange(of: calendar.editor?.id) { _, id in
                    if id != nil { inspectorAnchor = anchors[calendar.anchorID ?? ""] ?? calendar.anchor }
                }
                .popover(isPresented: Binding(get: { calendar.editor != nil && !calendar.usesContextPanel }, set: { shown in
                    if !shown { calendar.dismissInspector(in: todos) }
                }), attachmentAnchor: .rect(.rect(inspectorAnchor)), arrowEdge: inspectorAnchor.midX > geo.size.width / 2 ? .leading : .trailing) {
                    if let editor = calendar.editor {
                        CalendarInspector(blockID: editor.id).id(editor.id)
                            .frame(width: 350, height: min(620, max(320, geo.size.height - 32)))
                            .background(Palette.surface)
                            .interactiveDismissDisabled(!editor.isNew && !editor.block.isValid(calendar: calendar.calendar))
                    }
                }
                .onExitCommand { calendar.escape(in: todos) }
                .background {
                    // Keep Escape available after a text field relinquishes first responder.
                    Button("Cancel calendar editing") { calendar.escape(in: todos) }
                        .keyboardShortcut(.escape, modifiers: [])
                        .hidden().accessibilityHidden(true)
                        .disabled(calendar.editor == nil)
                }
                .onChange(of: todos.blocks.map(\.id)) { _, ids in
                    if let editing = calendar.editor, !editing.isNew, !ids.contains(editing.id) { calendar.cancel() }
                }
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in calendar.refresh() }
        }.foregroundStyle(Palette.ink)
            .onAppear {
                guard let route = calendar.pendingWidgetRoute else { return }
                calendar.pendingWidgetRoute = nil
                calendar.openWidgetDestination(route, in: todos)
            }
            .sheet(isPresented: $showingImport) { CalendarImportSheet() }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Calendar").font(CalendarDesign.title).tracking(-0.8)
                Text("\(TimeText.duration(todos.blocks.reduce(0) { $0 + $1.scheduled(in: calendar.interval) })) scheduled")
                    .font(CalendarDesign.metadata).foregroundStyle(Palette.muted)
                Spacer()
                Picker("Calendar view", selection: Binding(get: { calendar.scope }, set: { value in
                    calendar.saveExisting(in: todos); calendar.cancel(); calendar.scope = value
                })) {
                    ForEach(CalendarScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 194)
                Button {
                    calendar.saveExisting(in: todos); showingImport = true
                } label: { Label("Import", systemImage: "calendar.badge.plus") }
                    .buttonStyle(.borderless).font(CalendarDesign.metadata)
                    .accessibilityLabel("Import from Apple Calendar")
                    .disabled(calendar.editor?.isNew == true || todos.hasUnsavedChanges)
                    .help("Import a one-time copy. Confirm or cancel any new block draft first.")
                Button { calendar.saveExisting(in: todos); calendar.newBlock() } label: { Label("New block", systemImage: "plus") }
                    .buttonStyle(QuietButton(prominent: true, serif: true)).accessibilityLabel("New calendar block")
            }
            HStack {
                Text(periodTitle).font(CalendarDesign.heading)
                Spacer()
                Text(calendar.calendar.timeZone.abbreviation(for: calendar.reference) ?? "Local time").font(CalendarDesign.compact).foregroundStyle(Palette.muted)
                Button { calendar.navigate(-1, in: todos) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous calendar period")
                Button("Today") { calendar.today(in: todos) }
                Button { calendar.navigate(1, in: todos) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next calendar period")
            }.buttonStyle(.borderless).font(CalendarDesign.metadata)
        }
    }
    private var periodTitle: String {
        let f = DateFormatter(); f.calendar = calendar.calendar; f.timeZone = calendar.calendar.timeZone
        f.dateFormat = calendar.scope == .month ? "MMMM yyyy" : "MMM d, yyyy"
        if calendar.scope != .week { return f.string(from: calendar.reference) }
        return "\(f.string(from: calendar.interval.start)) – \(f.string(from: calendar.calendar.date(byAdding: .day, value: -1, to: calendar.interval.end)!))"
    }
}

struct CalendarTimeGrid: View {
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    private let gutter: CGFloat = 52
    private let hourHeight: CGFloat = 46
    @State private var initialized = false
    @State private var gestureBlock: TimeBlock?
    @State private var gestureCancelled = false
    @State private var gestureRevision = 0
    private var days: [Date] { calendar.dates }
    private var hours: Int { Int(days.map { CalendarLayout.day($0, calendar: calendar.calendar).duration / 3600 }.max() ?? 24) }
    private var transitionWeek: Bool { days.contains { CalendarLayout.day($0, calendar: calendar.calendar).duration != 86400 } }
    var body: some View {
        GeometryReader { geo in
            let column = (geo.size.width - gutter) / CGFloat(days.count)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("ALL DAY").font(CalendarDesign.compact).foregroundStyle(Palette.muted).frame(width: gutter)
                    ForEach(days, id: \.self) { day in dayHeader(day, width: column) }
                }
                if transitionWeek {
                    Text("Clock-change week · rows measure elapsed hours; local times appear in each column")
                        .font(CalendarDesign.compact).foregroundStyle(Palette.muted).padding(4)
                }
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        ZStack(alignment: .topLeading) {
                            VStack(spacing: 0) {
                                ForEach(0..<hours, id: \.self) { hour in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(transitionWeek ? "+\(hour)h" : hourLabel(hour)).monospacedDigit()
                                            .font(CalendarDesign.compact).foregroundStyle(Palette.muted).frame(width: gutter - 8, alignment: .trailing)
                                        Rectangle().fill(Palette.line).frame(height: 0.5)
                                    }.frame(height: hourHeight, alignment: .top).id(hour)
                                }
                                Text("24:00").font(CalendarDesign.compact).foregroundStyle(Palette.muted).frame(width: gutter, height: 14)
                            }
                            HStack(alignment: .top, spacing: 0) {
                                Color.clear.frame(width: gutter)
                                ForEach(Array(days.enumerated()), id: \.element) { index, day in
                                    dayColumn(day, index: index, width: column)
                                }
                            }
                        }.frame(height: CGFloat(hours) * hourHeight + 16)
                            .coordinateSpace(name: "timeGrid")
                    }.onAppear {
                        if !initialized { proxy.scrollTo(initialHour, anchor: .top); initialized = true }
                    }.onChange(of: calendar.recenter) { _, _ in proxy.scrollTo(initialHour, anchor: .top) }
                }
            }.clipShape(RoundedRectangle(cornerRadius: CalendarDesign.radius))
                .modifier(CalendarSurface())
                .onExitCommand { gestureCancelled = true; calendar.escape(in: todos) }
        }
    }
    private var initialHour: Int { min(max(0, calendar.calendar.component(.hour, from: calendar.now) - 2), max(0, hours - 12)) }
    private func hourLabel(_ hour: Int) -> String { hour == 0 ? "12 AM" : hour < 12 ? "\(hour) AM" : hour == 12 ? "12 PM" : "\(hour - 12) PM" }
    private func dayHeader(_ day: Date, width: CGFloat) -> some View {
        let events = CalendarLayout.events(todos.blocks, on: day, calendar: calendar.calendar).filter(\.isAllDay)
        return VStack(alignment: .leading, spacing: 7) {
            Button { calendar.selectDay(day, in: todos); calendar.scope = .day } label: {
                HStack(spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated))).font(CalendarDesign.compact)
                    Text("\(calendar.calendar.component(.day, from: day))").font(CalendarDesign.heading).monospacedDigit()
                }.foregroundStyle(calendar.calendar.isDate(day, inSameDayAs: calendar.now) ? Palette.accent : Palette.ink)
            }.buttonStyle(.plain).help("Open this day")
            ScrollView(.vertical) {
                VStack(spacing: 3) {
                    ForEach(events) { block in
                        Button { calendar.saveExisting(in: todos); calendar.inspect(block, anchorID: block.id + day.description) } label: {
                            Text(block.title).font(CalendarDesign.compact.weight(.medium)).lineLimit(1).padding(4)
                                .frame(maxWidth: .infinity, alignment: .leading).background(block.category.wash, in: RoundedRectangle(cornerRadius: 4))
                        }.buttonStyle(.plain).calendarAnchor(block.id + day.description).accessibilityLabel("All day: \(block.title), \(block.category.rawValue)")
                    }
                    if events.isEmpty { Text(" ").font(CalendarDesign.compact).padding(4) }
                }
            }.frame(height: 44)
        }.padding(.horizontal, 7).padding(.top, 12).padding(.bottom, 7).frame(width: width)
            .background(calendar.calendar.isDate(day, inSameDayAs: calendar.now) ? Palette.accent.opacity(0.055) : Color.clear)
            .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 0.5) }
    }
    private func dayColumn(_ day: Date, index: Int, width: CGFloat) -> some View {
        let interval = CalendarLayout.day(day, calendar: calendar.calendar)
        let height = interval.duration / 3600 * hourHeight
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.001)).frame(width: width, height: height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 5).onChanged { value in
                    if gestureBlock == nil {
                        calendar.deselect(in: todos)
                        gestureCancelled = false; gestureRevision = calendar.interactionRevision
                        let start = CalendarLayout.date(at: value.startLocation.y, on: day, hourHeight: hourHeight, calendar: calendar.calendar)
                        gestureBlock = TimeBlock(id: UUID().uuidString, title: "New block", category: calendar.lastCategory, start: start, end: start.addingTimeInterval(900))
                    }
                    guard !gestureCancelled, gestureRevision == calendar.interactionRevision, let origin = gestureBlock else { return }
                    let target = CalendarLayout.date(at: value.location.y, on: day, hourHeight: hourHeight, calendar: calendar.calendar)
                    var draft = origin
                    draft.start = min(origin.start, target)
                    draft.end = max(origin.start.addingTimeInterval(900), target)
                    calendar.preview = draft
                }.onEnded { value in
                    defer { gestureBlock = nil }
                    guard !gestureCancelled, gestureRevision == calendar.interactionRevision, let preview = calendar.preview else { return }
                    calendar.anchor = CGRect(x: gutter + CGFloat(index) * width, y: 200, width: width, height: 40)
                    calendar.newBlock(start: preview.start, end: preview.end)
                })
                .gesture(SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture(count: 1)).onEnded { result in
                    guard case let .first(value) = result else {
                        if calendar.usesContextPanel { calendar.deselect(in: todos) }; return
                    }
                    calendar.saveExisting(in: todos)
                    let start = CalendarLayout.date(at: value.location.y, on: day, hourHeight: hourHeight, calendar: calendar.calendar)
                    calendar.anchor = CGRect(x: gutter + CGFloat(index) * width, y: 200, width: width, height: 40)
                    calendar.newBlock(start: start)
                })
            Rectangle().fill(Palette.line).frame(width: 0.5, height: height).allowsHitTesting(false)
            if transitionWeek {
                ForEach(0..<Int(interval.duration / 3600), id: \.self) { h in
                    Text(TimeText.time(interval.start.addingTimeInterval(Double(h) * 3600))).font(.system(size: 8)).foregroundStyle(Palette.muted)
                        .offset(x: 3, y: CGFloat(h) * hourHeight).allowsHitTesting(false)
                }
            }
            if calendar.now >= interval.start, calendar.now < interval.end {
                HStack(spacing: 0) { Circle().fill(Palette.accent).frame(width: 5, height: 5); Rectangle().fill(Palette.accent).frame(height: 1) }
                    .frame(width: width).offset(y: calendar.now.timeIntervalSince(interval.start) / 3600 * hourHeight).allowsHitTesting(false).accessibilityLabel("Current time")
            }
            ForEach(CalendarLayout.segments(todos.blocks, on: day, calendar: calendar.calendar)) { segment in
                CalendarBlockView(segment: segment, day: day, columnWidth: width, hourHeight: hourHeight)
                    .frame(width: max(4, width / CGFloat(segment.lanes) - 5), height: segment.height(hourHeight: hourHeight), alignment: .top)
                    .offset(x: CGFloat(segment.lane) * width / CGFloat(segment.lanes) + 3, y: segment.y(day: interval.start, hourHeight: hourHeight))
            }
            if let preview = calendar.preview, !preview.isAllDay, preview.start < interval.end, preview.end > interval.start {
                let start = max(preview.start, interval.start), end = min(preview.end, interval.end)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preview.title.isEmpty ? "New block" : preview.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text("\(TimeText.time(preview.start)) – \(TimeText.time(preview.end)) · \(TimeText.duration(preview.duration))").font(CalendarDesign.compact).lineLimit(2)
                    if CalendarLayout.overlaps(preview, blocks: todos.blocks) { Text("Overlaps scheduled time").font(CalendarDesign.compact) }
                }.padding(5).frame(width: width - 6, height: end.timeIntervalSince(start) / 3600 * hourHeight, alignment: .topLeading)
                    .background(preview.category.wash.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Palette.accent, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .clipped().offset(x: 3, y: start.timeIntervalSince(interval.start) / 3600 * hourHeight).allowsHitTesting(false)
            }

        }.frame(width: width, height: CGFloat(hours) * hourHeight, alignment: .topLeading)
    }
}

struct CalendarBlockView: View {
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    let segment: CalendarSegment
    let day: Date
    let columnWidth: CGFloat
    let hourHeight: CGFloat
    @State private var origin: TimeBlock?
    @State private var cancelled = false
    @State private var gestureRevision = 0
    @State private var hovered = false
    @FocusState private var keyboardFocused: Bool
    private var selected: Bool { calendar.editor?.id == block.id }
    private var emphasized: Bool { selected || hovered || keyboardFocused }
    private var block: TimeBlock { segment.block }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(block.title).font(segment.lanes > 1 ? CalendarDesign.compact.weight(.medium) : CalendarDesign.event).lineLimit(segment.height(hourHeight: hourHeight) > 65 ? 4 : 2).minimumScaleFactor(0.85)
            if segment.height(hourHeight: hourHeight) > 35 && columnWidth / CGFloat(segment.lanes) > 65 { Text(TimeText.range(block)).font(CalendarDesign.compact).monospacedDigit().lineLimit(1) }
            if calendar.scope == .day && segment.height(hourHeight: hourHeight) > 65 {
                Text(block.location.isEmpty ? block.category.rawValue : block.location).font(CalendarDesign.compact).foregroundStyle(Palette.muted)
            }
        }.padding(.horizontal, segment.lanes > 1 ? 4 : 7).padding(.vertical, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(block.category.wash, in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(block.category.tint).frame(width: 3).padding(.vertical, 4) }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(emphasized ? Palette.accent : block.category.tint.opacity(0.22), lineWidth: selected || keyboardFocused ? 1.5 : 0.75))
            .clipped()
            .shadow(color: .black.opacity(selected ? 0.10 : hovered ? 0.045 : 0), radius: selected ? 5 : 2, y: 2)
            .contentShape(Rectangle())
            .onTapGesture { calendar.saveExisting(in: todos); calendar.inspect(block, anchorID: block.id + day.description) }.onHover { hovered = $0 }
            .gesture(drag(edge: 0))
            .overlay(alignment: .top) { if segment.start == block.start { handle(edge: -1) } }
            .overlay(alignment: .bottom) { if segment.end == block.end { handle(edge: 1) } }
            .opacity(calendar.preview?.id == block.id ? 0.35 : 1)
            .calendarAnchor(block.id + day.description)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(block.title), \(block.category.rawValue), \(TimeText.range(block))")
            .help("\(block.title) · \(TimeText.range(block)) · \(block.category.rawValue)")
            .accessibilityAddTraits(.isButton)
            .focusable().focused($keyboardFocused)
            .onKeyPress(.return) { calendar.saveExisting(in: todos); calendar.inspect(block, anchorID: block.id + day.description); return .handled }
            .accessibilityAction { calendar.saveExisting(in: todos); calendar.inspect(block, anchorID: block.id + day.description) }
            .contextMenu { Button("Edit block") { calendar.saveExisting(in: todos); calendar.inspect(block) }; Button("Delete block", role: .destructive) { todos.deleteBlock(block.id) } }
            .onExitCommand { cancelled = true; calendar.escape(in: todos) }
    }
    private func handle(edge: Int) -> some View {
        Capsule().fill(block.category.tint.opacity(emphasized ? 0.9 : 0)).frame(width: 18, height: 2)
            .frame(maxWidth: .infinity).frame(height: min(7, segment.height(hourHeight: hourHeight) / 3)).contentShape(Rectangle()).gesture(drag(edge: edge))
            .help(edge < 0 ? "Drag to change start" : "Drag to change end")
    }
    private func drag(edge: Int) -> some Gesture {
        DragGesture(minimumDistance: 4).onChanged { value in
            if origin == nil {
                calendar.saveExisting(in: todos)
                origin = todos.block(block.id) ?? block
                cancelled = false; gestureRevision = calendar.interactionRevision
                if !calendar.usesContextPanel { calendar.editor = nil }
            }
            guard !cancelled, gestureRevision == calendar.interactionRevision, let original = origin else { return }
            let shift = calendar.scope == .week ? Int((value.translation.width / columnWidth).rounded()) : 0
            let next = CalendarLayout.adjusted(original, seconds: Double(value.translation.height / hourHeight) * 3600,
                                               days: shift, edge: edge, calendar: calendar.calendar)
            calendar.preview = next
        }.onEnded { _ in
            if !cancelled, gestureRevision == calendar.interactionRevision, let next = calendar.preview, next.id == block.id { calendar.commitGesture(next, in: todos) }
            calendar.preview = nil; origin = nil
        }
    }
}

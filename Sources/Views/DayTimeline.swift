import SwiftUI

/// The canvas uses elapsed hours in the local calendar day, including 23/25-hour days.
struct DayTimeline: View {
    @EnvironmentObject var store: DashboardStore
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    var hourHeight: CGFloat = 42
    var compact = false
    @State private var didPosition = false
    private var period: DateInterval { CalendarLayout.day(store.day, calendar: calendar.calendar) }
    private var hours: Int { Int(ceil(period.duration / 3600)) }
    private var canvasHeight: CGFloat { CGFloat(period.duration / 3600) * hourHeight }
    private var initialHour: Int {
        TodayTimelineGeometry.initialHour(now: store.now, day: store.day, calendar: calendar.calendar)
    }
    private func y(_ date: Date) -> CGFloat { CGFloat(date.timeIntervalSince(period.start) / 3600) * hourHeight }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 8) {
                Text("The shape of your day").font(.system(size: compact ? 18 : 20, weight: .medium, design: .serif)).tracking(-0.5)
                HStack {
                    Text("\(TimeText.duration(store.planned)) scheduled · \(TimeText.duration(TodayTimelineGeometry.free(in: period, blocks: todos.blocks))) free")
                    Spacer(minLength: 0)
                    if !compact { Text("12 AM – 12 AM") }
                }.font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line)
                    ForEach(store.blocks.filter { !$0.isAllDay && $0.scheduled(in: period) > 0 }) { block in
                        Rectangle().fill(block.category.tint.opacity(0.55))
                            .frame(width: max(0, min(bar.size.width, bar.size.width * block.scheduled(in: period) / period.duration)))
                            .offset(x: bar.size.width * CGFloat(max(0, max(block.start, period.start).timeIntervalSince(period.start)) / period.duration))
                    }
                }.clipShape(Capsule()).clipped()
            }.frame(height: 4).accessibilityHidden(true)
            let allDay = CalendarLayout.events(todos.blocks, on: store.day, calendar: calendar.calendar).filter(\.isAllDay)
            if !allDay.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        Text("ALL DAY").font(.system(size: 9, design: .serif)).foregroundStyle(Palette.muted)
                        ForEach(allDay) { block in
                            Button(block.title) { calendar.saveExisting(in: todos); calendar.inspect(block) }
                                .font(.system(size: 12, design: .serif)).buttonStyle(.borderless)
                                .padding(5).background(block.category.wash, in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }.frame(height: 27)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    GeometryReader { geometry in
                        ZStack(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(0..<hours, id: \.self) { hour in
                                    HStack(alignment: .top, spacing: 12) {
                                        Text(TimeText.time(period.start.addingTimeInterval(Double(hour) * 3600)).replacingOccurrences(of: ":00", with: ""))
                                            .font(.system(size: 12, weight: .medium, design: .serif)).foregroundStyle(Palette.muted)
                                            .frame(width: 46, alignment: .trailing)
                                        Rectangle().fill(Palette.line.opacity(0.65)).frame(height: 1)
                                    }.frame(height: min(hourHeight, max(0, canvasHeight - CGFloat(hour) * hourHeight)), alignment: .top).id(hour)
                                }
                                Text("12 AM").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                                    .frame(width: 46, alignment: .trailing)
                            }.allowsHitTesting(false)
                            Color.white.opacity(0.001).frame(width: max(1, geometry.size.width - 58), height: canvasHeight)
                                .contentShape(Rectangle()).offset(x: 57)
                                .gesture(SpatialTapGesture(count: 2).onEnded { value in
                                    let start = TodayTimelineGeometry.start(at: value.location.y, day: store.day, hourHeight: hourHeight, calendar: calendar.calendar)
                                    calendar.saveExisting(in: todos)
                                    calendar.newBlock(start: start, end: start.addingTimeInterval(1800))
                                })
                                .accessibilityLabel("Today timeline. Double-click empty time to create a block.")
                            ForEach(CalendarLayout.segments(todos.blocks, on: store.day, calendar: calendar.calendar)) { segment in
                                let laneWidth = max(4, (geometry.size.width - 66) / CGFloat(segment.lanes))
                                TimelineEventBlock(block: segment.block, compact: compact)
                                    .frame(width: max(4, laneWidth - 3), height: max(20, segment.height(hourHeight: hourHeight) - 3))
                                    .offset(x: 57 + CGFloat(segment.lane) * laneWidth, y: y(segment.start))
                            }
                            if let preview = calendar.preview, !preview.isAllDay, preview.start < period.end, preview.end > period.start {
                                let start = max(preview.start, period.start), end = min(preview.end, period.end)
                                Text(preview.title.isEmpty ? "New block" : preview.title).font(.system(size: 12, weight: .medium, design: .serif))
                                    .frame(width: max(4, geometry.size.width - 66), height: max(20, y(end) - y(start)), alignment: .topLeading)
                                    .padding(.leading, 4).background(preview.category.wash.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Palette.accent, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                                    .offset(x: 57, y: y(start)).allowsHitTesting(false)
                            }
                            if store.now >= period.start && store.now < period.end {
                                HStack(spacing: 0) {
                                    Circle().fill(Palette.accent).frame(width: 5, height: 5)
                                    Rectangle().fill(Palette.accent.opacity(0.75)).frame(height: 1)
                                    Text("NOW").font(.system(size: 8, weight: .bold, design: .serif)).foregroundStyle(Palette.accent).padding(3).background(Palette.surface)
                                }.frame(width: max(1, geometry.size.width - 52)).offset(x: 52, y: y(store.now)).allowsHitTesting(false)
                            }
                        }
                    }.frame(height: canvasHeight + 18)
                }.frame(height: 12 * hourHeight + 8)
                    .onAppear {
                        guard !didPosition else { return }
                        didPosition = true
                        DispatchQueue.main.async { proxy.scrollTo(initialHour, anchor: .top) }
                    }
            }
            HStack(spacing: compact ? 9 : 14) {
                ForEach(Category.allCases, id: \.self) { category in
                    HStack(spacing: 5) { Circle().fill(category.tint.opacity(0.65)).frame(width: 5, height: 5); Text(category.rawValue).font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted) }
                }
            }
        }.padding(compact ? 19 : 23).foregroundStyle(Palette.ink)
            .modifier(TodaySurface())
            .popover(isPresented: Binding(get: { calendar.editor != nil }, set: { shown in
                if !shown { calendar.dismissInspector(in: todos) }
            })) {
                if let editing = calendar.editor {
                    VStack(spacing: 0) {
                        CalendarInspector(blockID: editing.id).id(editing.id).frame(width: 350, height: 560)
                        if !editing.isNew {
                            let block = editing.block
                            if store.session?.blockID == block.id {
                                Button("Return to active session") { calendar.saveExisting(in: todos); calendar.cancel() }
                                    .buttonStyle(QuietButton(serif: true)).padding(12)
                            } else if store.session == nil {
                                Button(block.start > store.now ? "Start Early" : "Start") {
                                    calendar.saveExisting(in: todos)
                                    if let saved = todos.block(block.id) { store.start(saved) }
                                    calendar.cancel()
                                }.buttonStyle(QuietButton(prominent: true, serif: true)).padding(12)
                                    .disabled(!block.trackActual || block.isAllDay || block.completed)
                                    .help(block.isAllDay ? "All-day events do not use a timer." : "Enable Track Actual Time to start this block.")
                            } else {
                                Text("Finish the active session before starting another.")
                                    .font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted).padding(12)
                            }
                        }
                    }.background(Palette.background)
                }
            }
            .onExitCommand { calendar.escape(in: todos) }
            .onDisappear { calendar.saveExisting(in: todos); calendar.cancel() }
    }
}

struct TimelineEventBlock: View {
    let block: TimeBlock
    var compact = false
    @EnvironmentObject var store: DashboardStore
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    @State private var hovered = false
    private var selected: Bool { calendar.editor?.id == block.id }
    var body: some View {
        Button { calendar.saveExisting(in: todos); calendar.inspect(block) } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(block.category.tint.opacity(0.7)).frame(width: 3).padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(block.title).font(.system(size: 12, weight: .medium, design: .serif)).lineLimit(1)
                    if block.duration >= 3600 && !compact { Text(TimeText.range(block)).font(.system(size: 12, design: .serif)).foregroundStyle(block.category.tint).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(block.category.wash, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Palette.accent : hovered ? Palette.muted : .clear, lineWidth: selected ? 2 : 1))
            .onHover { hovered = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityLabel("\(block.title), \(TimeText.range(block))")
    }
}

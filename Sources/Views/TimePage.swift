import SwiftUI

struct TimePage: View {
    @EnvironmentObject var time: TimeStore
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var anchors: [String: CGRect] = [:]
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 28) {
                                Color.clear.frame(height: 0).id(TimeScrollRequest.Destination.overview)
                                if time.scope == .today {
                                    if let origin = time.returnScope {
                                        Button { time.returnToCalendar() } label: { Label("Back to \(origin.rawValue)", systemImage: "arrow.left") }
                                            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Palette.accent)
                                    }
                                    coverage
                                }
                                TimeOverview(snapshot: time.overview, width: geometry.size.width - 60, showsRecentContext: time.scope == .today)
                                if time.scope == .today {
                                    ledger
                                } else if time.scope == .week {
                                    TimeWeekView()
                                } else if time.scope == .month {
                                    HStack {
                                        Eyebrow(text: "MONTH BY DAY")
                                        Spacer()
                                        Text("Scheduled → Actual · elapsed dates").font(.system(size: 11)).foregroundStyle(Palette.muted)
                                    }
                                    TimeCalendarGrid()
                                } else {
                                    VStack(alignment: .leading, spacing: 16) {
                                        Eyebrow(text: "RANGE BY DAY")
                                        TimeRangeCalendar().frame(height: max(440, geometry.size.height - 150))
                                    }.id(TimeScrollRequest.Destination.rangeCalendar)
                                }
                            }.padding(.bottom, 32)
                        }
                        .onChange(of: time.scrollRequest) { _, request in
                            // Immediate native repositioning also respects Reduce Motion.
                            var transaction = Transaction(); transaction.disablesAnimations = true
                            withTransaction(transaction) { proxy.scrollTo(request.destination, anchor: .top) }
                        }
                    }
                }.padding(.horizontal, 30).padding(.top, 17)
                if time.selectedID != nil || time.composing {
                    let anchor = anchors["time-" + (time.selectedID ?? "new")] ?? CGRect(x: geometry.size.width - 410, y: 80, width: 30, height: 25)
                    let rect = InspectorPlacement.frame(anchor: anchor, workspace: geometry.size, width: 374, height: min(time.composing ? 380 : 600, geometry.size.height - 24))
                    TimeEntryInspector().id(time.selectedID ?? "new")
                        .frame(width: rect.width, height: rect.height, alignment: .top)
                        .background(Color(hex: 0xFCFCF8), in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.ink.opacity(0.07), lineWidth: 0.5))
                        .shadow(color: Palette.ink.opacity(0.12), radius: 22, x: 0, y: 8)
                        .offset(x: rect.minX, y: rect.minY)
                }
            }.coordinateSpace(name: "todoWorkspace")
                .onPreferenceChange(TodoAnchorKey.self) { anchors = $0 }
                .onExitCommand { time.dismiss() }
                .onDisappear { time.returnScope = nil; time.dismiss() }
                // Refresh the existing clock-derived snapshot without moving either scroll view.
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in time.refreshClock() }
        }.foregroundStyle(Palette.ink)
    }
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Time").font(.system(size: 30, weight: .medium, design: .serif)).tracking(-0.8)
                Text(time.scope == .range ? time.rangeSelectionLabel : time.scope == .today ? time.selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day().year()) : "\(time.interval.start.formatted(.dateTime.month(.abbreviated).day().year())) – \(time.calendar.date(byAdding: .day, value: -1, to: time.interval.end)!.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Picker("Time scope", selection: Binding(get: { time.scope }, set: { time.switchScope($0) })) {
                ForEach(TimeScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(width: 255)
            if time.scope != .range {
                HStack(spacing: 12) {
                    Button { time.navigate(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous period")
                    Button("Today") { time.resetToToday() }.help("Return to the current date")
                    Button { time.navigate(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next period")
                }.buttonStyle(.plain).font(.system(size: 11))
            }
        }
    }
    private var coverage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: time.scope == .today ? "YOUR DAY" : "YOUR DAYS")
                Spacer()
                Text("00:00 → 24:00 · each mark is time recorded")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            if time.scope == .today, let day = time.days.first {
                DayCoverage(day: day)
                HStack(spacing: 24) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(TimeText.duration(day.covered)).font(.system(size: 18, weight: .medium, design: .rounded))
                        Text("Actual Time").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(TimeText.duration(day.untracked)).font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(Palette.muted)
                        Text("Untracked").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    }
                }
            }
            if time.actual > time.days.reduce(0, { $0 + $1.covered }) + 1 {
                Text("Some records overlap. Untracked uses the time covered by their combined intervals.").font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
        }
    }
    private var ledger: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Eyebrow(text: "ACTUAL TIME")
                Spacer()
                Button { time.selectedID = nil; time.composing = true } label: { Label("Log Time", systemImage: "plus") }
                    .buttonStyle(QuietButton()).todoAnchor("time-new")
            }
            if time.visible.isEmpty { Text("No records yet. Log time to begin.").foregroundStyle(Palette.muted).padding(.vertical, 20) }
            ForEach(time.visible) { entry in
                Button { time.composing = false; time.selectedID = entry.id } label: {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(TimeText.time(entry.start))
                            Text(TimeText.time(entry.end)).foregroundStyle(Palette.muted)
                            if time.scope != .today || !Calendar.current.isDate(entry.start, inSameDayAs: entry.end) {
                                Text(entry.start.formatted(.dateTime.month(.abbreviated).day())).foregroundStyle(Palette.muted)
                            }
                        }.font(.system(size: 10)).monospacedDigit().frame(width: 78, alignment: .trailing)
                        RoundedRectangle(cornerRadius: 3).fill(entry.category.tint)
                            .frame(width: 4, height: min(100, max(34, 25 + entry.duration(in: time.interval) / 60 * 0.6)))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.title).font(.system(size: 15, weight: .medium))
                            Text("\(entry.category.rawValue) · \(TimeText.duration(entry.duration(in: time.interval)))\(entry.duration(in: time.interval) < entry.duration ? " in this period" : "")").font(.system(size: 11)).foregroundStyle(Palette.muted)
                            Capsule().fill(entry.category.tint.opacity(0.58))
                                .frame(width: TimeLedgerScale.width(entry.duration(in: time.interval)), height: 4)
                                .accessibilityHidden(true)
                        }
                        Spacer()
                        Text(entry.timeBlockID == nil ? "Unlinked" : "Linked").font(.system(size: 10)).foregroundStyle(Palette.muted)
                    }.padding(.vertical, 10).padding(.horizontal, 12).contentShape(Rectangle())
                        .background(time.selectedID == entry.id ? Palette.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).todoAnchor("time-" + entry.id)
                    .onHover { time.hoveredGroup = $0 ? time.group(entry) : nil }
                    .opacity(time.hoveredGroup == nil || time.hoveredGroup == time.group(entry) ? 1 : 0.65)
            }
        }.padding(.top, 8)
    }
}


/// One analytical composition for every scale; authoritative data stays in TimeStore.
struct TimeOverview: View {
    @EnvironmentObject var time: TimeStore
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let snapshot: TimeOverviewSnapshot
    let width: CGFloat
    var showsRecentContext = false
    var body: some View {
        let groups = snapshot.groups(for: time.lens)
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Eyebrow(text: "THE SHAPE OF YOUR TIME")
                Spacer()
                Picker("Distribution lens", selection: $time.lens) {
                    ForEach(TimeLens.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
            }
            VStack(alignment: .leading, spacing: 4) {
                if time.scope == .range {
                    Text("\(time.rangeSelection == .complete ? "Reviewing" : "Confirmed review") · \(snapshot.periodLabel)")
                }
                Text(snapshot.basis)
                if snapshot.period.status == .inProgress && snapshot.fullScheduled > snapshot.scheduled {
                    Text("\(TimeText.duration(snapshot.fullScheduled)) scheduled across the full period · upcoming time excluded from comparison")
                }
            }.font(.system(size: 10)).foregroundStyle(Palette.muted)
            if !showsRecentContext || width >= 920 {
                HStack(alignment: .top, spacing: 36) {
                    donutComparison
                    breakdown(groups)
                    if showsRecentContext { RecentTimeContext().frame(maxWidth: 300, alignment: .leading) }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 36) {
                        donutComparison
                        breakdown(groups)
                        Spacer(minLength: 0)
                    }
                    RecentTimeContext(horizontal: true)
                }
            }
        }.animation(reducedMotion ? nil : .easeInOut(duration: 0.28), value: time.lens)
            .onChange(of: time.lens) { _, _ in time.hoveredGroup = nil }
    }
    private var donutComparison: some View {
        VStack(spacing: 12) {
            TimeDonut(snapshot: snapshot, groups: snapshot.groups(for: time.lens)).frame(width: 230, height: 230)
            Text(snapshot.comparisonDescription)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.frame(width: 230)
    }
    private func breakdown(_ groups: [(name: String, seconds: TimeInterval)]) -> some View {
                VStack(alignment: .leading, spacing: 17) {
                    Text(time.lens == .category ? "Where your time went" : "How that time was placed")
                        .font(.system(size: 19, weight: .medium, design: .serif))
                    ForEach(groups, id: \.name) { group in
                        HStack(spacing: 11) {
                            Circle().fill(time.color(for: group.name)).frame(width: 8, height: 8)
                            Text(group.name).font(.system(size: 13))
                            Spacer()
                            Text(TimeText.duration(group.seconds)).font(.system(size: 14, weight: .medium)).monospacedDigit()
                        }.padding(.vertical, 3).contentShape(Rectangle())
                            .onHover { time.hoveredGroup = $0 ? group.name : nil }
                            .opacity(time.hoveredGroup == nil || time.hoveredGroup == group.name ? 1 : 0.65)
                    }
                    if snapshot.actual == 0 { Text("No Actual Time recorded in this period.").font(.system(size: 13)).foregroundStyle(Palette.muted) }
                    if time.lens == .planning { Text("Actual Time with or without a linked TimeBlock.").font(.system(size: 11)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
                }.frame(width: 250, alignment: .leading)
    }
}

extension TimeStore {
    func color(for name: String) -> Color {
        lens == .category ? (Category(rawValue: name)?.tint ?? Palette.accent) : (name == "Linked" ? Palette.accent : Color(hex: 0xA4ABA0))
    }
}

struct DayCoverage: View {
    let day: TimeDay
    var labels = true
    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line.opacity(0.72))
                    ForEach(day.entries.filter { $0.duration(in: day.interval) > 0 }) { entry in
                        RoundedRectangle(cornerRadius: 3).fill(entry.category.tint)
                            .frame(width: geo.size.width * entry.duration(in: day.interval) / day.interval.duration)
                            .offset(x: geo.size.width * max(0, entry.start.timeIntervalSince(day.interval.start)) / day.interval.duration)
                    }
                }.clipShape(Capsule())
            }.frame(height: labels ? 24 : 8)
            if labels { HStack { Text("00"); Spacer(); Text("06"); Spacer(); Text("12"); Spacer(); Text("18"); Spacer(); Text("24") }.font(.system(size: 9)).foregroundStyle(Palette.muted) }
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(day.interval.start.formatted(.dateTime.month().day())): \(TimeText.duration(day.covered)) covered, \(TimeText.duration(day.untracked)) untracked")
    }
}

struct TimeDonut: View {
    @EnvironmentObject var time: TimeStore
    let snapshot: TimeOverviewSnapshot
    let groups: [(name: String, seconds: TimeInterval)]
    var body: some View {
        ZStack {
            Circle().stroke(Palette.line, lineWidth: 26)
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                let start = groups.prefix(index).reduce(0) { $0 + $1.seconds } / max(1, snapshot.actual)
                let end = start + group.seconds / max(1, snapshot.actual)
                Circle().trim(from: start, to: end).stroke(time.color(for: group.name), style: StrokeStyle(lineWidth: time.hoveredGroup == group.name ? 31 : 26, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                    .opacity(time.hoveredGroup == nil || time.hoveredGroup == group.name ? 1 : 0.65)
                    .onHover { time.hoveredGroup = $0 ? group.name : nil }
                    .accessibilityLabel("\(group.name), \(TimeText.duration(group.seconds))")
            }
            VStack(spacing: 7) {
                Text(TimeText.duration(snapshot.actual)).font(.system(size: 27, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text("Actual Time").font(.system(size: 10)).foregroundStyle(Palette.muted)
                Rectangle().fill(Palette.line).frame(width: 90, height: 1).padding(.vertical, 3)
                Text(TimeText.duration(snapshot.scheduled)).font(.system(size: 17, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text("Scheduled Time").font(.system(size: 9)).foregroundStyle(Palette.muted)
            }.allowsHitTesting(false)
        }.padding(18)
    }
}

struct RecentTimeContext: View {
    @EnvironmentObject var time: TimeStore
    var horizontal = false
    var body: some View {
        let recent = time.recent
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Eyebrow(text: "RECENT CONTEXT")
                Text("Last 7 days · \(recent.interval.start.formatted(.dateTime.month(.abbreviated).day())) – \(time.selectedDay.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
            if time.lens == .category && recent.actual == 0 {
                Text("No Actual Time recorded in these seven days.").font(.system(size: 12)).foregroundStyle(Palette.muted)
            } else {
                let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: 35)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
                layout {
                    if time.lens == .category {
                        fact(recent.topCategory?.name ?? "—", "\(TimeText.duration(recent.topCategory?.seconds ?? 0)) · \(Int(((recent.topShare ?? 0) * 100).rounded()))% of recorded time")
                        fact(TimeText.duration(recent.dailyAverage), "Average recorded per day")
                    } else {
                        fact("\(TimeText.duration(recent.actual)) Actual", "\(TimeText.duration(recent.scheduled)) Scheduled")
                        fact("\(recent.daysAboveSchedule) of 7 days", "Actual exceeded schedule")
                        if let share = recent.linkedShare {
                            fact("\(Int((share * 100).rounded()))% of Actual", "Linked to a TimeBlock")
                        } else {
                            fact("No Actual records", "Link share unavailable")
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func fact(_ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 16, weight: .medium, design: .rounded)).monospacedDigit()
            Text(detail).font(.system(size: 10)).foregroundStyle(Palette.muted)
        }.fixedSize(horizontal: false, vertical: true)
    }
}

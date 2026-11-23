import SwiftUI

struct TimeFlow: View {
    @EnvironmentObject var store: DashboardStore
    @Namespace private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motion: Animation { TempoMotion.flow(reduced: reduceMotion) }
    private var primaryID: String? { store.scheduledLive.first?.id ?? store.scheduledFuture.first?.id }
    private var visibleBlocks: [TimeBlock] {
        let past = Array(store.scheduledPast.suffix(2))
        return past + store.scheduledLive + (store.focused ? [] : store.scheduledFuture)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Time Flow").font(TodayDesign.heading).foregroundStyle(Palette.ink)
                .padding(.bottom, visibleBlocks.isEmpty ? 10 : 16)
            if !store.scheduledPast.isEmpty {
                Label("Past", systemImage: "arrow.up").font(TodayDesign.supporting)
                    .foregroundStyle(Palette.muted).padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 0) {
                // Stable IDs keep each time block in one continuous stream as its role changes.
                ForEach(visibleBlocks) { block in
                    flowEntry(block)
                }
            }.background(alignment: .leading) {
                Rectangle().fill(LinearGradient(colors: [Palette.line.opacity(0.2), Palette.accent.opacity(0.3), Palette.line], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1).padding(.leading, 8).padding(.vertical, 14)
            }
            if primaryID == nil {
                VStack(alignment: .leading, spacing: 9) {
                    Text(store.blocks.isEmpty ? "An open day" : "No more scheduled blocks")
                        .font(TodayDesign.heading)
                    Text(store.blocks.isEmpty ? "Double-click the timeline to make room for something, or start a focus session." : "Your focus timer is available whenever you need it.").font(.system(size: 13, design: .serif)).foregroundStyle(Palette.muted)
                }.padding(.top, visibleBlocks.isEmpty ? 4 : 12).padding(.bottom, 5)
            }
            Image(systemName: "arrow.down").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted.opacity(0.45))
                .padding(.leading, 4).padding(.top, 10)
            Spacer(minLength: 0)
        }.animation(motion, value: store.session?.blockID)
            .animation(motion, value: store.completed.count)
            .animation(motion, value: store.focused)
    }

    private func flowEntry(_ block: TimeBlock) -> some View {
        let isPrimary = block.id == primaryID
        let isNext = block.id == store.scheduledFuture.first?.id
        let isPast = block.end <= store.now
        let isScheduledLive = block.start <= store.now && store.now < block.end
        return HStack(alignment: .top, spacing: 13) {
            ZStack {
                Circle().fill(Palette.background).frame(width: 17, height: 17)
                if block.completed {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.accent.opacity(0.4))
                } else {
                    Circle().fill(isPrimary ? Palette.accent : Palette.background)
                        .frame(width: isPrimary ? 7 : 6, height: isPrimary ? 7 : 6)
                    Circle().stroke(Palette.accent.opacity(isPrimary ? 0.45 : 0.25), lineWidth: 1)
                        .frame(width: isPrimary ? 15 : 10, height: isPrimary ? 15 : 10)
                }
            }.frame(width: 17).padding(.top, isPrimary ? 31 : 15)
            Group {
                if isPrimary {
                    primary(block, live: store.live?.id == block.id)
                } else {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !isPast {
                                Eyebrow(text: isScheduledLive ? "LIVE NOW" : isNext ? "UP NEXT" : "LATER", serif: true)
                            }
                            Text(block.title)
                                .font(.system(size: block.completed ? 13 : isNext ? 22 : 17, weight: .medium, design: .serif))
                                .matchedGeometryEffect(id: "title-" + block.id, in: flow)
                            Text(isPast ? "\(TimeText.range(block)) · ended" : "\(TimeText.time(block.start)) · \(isScheduledLive ? "Happening now" : "in " + TimeText.duration(block.start.timeIntervalSince(store.now)))")
                                .font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 0)
                        if !block.completed { Image(systemName: block.category.symbol).foregroundStyle(block.category.tint.opacity(0.6)) }
                    }.padding(.horizontal, 12).padding(.vertical, block.completed ? 9 : 17)
                        .opacity(block.completed ? (store.focused ? 0.38 : 0.6) : isNext ? 1 : 0.65)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                // Keep the surface outside the changing content: it physically contracts into history.
                .background {
                    RoundedRectangle(cornerRadius: TodayDesign.radius)
                        .fill(Palette.sidebar.opacity(0.5))
                        .opacity(isPrimary ? 1 : 0)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: TodayDesign.radius)
                        .stroke(store.isFinishing || store.hoveredID == block.id || store.selectedID == block.id ? Palette.accent.opacity(0.5) : Palette.line, lineWidth: 1)
                        .opacity(isPrimary ? 1 : 0)
                }

                .scaleEffect(block.completed ? 0.985 : 1, anchor: .topLeading)
                .onHover { store.hoveredID = $0 ? block.id : nil }
        }.padding(.vertical, isPrimary ? 12 : 0)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity, removal: .move(edge: .top).combined(with: .opacity)))
    }

    @ViewBuilder
    private func primary(_ block: TimeBlock, live: Bool) -> some View {
        if store.focused && live { focusedPrimary(block) }
        else { normalPrimary(block, live: live) }
    }

    private func normalPrimary(_ block: TimeBlock, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    Group {
                        if store.isFinishing { Image(systemName: "checkmark.circle.fill").frame(width: 16, height: 16) }
                        else { LiveIndicator(active: live && !store.paused) }
                    }
                    Text(live ? (store.isFinishing ? "COMPLETE" : store.paused ? "PAUSED" : "TRACKING") : (block.start <= store.now && store.now < block.end ? "LIVE NOW" : "UP NEXT")).font(.system(size: 10, weight: .bold, design: .serif)).tracking(1.6)
                }.foregroundStyle(Palette.accent)
                Spacer()
                if live {
                    Button {
                        withAnimation(motion) { store.setFocus(!store.focused) }
                    } label: {
                        Label(store.focused ? "Exit Focus" : "Focus", systemImage: store.focused ? "arrow.down.right.and.arrow.up.left" : "viewfinder")
                            .font(.system(size: 11, weight: .medium, design: .serif))
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(Palette.surface.opacity(0.55), in: Capsule())
                    }.buttonStyle(.plain).disabled(store.isFinishing)
                        .keyboardShortcut(store.focused ? .cancelAction : nil)
                        .help(store.focused ? "Return to the full day" : "Focus on this time block")
                } else {
                    Text(block.start <= store.now && store.now < block.end ? "Scheduled now" : "No live event").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                }
            }.padding(.bottom, 18)
            Text(block.title).font(.system(size: store.focused ? 38 : 24, weight: .medium, design: .serif)).tracking(-1)
                .matchedGeometryEffect(id: "title-" + block.id, in: flow).padding(.bottom, 8)
            Text("\(block.category.rawValue) · \(TimeText.range(block))").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
            if live || block.start > store.now {
            Text(live ? "TIME IN FOCUS" : (block.start > store.now ? "STARTS IN" : "SCHEDULED NOW"))
                .font(.system(size: 12, weight: .medium, design: .serif)).tracking(1.6).foregroundStyle(Palette.muted).padding(.top, store.focused ? 34 : 24).padding(.bottom, 8)
            Text(TimeText.clock(live ? store.elapsed : block.start.timeIntervalSince(store.now)))
                .font(.system(size: store.focused ? 60 : 28, weight: .light, design: .serif)).monospacedDigit().tracking(-1.7)
                .matchedGeometryEffect(id: "timer-" + block.id, in: flow)
                .contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1)
                .accessibilityLabel(live ? "Elapsed time" : "Starts in")
                .accessibilityValue(TimeText.clock(live ? store.elapsed : block.start.timeIntervalSince(store.now)))
            }
            if live {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.accent.opacity(0.12))
                        Capsule().fill(Palette.accent).frame(width: geo.size.width * store.plannedProgress)
                    }
                }.matchedGeometryEffect(id: "progress-" + block.id, in: flow).frame(height: 4).padding(.top, 21)
                    .animation(.linear(duration: reduceMotion || store.paused ? 0 : 0.25), value: store.elapsed)
                HStack {
                    Text("\(TimeText.duration(store.elapsed)) of \(TimeText.duration(block.duration)) scheduled")
                    Spacer()
                    Text(store.elapsed > block.duration ? store.plannedTimeStatus : "\(Int(store.elapsed / block.duration * 100))%")
                }.font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted).padding(.top, 9)
                if store.focused {
                    Text(store.elapsed <= block.duration ? "\(TimeText.duration(block.duration - store.elapsed)) remaining" : "\(TimeText.duration(store.elapsed - block.duration)) beyond planned time")
                        .font(.system(size: 14, weight: .medium, design: .serif)).foregroundStyle(Palette.accent).padding(.top, 17)
                }
            } else {
                Text("\(TimeText.duration(block.duration)) of intentional time").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted).padding(.top, 15)
            }
            HStack(spacing: 10) {
                if live {
                    Button { store.togglePause() } label: {
                        Label(store.paused ? "Resume" : "Pause", systemImage: store.paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(QuietButton(serif: true))
                    Button { Task { await store.finishAnimated(reduceMotion: reduceMotion) } } label: {
                        Label(store.isFinishing ? "Complete" : "Finish", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }.buttonStyle(QuietButton(prominent: true, serif: true)).disabled(store.elapsed <= 0)
                        .help(store.elapsed <= 0 ? "Track a moment before finishing." : "Finish and save actual time.")
                } else {
                    Button { withAnimation(motion) { store.start(block) } } label: {
                        Label(block.start > store.now ? "Start Early" : "Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(QuietButton(prominent: true, serif: true))
                        .disabled((!store.isDemo && (!block.trackActual || block.isAllDay)) || (store.session != nil && !live))
                        .help(block.isAllDay ? "All-day events do not use a timer." : "Enable Track Actual Time in Calendar to use this timer.")
                }
            }.matchedGeometryEffect(id: "controls-" + block.id, in: flow).padding(.top, 23).disabled(store.isFinishing)
        }.padding(store.focused ? 28 : 22).foregroundStyle(Palette.ink)
            .animation(.easeInOut(duration: reduceMotion ? 0 : 0.2), value: store.isFinishing)
    }

    private func focusedPrimary(_ block: TimeBlock) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                if store.isFinishing {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent).frame(width: 16, height: 16)
                } else { LiveIndicator(active: !store.paused) }
                Text(store.isFinishing ? "COMPLETE" : store.paused ? "PAUSED" : "LIVE NOW")
                    .font(.system(size: 10, weight: .bold, design: .serif)).tracking(1.6).foregroundStyle(Palette.accent)
                Spacer(minLength: 8)
                Text(TimeText.range(block)).font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
            }
            Text(block.title).font(.system(size: 32, weight: .medium, design: .serif)).tracking(-0.7)
                .matchedGeometryEffect(id: "title-" + block.id, in: flow)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 25)
            Text(TimeText.clock(store.elapsed))
                .font(.system(size: 68, weight: .light, design: .serif)).monospacedDigit().tracking(-1.5)
                .matchedGeometryEffect(id: "timer-" + block.id, in: flow)
                .lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityLabel("Elapsed actual time").accessibilityValue(TimeText.clock(store.elapsed))
                .frame(maxWidth: .infinity).padding(.top, 35).padding(.bottom, 24)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.accent.opacity(0.12))
                    Capsule().fill(Palette.accent).frame(width: geo.size.width * store.plannedProgress)
                }
            }.matchedGeometryEffect(id: "progress-" + block.id, in: flow)
                .frame(height: 4).frame(maxWidth: 330).frame(maxWidth: .infinity)
                .animation(.linear(duration: reduceMotion || store.paused ? 0 : 0.25), value: store.elapsed)
            Text(store.plannedTimeStatus).font(.system(size: 14, weight: .medium, design: .serif)).foregroundStyle(Palette.accent)
                .padding(.top, 13)
            Text("of \(TimeText.duration(block.duration)) intentionally scheduled")
                .font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted).padding(.top, 5)
            HStack(spacing: 12) {
                Button { store.togglePause() } label: {
                    Label(store.paused ? "Resume" : "Pause", systemImage: store.paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                }.buttonStyle(QuietButton(serif: true))
                Button { Task { await store.finishAnimated(reduceMotion: reduceMotion) } } label: {
                    Label(store.isFinishing ? "Complete" : "Finish", systemImage: "checkmark").frame(maxWidth: .infinity)
                }.buttonStyle(QuietButton(prominent: true, serif: true)).disabled(store.elapsed <= 0)
                    .help(store.elapsed <= 0 ? "Track a moment before finishing." : "Finish and save actual time.")
            }.matchedGeometryEffect(id: "controls-" + block.id, in: flow)
                .frame(maxWidth: 300).frame(maxWidth: .infinity).padding(.top, 25).disabled(store.isFinishing)
            Rectangle().fill(Palette.accent.opacity(0.1)).frame(height: 1).padding(.top, 29).padding(.bottom, 19)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "NEXT", serif: true)
                    if let next = store.upcoming.first {
                        Text(next.title).font(.system(size: 15, weight: .medium, design: .serif))
                            .matchedGeometryEffect(id: "title-" + next.id, in: flow)
                        Text("\(TimeText.time(next.start)) · \(next.start > store.now ? "in " + TimeText.duration(next.start.timeIntervalSince(store.now)) : "Ready to start")")
                            .font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                    } else {
                        Text("No more scheduled blocks").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                    }
                }
                Spacer(minLength: 0)
                Button { withAnimation(motion) { store.setFocus(false) } } label: {
                    Label("Exit Focus", systemImage: "arrow.down.right.and.arrow.up.left").font(.system(size: 12, design: .serif))
                }.buttonStyle(.plain).foregroundStyle(Palette.muted).keyboardShortcut(.cancelAction)
                    .disabled(store.isFinishing)
            }
        }.padding(26).foregroundStyle(Palette.ink)
            .animation(.easeInOut(duration: reduceMotion ? 0 : 0.2), value: store.isFinishing)
    }

}

import SwiftUI

struct TodayDashboard: View {
    @EnvironmentObject var store: DashboardStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { window in
            let available = min(1280, window.size.width - 48)
            let timelineWidth = store.focused ? max(330, available * 0.38) : max(390, available * 0.55)
            let flowWidth = available - timelineWidth - 26
            let hourHeight = max(34, min(48, (window.size.height - 245) / 12))
            ScrollView {
                VStack(alignment: .leading, spacing: TodayDesign.gap) {
                    header
                    if store.recovered && store.session != nil {
                        Text("Session recovered and paused. Uncertain time wasn’t counted. Resume or finish when ready.")
                            .font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                    }
                    HStack(alignment: .top, spacing: TodayDesign.gap) {
                        VStack(alignment: .leading, spacing: 20) {
                            FocusTimerEntry()
                            TimeFlow()
                        }.frame(width: flowWidth)
                        DayTimeline(hourHeight: hourHeight, compact: store.focused)
                            .frame(width: timelineWidth)
                            .opacity(store.focused ? 0.76 : 1)
                            .scaleEffect(store.focused ? 0.975 : 1, anchor: .topTrailing)
                    }
                }.frame(width: available).frame(maxWidth: .infinity)
                    .padding(.top, 20).padding(.bottom, 30)
            }.animation(TempoMotion.flow(reduced: reduceMotion), value: store.focused)
        }.background(Palette.background)
    }
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                Text(store.day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(TodayDesign.supporting).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline, spacing: 15) {
                    Text("Today").font(TodayDesign.title).tracking(-0.8).foregroundStyle(Palette.ink)
                    Text("\(TimeText.duration(store.planned)) scheduled · \(TimeText.duration(store.remainingFree)) open · \(store.blocks.count) events")
                        .font(.system(size: 11, design: .serif)).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 15)
            VStack(alignment: .trailing, spacing: 7) {
                HStack(spacing: 7) {
                    Circle().fill(Palette.accent).frame(width: 5, height: 5)
                    Text(store.insightTitle).font(.system(size: 11, weight: .medium, design: .serif))
                }.foregroundStyle(Palette.accent)
                Text(store.insightDetail).font(.system(size: 11, design: .serif)).foregroundStyle(Palette.muted)
            }.opacity(store.focused ? 0.75 : 1)
        }
    }
}

struct ImmersiveFocus: View {
    @EnvironmentObject var store: DashboardStore
    @EnvironmentObject var todos: TodoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var title: String
    @Binding var category: Category
    @Binding var todoID: String
    @Binding var presented: Bool
    var body: some View {
        VStack(spacing: 24) {
            HStack { Spacer(); Button("Return to Today") { presented = false }.keyboardShortcut(.cancelAction) }
            Spacer()
            if store.session == nil {
                TextField("Focus Session", text: $title).font(.system(size: 28, weight: .medium, design: .serif)).multilineTextAlignment(.center).textFieldStyle(.plain)
                HStack {
                    Picker("Category", selection: $category) { ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Picker("Todo", selection: $todoID) {
                        Text("No linked Todo").tag("")
                        ForEach(todos.items) { Text($0.title).tag($0.id) }
                    }
                }.frame(maxWidth: 420)
            } else {
                Text(store.activePersistentSession?.standalone?.title ?? store.activePersistentSession?.block?.title ?? store.live?.title ?? "Focus Session").font(.system(size: 28, weight: .medium, design: .serif))
                Text(store.activePersistentSession?.standalone?.category.rawValue ?? store.activePersistentSession?.block?.category.rawValue ?? store.live?.category.rawValue ?? "Focus")
                    .font(.system(size: 13, design: .serif)).foregroundStyle(Palette.muted)
                Text(store.paused ? "PAUSED" : "TRACKING").font(.system(size: 11, weight: .semibold, design: .serif)).tracking(1.5).foregroundStyle(Palette.accent)
            }
            Text(TimeText.clock(store.elapsed)).font(.system(size: 88, weight: .light, design: .serif)).monospacedDigit()
                .accessibilityLabel("Elapsed focus time").accessibilityValue(TimeText.clock(store.elapsed))
            HStack(spacing: 12) {
                if store.session == nil {
                    Button("Start") { store.startStandalone(title: title, category: category, todoID: todoID.isEmpty ? nil : todoID) }
                        .buttonStyle(QuietButton(prominent: true, serif: true)).disabled(todos.loadFailed || store.isDemo)
                } else {
                    Button(store.paused ? "Resume" : "Pause") { store.togglePause() }.buttonStyle(QuietButton(serif: true))
                    Button("Finish") { Task { await store.finishAnimated(reduceMotion: reduceMotion) } }
                        .buttonStyle(QuietButton(prominent: true, serif: true)).disabled(store.elapsed <= 0)
                }
            }
            Spacer()
        }.padding(32).frame(minWidth: 800, minHeight: 600).foregroundStyle(Palette.ink).background(Palette.background)
            .onExitCommand { presented = false }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: DashboardStore
    @EnvironmentObject var calendar: CalendarStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(store.navigation).font(.system(size: 11, weight: .medium, design: store.navigation == "Today" ? .serif : .default)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text(store.isDemo ? "DEMO CLOCK" : "LOCAL TIME").font(.system(size: 8, weight: .semibold, design: store.navigation == "Today" ? .serif : .default)).tracking(1.2).foregroundStyle(Palette.muted)
                    Text(TimeText.time(store.navigation == "Calendar" ? calendar.now : store.now)).font(.system(size: 11, weight: .medium, design: store.navigation == "Today" ? .serif : .default)).monospacedDigit().foregroundStyle(Palette.ink)
                    Rectangle().fill(Palette.line).frame(width: 1, height: 13).padding(.horizontal, 7)
                    if store.isDemo {
                    Button { withAnimation(.easeInOut(duration: 0.3)) { store.reset() } } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 12, design: .serif)).foregroundStyle(Palette.muted)
                    }.buttonStyle(.plain).help("Reset demo").accessibilityLabel("Reset demo")
                    }
                }.padding(.horizontal, 24).frame(height: 35)
                if store.navigation == "Today" { TodayDashboard() }
                else if store.navigation == "Todo" { TodoPage() }
                else if store.navigation == "Time" { TimePage() }
                else if store.navigation == "Calendar" { CalendarPage() }
                else {
                    VStack(spacing: 18) {
                        Image(systemName: store.navigation == "Settings" ? "slider.horizontal.3" : "circle.dotted").font(.system(size: 35, weight: .ultraLight)).foregroundStyle(Palette.accent)
                        Text(store.navigation).font(.system(size: 30, weight: .medium, design: .rounded))
                        Text("A little more, in time.").font(.system(size: 16)).foregroundStyle(Palette.muted)
                        Text("This prototype explores the Today experience.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        Button("Back to Today") { store.navigation = "Today" }.buttonStyle(QuietButton(prominent: true)).padding(.top, 9)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.background(Palette.background)
        }.frame(minWidth: 1120, minHeight: 780).background(Palette.background)
            .preferredColorScheme(store.navigation == "Today" ? nil : .light)
            .onExitCommand { withAnimation(TempoMotion.flow(reduced: reduceMotion)) { store.setFocus(false) } }
    }
}

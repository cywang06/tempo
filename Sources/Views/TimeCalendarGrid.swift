import SwiftUI

/// Month and Range deliberately share the same cell and day calculations.
struct TimeCalendarGrid: View {
    @EnvironmentObject var time: TimeStore
    var monthDate: Date? = nil
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private var compact: Bool { time.scope != .week }
    private var days: [TimeDay] { monthDate.map(time.monthDays) ?? time.days }
    private var leading: Int {
        guard compact, let first = days.first else { return 0 }
        return (time.calendar.component(.weekday, from: first.id) - time.calendar.firstWeekday + 7) % 7
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(0..<7, id: \.self) { column in
                let weekday = (time.calendar.firstWeekday + column - 1) % 7
                Text(time.calendar.shortWeekdaySymbols[weekday].uppercased())
                    .font(.system(size: 9, weight: .medium)).tracking(1.1)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.bottom, 12)
            }
            ForEach(0..<leading, id: \.self) { _ in Color.clear.frame(height: compact ? 122 : 190) }
            ForEach(days) { day in
                let review = TimeWeekDay(full: day, now: time.now)
                Button {
                    if time.scope == .range { time.selectRangeDate(day.id) } else { time.inspect(day.id) }
                } label: { cell(day) }
                    .buttonStyle(.plain)
                    .accessibilityValue(rangeAccessibility(day.id))
                    .accessibilityLabel("\(day.id.formatted(.dateTime.month().day().year())), \(review.upcoming ? "Upcoming schedule" : review.difference.description), Scheduled \(TimeText.duration(review.scheduled)), Actual \(TimeText.duration(review.actual)). \(time.rangeSelection == .complete || time.scope != .range ? "Open day" : "Select range date")")
            }
        }
    }
    private func rangeAccessibility(_ date: Date) -> String {
        guard time.scope == .range else { return "" }
        if case .end(let start) = time.rangeSelection { return date == start ? "Pending start date" : "" }
        guard time.rangeSelection == .complete else { return "" }
        if date == time.rangeStart && date == time.rangeEnd { return "Range start and end" }
        if date == time.rangeStart { return "Range start" }
        if date == time.rangeEnd { return "Range end" }
        return date > time.rangeStart && date < time.rangeEnd ? "In selected range" : "Outside selected range"
    }
    private func cell(_ day: TimeDay) -> some View {
        let review = TimeWeekDay(full: day, now: time.now)
        let difference = review.difference
        let isRange = time.scope == .range
        let inside = time.rangeSelection == .complete && day.id >= min(time.rangeStart, time.rangeEnd) && day.id <= max(time.rangeStart, time.rangeEnd)
        let endpoint = time.rangeSelection == .complete && (day.id == time.rangeStart || day.id == time.rangeEnd)
        let pending: Bool = { if case .end(let date) = time.rangeSelection { return date == day.id }; return false }()
        return VStack(alignment: .leading, spacing: compact ? 7 : 13) {
            HStack {
                Text(day.id.formatted(compact ? .dateTime.day() : .dateTime.weekday(.abbreviated).day()))
                    .font(.system(size: compact ? 13 : 16, weight: .medium, design: .rounded))
                Spacer(minLength: 0)
                if isRange && (endpoint || pending) {
                    Circle().fill(Palette.accent).frame(width: 5, height: 5).accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(review.upcoming && review.scheduled > 0 ? "Upcoming" : difference.value)
                    .foregroundStyle(day.actual == 0 && day.scheduled == 0 ? Palette.muted : Palette.ink)
                    .font(.system(size: difference.detail.isEmpty ? 12 : (compact ? 18 : 23), weight: .medium, design: .rounded)).monospacedDigit()
                if review.upcoming && review.scheduled > 0 { Text("scheduled").font(.system(size: 10)).foregroundStyle(Palette.muted) }
                else if !difference.detail.isEmpty { Text(difference.detail).font(.system(size: 10)).foregroundStyle(Palette.muted) }
            }
            if review.actual > 0 || review.scheduled > 0 {
                Text(review.upcoming ? "\(TimeText.duration(review.scheduled)) scheduled" : "\(TimeText.duration(review.scheduled)) → \(TimeText.duration(review.actual))")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            if review.inProgress { Text("Through now").font(.system(size: 9)).foregroundStyle(Palette.muted) }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10).frame(height: compact ? 122 : 190)
            .background(isRange && (inside || pending) ? Palette.accent.opacity(endpoint || pending ? 0.085 : 0.025) : .clear)
            .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
            .opacity(isRange && !inside && !pending && time.rangeSelection == .complete ? 0.65 : 1)
            .contentShape(Rectangle())
    }
}

/// Native scrolling with lazy month bodies. Expand the sequence without limiting the range.
struct TimeRangeCalendar: View {
    @EnvironmentObject var time: TimeStore
    @State private var months: [Date] = []
    @State private var pendingScroll: Date?
    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text(instruction).font(.system(size: 12)).foregroundStyle(Palette.muted)
                    Spacer()
                    if time.rangeSelection == .complete {
                        Button("Change range") { time.beginRangeSelection() }.buttonStyle(QuietButton())
                    } else {
                        Button("Cancel") { time.cancelRangeSelection() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    }
                }
                HStack {
                    Button { move(-1, proxy) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
                    Button("Today") { time.resetToToday(); show(time.rangeMonth, proxy) }.font(.system(size: 12)).help("Browse the current month without changing the selected range")
                    Button { move(1, proxy) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month")
                    Spacer()
                    Text("Scheduled → Actual").font(.system(size: 10)).foregroundStyle(Palette.muted)
                }.buttonStyle(.plain)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28, pinnedViews: [.sectionHeaders]) {
                        Button("Load earlier months") { extend(-1) }.buttonStyle(.plain).foregroundStyle(Palette.muted)
                        ForEach(months, id: \.self) { month in
                            Section {
                                TimeCalendarGrid(monthDate: month)
                            } header: {
                                Text(month.formatted(.dateTime.month(.wide).year()))
                                    .font(.system(size: 20, weight: .medium, design: .serif))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 8).background(Palette.background)
                                    .id(month)
                                    .background(GeometryReader { geometry in
                                        Color.clear.preference(key: TimeMonthPositions.self, value: [month: geometry.frame(in: .named("rangeMonths")).minY])
                                    })
                            }
                        }
                        Button("Load later months") { extend(1) }.buttonStyle(.plain).foregroundStyle(Palette.muted)
                    }.padding(.bottom, 35)
                }
                .coordinateSpace(name: "rangeMonths")
                .onPreferenceChange(TimeMonthPositions.self) { positions in
                    guard pendingScroll == nil else { return }
                    if let visible = positions.filter({ $0.value <= 1 }).max(by: { $0.value < $1.value })?.key {
                        if time.rangeMonth != visible { time.rangeMonth = visible }
                    }
                }
                .onChange(of: months) { _, _ in
                    if let target = pendingScroll {
                        proxy.scrollTo(target, anchor: .top)
                        pendingScroll = nil
                    }
                }
                .onAppear {
                    guard months.isEmpty else { return }
                    pendingScroll = time.rangeMonth
                    months = (-1...2).map { time.calendar.date(byAdding: .month, value: $0, to: time.rangeMonth)! }
                }
            }.onExitCommand { time.cancelRangeSelection() }
        }
    }
    private var instruction: String {
        switch time.rangeSelection {
        case .complete: return "Click a date to open its Day review."
        case .start: return "Click a date to begin. Browse months to extend your range."
        case .end: return "Select an end date. Your previous range is kept until you finish."
        }
    }
    private func extend(_ direction: Int) {
        guard let edge = direction < 0 ? months.first : months.last else { return }
        let added = (1...6).map { time.calendar.date(byAdding: .month, value: direction * $0, to: edge)! }
        if direction < 0 { months.insert(contentsOf: added.reversed(), at: 0) } else { months.append(contentsOf: added) }
    }
    private func move(_ direction: Int, _ proxy: ScrollViewProxy) {
        time.navigate(direction)
        show(time.rangeMonth, proxy)
    }
    private func show(_ target: Date, _ proxy: ScrollViewProxy) {
        if months.contains(target) { proxy.scrollTo(target, anchor: .top) }
        else {
            pendingScroll = target
            if months.isEmpty { months = [target] }
            while !months.contains(target) { extend(target < months[0] ? -1 : 1) }
        }
    }
}

private struct TimeMonthPositions: PreferenceKey {
    static var defaultValue: [Date: CGFloat] = [:]
    static func reduce(value: inout [Date: CGFloat], nextValue: () -> [Date: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Week keeps its calendar columns, with one shared scale for all fourteen marks.
struct TimeWeekView: View {
    @EnvironmentObject var time: TimeStore
    private let sage = Color(hex: 0xA4ABA0)
    var body: some View {
        let week = time.week
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 18) {
                Eyebrow(text: "WEEK BY DAY")
                Spacer()
                legend("Scheduled", sage)
                legend("Actual", Palette.ink)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(week.days) { day in
                    Button { time.inspect(day.id) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 5) {
                                Text(day.id.formatted(.dateTime.weekday(.abbreviated)).uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.8)
                                Text(day.id.formatted(.dateTime.day())).font(.system(size: 15, weight: .medium, design: .rounded))
                                if day.inProgress { Circle().fill(Palette.accent).frame(width: 4, height: 4) }
                            }.foregroundStyle(Palette.muted).padding(.bottom, 22)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(day.upcoming && day.scheduled > 0 ? "Upcoming" : day.difference.value)
                                    .font(.system(size: day.difference.detail.isEmpty || day.upcoming ? 15 : 23, weight: .medium, design: .rounded))
                                    .foregroundStyle(day.actual == 0 && day.scheduled == 0 ? Palette.muted : Palette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(day.upcoming ? (day.scheduled > 0 ? "scheduled" : "") : day.difference.detail)
                                    .font(.system(size: 10)).foregroundStyle(Palette.muted)
                            }.frame(height: 64, alignment: .top)
                            Group {
                                if day.upcoming {
                                    Text(day.scheduled > 0 ? "\(TimeText.duration(day.scheduled)) scheduled" : "")
                                } else if day.scheduled > 0 || day.actual > 0 {
                                    Text("\(TimeText.duration(day.scheduled)) → \(TimeText.duration(day.actual))")
                                } else { Text(" ") }
                            }.font(.system(size: 11)).foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true).frame(height: 36, alignment: .top)
                            GeometryReader { geometry in
                                VStack(alignment: .leading, spacing: 8) {
                                    Rectangle().fill(sage).frame(width: geometry.size.width * week.fraction(day.scheduled), height: 3)
                                    Rectangle().fill(Palette.ink).frame(width: geometry.size.width * week.fraction(day.actual), height: 3)
                                }
                            }.frame(height: 14).accessibilityHidden(true)
                            Text(day.inProgress ? "So far today" : (day.upcoming ? "Ahead" : ""))
                                .font(.system(size: 9)).foregroundStyle(Palette.muted).padding(.top, 12)
                        }.padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 14)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel("\(day.id.formatted(.dateTime.weekday().month().day())), \(day.upcoming ? "Upcoming schedule" : day.difference.description), Scheduled \(TimeText.duration(day.scheduled)), Actual \(TimeText.duration(day.actual)). Open Day review")
                }
            }
        }
    }
    private func legend(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(color).frame(width: 15, height: 3)
            Text(label).font(.system(size: 10)).foregroundStyle(Palette.muted)
        }
    }
}

import SwiftUI

struct CalendarMonthView: View {
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    @State private var hoveredDate: Date?
    var body: some View {
        GeometryReader { geo in
            let dates = calendar.dates
            let rowCount = dates.count / 7
            let height = max(76, (geo.size.height - 26) / CGFloat(rowCount))
            let capacity = max(1, Int((height - 48) / 21))
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(dates.prefix(7)), id: \.self) { day in
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(CalendarDesign.compact.weight(.medium))
                            .foregroundStyle(Palette.muted).frame(maxWidth: .infinity).frame(height: 26)
                    }
                }
                ForEach(0..<rowCount, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(Array(dates[(row * 7)..<(row * 7 + 7)]), id: \.self) { day in
                            cell(day, capacity: capacity).frame(maxWidth: .infinity).frame(height: height, alignment: .topLeading)
                                .overlay(Rectangle().stroke(Palette.line, lineWidth: 0.5))
                        }
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: CalendarDesign.radius)).modifier(CalendarSurface())
        }
    }
    private func cell(_ day: Date, capacity: Int) -> some View {
        let events = CalendarLayout.events(todos.blocks, on: day, calendar: calendar.calendar)
        let selected = calendar.calendar.isDate(day, inSameDayAs: calendar.reference)
        let weekend = calendar.calendar.isDateInWeekend(day)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Button { calendar.selectDay(day, in: todos); calendar.scope = .day } label: {
                    Text("\(calendar.calendar.component(.day, from: day))").font(CalendarDesign.body.weight(.medium)).monospacedDigit()
                        .foregroundStyle(calendar.calendar.isDate(day, inSameDayAs: calendar.now) ? CalendarDesign.selectedText : Palette.ink)
                        .frame(width: 24, height: 24).background(calendar.calendar.isDate(day, inSameDayAs: calendar.now) ? Palette.accent : .clear, in: Circle())
                }.buttonStyle(.plain).help("Open Day").accessibilityLabel("Open \(day.formatted(date: .complete, time: .omitted))")
                Spacer()
                Button { calendar.newBlock(start: day, allDay: true) } label: { Image(systemName: "plus").font(.system(size: 9)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.muted).help("Add all-day event")
            }.padding(.bottom, 2)
            ForEach(Array(events.prefix(capacity))) { block in eventButton(block, day: day) }
            if events.count > capacity {
                Button("+\(events.count - capacity) more") { calendar.overflowDate = day }
                    .buttonStyle(.plain).font(CalendarDesign.compact.weight(.medium)).foregroundStyle(Palette.accent)
                    .calendarAnchor("overflow-" + day.description)
            }
            Spacer(minLength: 0)
        }.padding(6)
            .background(selected ? Palette.accent.opacity(0.07) : hoveredDate == day ? Palette.accent.opacity(0.035) : weekend ? Palette.sidebar.opacity(0.25) : Color.clear)
            .onHover { hoveredDate = $0 ? day : nil }
            .opacity(calendar.calendar.isDate(day, equalTo: calendar.reference, toGranularity: .month) ? 1 : 0.45)
    }
    private func eventButton(_ block: TimeBlock, day: Date) -> some View {
        Button { calendar.inspect(block, anchorID: block.id + day.description) } label: {
            HStack(spacing: 4) {
                Circle().fill(block.category.tint).frame(width: 4, height: 4)
                Text(block.title).lineLimit(1)
            }.font(CalendarDesign.compact.weight(block.isAllDay ? .medium : .regular))
                .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                .background(calendar.editor?.id == block.id ? block.category.wash : block.isAllDay ? block.category.wash.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(calendar.editor?.id == block.id ? Palette.accent : .clear, lineWidth: 1))
        }.buttonStyle(.plain).help(block.title).calendarAnchor(block.id + day.description).accessibilityLabel("\(block.title), \(block.category.rawValue)\(block.isAllDay ? ", all day" : "")")
    }
}

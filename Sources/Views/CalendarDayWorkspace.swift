import SwiftUI

struct CalendarDayWorkspace: View {
    @EnvironmentObject var calendar: CalendarStore
    var body: some View {
        GeometryReader { geo in
            let widths = CalendarDayLayout.widths(available: geo.size.width)
            HStack(alignment: .top, spacing: CalendarDayLayout.gap) {
                CalendarTimeGrid().frame(width: widths.canvas)
                VStack(spacing: 12) {
                    CalendarMiniMonth().padding(.horizontal, 14).padding(.top, 12)
                    if let editor = calendar.editor {
                        Rectangle().fill(Palette.line).frame(height: 0.5).padding(.horizontal, 14)
                        CalendarInspector(blockID: editor.id, embedded: true).id(editor.id)
                            .frame(maxWidth: 440, maxHeight: .infinity)
                    } else {
                        Spacer(minLength: 0)
                    }
                }.frame(width: widths.context, height: geo.size.height, alignment: .top)
                    .modifier(CalendarSurface())
            }
        }
    }
}

struct CalendarMiniMonth: View {
    @EnvironmentObject var calendar: CalendarStore
    @EnvironmentObject var todos: TodoStore
    @FocusState private var focusedDate: Date?
    private var dates: [Date] {
        let start = CalendarLayout.monthDates(calendar.miniMonth, calendar: calendar.calendar)[0]
        return (0..<42).map { calendar.calendar.date(byAdding: .day, value: $0, to: start)! }
    }
    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.calendar = calendar.calendar; formatter.timeZone = calendar.calendar.timeZone
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: calendar.miniMonth)
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(monthTitle).font(CalendarDesign.body.weight(.semibold))
                Spacer()
                Button { calendar.browseMonth(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous mini calendar month")
                Button { calendar.browseMonth(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next mini calendar month")
            }.buttonStyle(.borderless).font(.system(size: 11))
            HStack(spacing: 4) {
                ForEach(Array(dates.prefix(7)), id: \.self) { date in
                    Text(date.formatted(.dateTime.weekday(.narrow))).font(CalendarDesign.compact)
                        .foregroundStyle(Palette.muted).frame(maxWidth: .infinity).frame(height: 16).accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 3) {
                ForEach(dates, id: \.self) { date in dateButton(date) }
            }
        }.foregroundStyle(Palette.ink)
    }
    private func dateButton(_ date: Date) -> some View {
        let selected = calendar.calendar.isDate(date, inSameDayAs: calendar.reference)
        let today = calendar.calendar.isDate(date, inSameDayAs: calendar.now)
        let inMonth = calendar.calendar.isDate(date, equalTo: calendar.miniMonth, toGranularity: .month)
        return Button {
            calendar.selectDay(date, in: todos)
            focusedDate = date
        } label: {
            Text("\(calendar.calendar.component(.day, from: date))")
                .font(CalendarDesign.metadata.weight(selected || today ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(selected ? CalendarDesign.selectedText : inMonth ? Palette.ink : Palette.muted.opacity(0.65))
                .frame(maxWidth: .infinity).frame(height: 23)
                .background(selected ? Palette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottom) {
                    if today { Circle().fill(selected ? CalendarDesign.selectedText : Palette.accent).frame(width: 3, height: 3).offset(y: -1) }
                }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(focusedDate == date ? Palette.ink : .clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).focusable().focused($focusedDate, equals: date)
            .help(date.formatted(date: .complete, time: .omitted))
            .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted))\(today ? ", today" : "")")
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .onKeyPress(.leftArrow) { moveFocus(from: date, days: -1); return .handled }
            .onKeyPress(.rightArrow) { moveFocus(from: date, days: 1); return .handled }
            .onKeyPress(.upArrow) { moveFocus(from: date, days: -7); return .handled }
            .onKeyPress(.downArrow) { moveFocus(from: date, days: 7); return .handled }
    }
    private func moveFocus(from date: Date, days: Int) {
        let next = calendar.calendar.date(byAdding: .day, value: days, to: date)!
        calendar.selectDay(next, in: todos); focusedDate = next
    }
}

import SwiftUI

struct MiniScheduler: View {
    @EnvironmentObject var todos: TodoStore
    var close: () -> Void
    let id: String
    let initialMinutes: Double
    @State private var date = Date()
    @State private var startMinute = 14.0 * 60
    @State private var minutes = 60.0
    @State private var dragStart: Double?
    @State private var resizeStart: Double?
    private let scale = 0.42
    private var dayMinutes: Double { CalendarLayout.day(date, calendar: .current).duration / 60 }
    private var gridHeight: Double { dayMinutes * scale + 15 }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Set time aside").font(.system(size: 23, weight: .medium, design: .serif))
            Text(todos.item(id)?.title ?? "Todo").font(.system(size: 12)).foregroundStyle(Palette.muted)
            DatePicker("Day", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
            Text("Drag to move · Pull the lower edge to resize").font(.system(size: 10)).foregroundStyle(Palette.muted)
            ScrollView {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        ForEach(0...Int(dayMinutes / 60), id: \.self) { hour in
                            HStack(spacing: 10) {
                                Text(TimeText.time(Calendar.current.startOfDay(for: date).addingTimeInterval(Double(hour) * 3600))).font(.system(size: 9)).foregroundStyle(Palette.muted).frame(width: 45, alignment: .trailing)
                                Rectangle().fill(Palette.line).frame(height: 1)
                            }.offset(y: Double(hour) * 60 * scale)
                        }
                        ForEach(CalendarLayout.events(todos.blocks, on: date, calendar: .current).filter { !$0.isAllDay }) { block in
                            let span = CalendarLayout.day(date, calendar: .current)
                            let offset = max(block.start, span.start).timeIntervalSince(span.start) / 60
                            Text(block.title).font(.system(size: 9)).lineLimit(2).padding(5)
                                .frame(width: (geo.size.width - 65) * 0.43, height: max(18, block.scheduled(in: span) / 60 * scale), alignment: .topLeading)
                                .background(block.category.wash, in: RoundedRectangle(cornerRadius: 5)).offset(x: 57, y: offset * scale)
                        }
                        Text(minutes >= 45 ? "New · \(TimeText.duration(minutes * 60))" : "")
                            .font(.system(size: 10, weight: .medium)).lineLimit(1)
                            .frame(width: (geo.size.width - 65) * 0.55, height: minutes * scale, alignment: .center)
                            .background(Palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.accent.opacity(0.5)))
                            .overlay(alignment: .bottom) {
                                Capsule().fill(Palette.accent).frame(width: 28, height: 3).frame(maxWidth: .infinity).frame(height: 14).contentShape(Rectangle())
                                    .gesture(DragGesture().onChanged { value in
                                        if resizeStart == nil { resizeStart = minutes }
                                        minutes = min(dayMinutes - startMinute, min(480, max(15, ((resizeStart! + value.translation.height / scale) / 15).rounded() * 15)))
                                    }.onEnded { _ in resizeStart = nil })
                            }
                            .offset(x: 57 + (geo.size.width - 65) * 0.45, y: startMinute * scale)
                            .gesture(DragGesture().onChanged { value in
                                if dragStart == nil { dragStart = startMinute }
                                startMinute = min(dayMinutes - minutes, max(0, ((dragStart! + value.translation.height / scale) / 15).rounded() * 15))
                            }.onEnded { _ in dragStart = nil })
                    }.frame(width: geo.size.width, height: gridHeight, alignment: .topLeading)
                }.frame(height: gridHeight)
            }.frame(height: 210).defaultScrollAnchor(.center)
            HStack {
                let start = Calendar.current.startOfDay(for: date).addingTimeInterval(startMinute * 60)
                Text("\(TimeText.time(start)) – \(TimeText.time(start.addingTimeInterval(minutes * 60)))").font(.system(size: 12, weight: .medium))
                Spacer()
                Button("Add time") { todos.schedule(id, start: start, minutes: minutes); close() }.buttonStyle(QuietButton(prominent: true))
            }
            // Native keyboard alternatives preserve the spatial timeline as the primary control.
            HStack {
                Stepper("Start", value: $startMinute, in: 0...(dayMinutes - minutes), step: 15)
                Stepper("Duration", value: $minutes, in: 15...min(480, dayMinutes - startMinute), step: 15)
            }.font(.system(size: 10)).foregroundStyle(Palette.muted)
        }.padding(.horizontal, 22).padding(.bottom, 18).frame(maxWidth: .infinity)
            .onChange(of: date) { _, _ in startMinute = min(startMinute, dayMinutes - minutes) }
            .onAppear { minutes = min(480, max(15, initialMinutes)); startMinute = min(startMinute, dayMinutes - minutes) }
    }
}

import SwiftUI

struct TimeEntryInspector: View {
    @EnvironmentObject var time: TimeStore
    @EnvironmentObject var todos: TodoStore
    @State private var draft = TimeEntry(title: "", start: Date(), end: Date().addingTimeInterval(1800), category: .personal)
    @State private var logDay = Date()
    @State private var moreOptions = false
    @State private var ready = false
    @FocusState private var titleFocused: Bool
    private var valid: Bool { !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.end > draft.start }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Eyebrow(text: time.composing ? "LOG TIME" : "ACTUAL TIME")
                Spacer()
                Button { time.dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Close time inspector")
            }
            ScrollView {
                if time.composing { quickComposer } else { recordDetails }
            }
        }.padding(22)
            .onAppear {
                if let entry = time.entries.first(where: { $0.id == time.selectedID }) {
                    draft = entry
                } else {
                    let start = time.calendar.date(bySettingHour: 8, minute: 0, second: 0, of: time.interval.start)!
                    draft = TimeEntry(title: "", start: start, end: start.addingTimeInterval(1800), category: .personal)
                    logDay = time.calendar.startOfDay(for: start)
                    titleFocused = true
                }
                ready = true
            }
            .onChange(of: logDay) { _, day in
                guard ready, time.composing else { return }
                let old = time.calendar.startOfDay(for: draft.start)
                let shift = day.timeIntervalSince(old)
                draft.start = draft.start.addingTimeInterval(shift)
                draft.end = draft.end.addingTimeInterval(shift)
            }
            .onChange(of: draft) { _, value in
                guard ready, !time.composing, valid else { return }
                time.update(value.id) { $0 = value }
            }
    }
    private var quickComposer: some View {
        VStack(alignment: .leading, spacing: 17) {
            TextField("What happened?", text: $draft.title)
                .textFieldStyle(.plain).font(.system(size: 22, weight: .medium, design: .serif))
                .focused($titleFocused).accessibilityLabel("What happened")
            DatePicker("Date", selection: $logDay, displayedComponents: .date)
            HStack(spacing: 10) {
                DatePicker("Start", selection: $draft.start, displayedComponents: .hourAndMinute)
                DatePicker("End", selection: $draft.end, displayedComponents: .hourAndMinute)
            }
            Picker("Category", selection: $draft.category) {
                ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if draft.end <= draft.start { Text("End must follow start.").font(.system(size: 11)).foregroundStyle(Palette.muted) }
            DisclosureGroup("More Options", isExpanded: $moreOptions) {
                VStack(alignment: .leading, spacing: 12) {
                    todoPicker
                    DatePicker("End date", selection: $draft.end, displayedComponents: .date)
                }.padding(.top, 10)
            }.font(.system(size: 11)).foregroundStyle(Palette.muted)
            Button("Add Time") {
                guard valid else { return }
                draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                time.entries.append(draft)
                time.dismiss()
            }.buttonStyle(QuietButton(prominent: true)).disabled(!valid)
        }.font(.system(size: 12)).padding(.top, 8)
    }
    private var recordDetails: some View {
        VStack(alignment: .leading, spacing: 25) {
            VStack(alignment: .leading, spacing: 7) {
                TextField("What happened?", text: $draft.title, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 23, weight: .medium, design: .serif))
                    .focused($titleFocused).accessibilityLabel("Time entry title")
                Text(draft.category.rawValue).font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: "TIME")
                DatePicker("Start", selection: $draft.start, displayedComponents: [.date, .hourAndMinute])
                DatePicker("End", selection: $draft.end, displayedComponents: [.date, .hourAndMinute])
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(TimeText.duration(draft.duration)).font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit()
                    Text("Actual Time").font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
                if draft.end <= draft.start { Text("End must follow start. Choose the next date for a record crossing midnight.").font(.system(size: 11)).foregroundStyle(Palette.muted) }
            }
            VStack(alignment: .leading, spacing: 13) {
                Eyebrow(text: "CONTEXT")
                Picker("Category", selection: $draft.category) {
                    ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                HStack { Text("TimeBlock link"); Spacer(); Text(draft.timeBlockID == nil ? "Unlinked" : "Linked").foregroundStyle(Palette.muted) }
                HStack { Text("Recorded with"); Spacer(); Text(draft.source.rawValue).foregroundStyle(Palette.muted) }
            }
            VStack(alignment: .leading, spacing: 13) {
                Eyebrow(text: "RELATED")
                todoPicker
                if let block = time.blocks.first(where: { $0.id == draft.timeBlockID }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Time Block").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        Text("\(block.title) · \(TimeText.range(block))").font(.system(size: 12))
                    }
                }
            }
            Text(valid ? "Changes update your time immediately." : "Enter a title and valid interval to apply changes.")
                .font(.system(size: 10)).foregroundStyle(Palette.muted)
            Button("Delete Entry") { time.entries.removeAll { $0.id == draft.id }; time.dismiss() }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.muted)
        }.font(.system(size: 12)).padding(.top, 4).padding(.bottom, 10)
    }
    private var todoPicker: some View {
        Picker("Todo", selection: Binding(get: { draft.todoID ?? "" }, set: { draft.todoID = $0.isEmpty ? nil : $0 })) {
            Text("None").tag("")
            ForEach(todos.items) { Text($0.title).tag($0.id) }
        }
    }
}

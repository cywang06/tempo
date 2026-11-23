import SwiftUI

struct CalendarInspector: View {
    let blockID: String
    var embedded = false
    @EnvironmentObject var todos: TodoStore
    @EnvironmentObject var calendar: CalendarStore
    @FocusState private var field: Field?
    @FocusState private var panelFocused: Bool
    @State private var query = ""
    @State private var editingTitle = false
    @State private var editingLocation = false
    @State private var editingSchedule = false
    @State private var searchingTodos = false
    @State private var originalTitle = ""
    @State private var originalLocation = ""
    enum Field: Hashable { case title, location, notes }
    private var block: TimeBlock { calendar.editor?.block ?? TimeBlock(id: "dismissed", title: "", category: .personal, start: .distantPast, end: .distantPast) }
    private var isNew: Bool { calendar.editor?.isNew ?? true }
    private func binding<T>(_ key: WritableKeyPath<TimeBlock, T>, immediate: Bool = true) -> Binding<T> {
        Binding(get: { block[keyPath: key] }, set: { value in
            guard var editing = calendar.editor, editing.id == blockID else { return }
            editing.block[keyPath: key] = value; calendar.editor = editing
            if editing.isNew { calendar.preview = editing.block }
            if immediate { calendar.saveExisting(in: todos) }
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(text: isNew ? "SET TIME ASIDE" : "SCHEDULED TIME")
                Spacer()
                Button { calendar.dismissInspector(in: todos) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Close calendar inspector")
            }.padding(embedded ? 14 : 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    identityTitle
                    locationField
                    HStack {
                        Text("Category")
                        Spacer()
                        Menu {
                            Picker("Category", selection: Binding(get: { block.category }, set: { value in
                                calendar.lastCategory = value
                                binding(\.category).wrappedValue = value
                            })) {
                                ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }.pickerStyle(.inline)
                        } label: { Label(block.category.rawValue, systemImage: block.category.symbol) }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Category").accessibilityValue(block.category.rawValue)
                    }
                    Divider()
                    scheduleSection
                    Divider()
                    VStack(alignment: .leading, spacing: 9) {
                        Eyebrow(text: "LINKED TODO")
                        HStack {
                            Button { searchingTodos.toggle() } label: { Label("Find Todo", systemImage: "magnifyingglass") }
                                .buttonStyle(.borderless).accessibilityLabel("Search linked Todos")
                            Spacer()
                        }
                        if searchingTodos {
                            TextField("Find an existing Todo", text: $query).textFieldStyle(.roundedBorder).accessibilityLabel("Find an existing Todo")
                        }
                        Menu {
                            Picker("Todo", selection: Binding(get: { block.todoID ?? "" }, set: { value in
                                calendar.associate(value.isEmpty ? nil : value, in: todos); calendar.saveExisting(in: todos)
                            })) {
                                Text("None · independent block").tag("")
                                ForEach(todos.items.filter { query.isEmpty || $0.id == block.todoID || $0.title.localizedCaseInsensitiveContains(query) }) { todo in
                                    Text(todo.title).tag(todo.id)
                                }
                            }.pickerStyle(.inline)
                        } label: {
                            Label(block.todoID.flatMap { todos.item($0)?.title } ?? "None · independent block", systemImage: "link")
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.menuStyle(.borderlessButton).accessibilityLabel("Linked Todo")
                            .accessibilityValue(block.todoID.flatMap { todos.item($0)?.title } ?? "None")
                        if let id = block.todoID, let todo = todos.item(id) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(todo.title).font(CalendarDesign.metadata.weight(.medium))
                                Text("Planned: \(todo.plannedMinutes.map { TimeText.duration($0 * 60) } ?? "Not set")")
                                Text("Total Scheduled: \(TimeText.duration(todos.scheduled(id) * 60))")
                                Text("Remaining to Schedule: \(todos.remainingAllocation(id).map { TimeText.duration($0 * 60) } ?? "Not set")")
                            }.font(CalendarDesign.compact).foregroundStyle(Palette.muted)
                            if isNew { Text("Allocation updates when you create this block.").font(CalendarDesign.compact).foregroundStyle(Palette.muted) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Toggle("Track Actual Time", isOn: Binding(get: { block.trackActual }, set: { value in
                            calendar.editor?.block.trackActual = value; calendar.editor?.block.trackingExplicit = true
                            calendar.saveExisting(in: todos)
                        })).toggleStyle(.checkbox)
                        Text("Allow this block to be tracked with Today’s timer.")
                            .font(CalendarDesign.compact).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    detailsFields
                    if CalendarLayout.overlaps(block, blocks: todos.blocks) {
                        Label("Overlaps other scheduled time", systemImage: "square.on.square").font(CalendarDesign.compact).foregroundStyle(Palette.muted)
                    }
                    if !block.isValid(calendar: calendar.calendar) {
                        Text(block.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a title to continue." : "End must be after start. Changes have not been saved.")
                            .font(CalendarDesign.compact).foregroundStyle(TodayDesign.warning)
                    }
                }.padding(.horizontal, embedded ? 14 : 20).padding(.bottom, 20)
            }
            if let error = todos.storageError {
                HStack {
                    Text(error).font(CalendarDesign.compact).fixedSize(horizontal: false, vertical: true)
                    Button("Retry") { todos.retrySave() }.buttonStyle(.borderless)
                }.foregroundStyle(TodayDesign.warning).padding(12)
            }
            Divider()
            HStack {
                if isNew {
                    Button("Cancel") { calendar.cancel() }.buttonStyle(QuietButton(serif: true))
                    Spacer()
                    Button("Create") { _ = calendar.confirm(in: todos) }.buttonStyle(QuietButton(prominent: true, serif: true))
                        .disabled(!block.isValid(calendar: calendar.calendar)).keyboardShortcut(.return, modifiers: [.command])
                } else {
                    Button("Delete Block", role: .destructive) { todos.deleteBlock(block.id); calendar.cancel() }.buttonStyle(.borderless)
                    Spacer()
                    Text(todos.hasUnsavedChanges ? "Changes not saved" : "Changes save automatically").font(CalendarDesign.compact).foregroundStyle(todos.hasUnsavedChanges ? TodayDesign.warning : Palette.muted)
                }
            }.padding(embedded ? 12 : 18)
        }.font(CalendarDesign.body).foregroundStyle(Palette.ink)
            .focusable().focused($panelFocused)
            .defaultFocus($field, isNew ? .title : nil)
            .task { if isNew { editingTitle = true; originalTitle = block.title; field = .title } else { panelFocused = true } }
            .onChange(of: field) { old, _ in if old != nil, calendar.editor?.id == blockID { calendar.saveExisting(in: todos) } }
            .onExitCommand {
                if editingTitle {
                    binding(\.title, immediate: false).wrappedValue = originalTitle
                    editingTitle = false; field = nil
                } else if editingLocation {
                    binding(\.location, immediate: false).wrappedValue = originalLocation
                    editingLocation = false; field = nil
                } else {
                    let reverted = calendar.escape(in: todos)
                    field = nil
                    if reverted { panelFocused = true }
                }
            }
    }
    private var identityTitle: some View {
        Group {
            if editingTitle || isNew {
                TextField("Event title", text: binding(\.title, immediate: false), axis: .vertical)
                    .textFieldStyle(.plain).focused($field, equals: .title)
                    .onSubmit { calendar.saveExisting(in: todos); editingTitle = false; field = nil }
                    .accessibilityLabel("Block title")
            } else {
                Button {
                    originalTitle = block.title; editingTitle = true; field = .title
                } label: {
                    Text(block.title.isEmpty ? "Untitled event" : block.title)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Edit event title: " + block.title)
            }
        }.font(.system(size: embedded ? 22 : 25, weight: .medium, design: .serif))
    }
    private var locationField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "mappin.and.ellipse").foregroundStyle(Palette.muted)
            if editingLocation {
                TextField("Add location", text: binding(\.location, immediate: false))
                    .textFieldStyle(.plain).focused($field, equals: .location).accessibilityLabel("Location")
                    .onSubmit { calendar.saveExisting(in: todos); editingLocation = false; field = nil }
            } else {
                Button {
                    originalLocation = block.location; editingLocation = true; field = .location
                } label: {
                    Text(block.location.isEmpty ? "Add location" : block.location)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Edit location: " + block.location)
            }
        }.font(CalendarDesign.metadata).foregroundStyle(Palette.muted)
    }
    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Schedule", systemImage: "calendar").font(CalendarDesign.metadata.weight(.medium))
                Spacer()
                Button(editingSchedule ? "Done" : "Edit") { editingSchedule.toggle() }
                    .buttonStyle(.borderless).accessibilityLabel("Edit schedule dates and times")
            }
            if editingSchedule { timeFields }
            else {
                Button { editingSchedule = true } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(block.start.formatted(date: .abbreviated, time: block.isAllDay ? .omitted : .shortened))
                        Text("to " + (block.isAllDay ? calendar.calendar.date(byAdding: .day, value: -1, to: block.end)! : block.end).formatted(date: .abbreviated, time: block.isAllDay ? .omitted : .shortened))
                            .foregroundStyle(Palette.muted)
                        Text(block.isAllDay ? "All day · no timed allocation" : TimeText.duration(block.duration))
                            .font(CalendarDesign.metadata).foregroundStyle(Palette.accent)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).monospacedDigit().accessibilityLabel("Edit event schedule")
            }
        }
    }
    private var detailsFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            detailLabel("Notes")
            TextEditor(text: binding(\.notes, immediate: false))
                .font(CalendarDesign.metadata).scrollContentBackground(.hidden)
                .focused($field, equals: .notes)
                .frame(minHeight: 64, maxHeight: 100).padding(5)
                .background(inputSurface(focused: field == .notes))
                .accessibilityLabel("Notes").accessibilityHint("Multiline notes")
        }
    }
    private func detailLabel(_ title: String) -> some View {
        Text(title).font(CalendarDesign.compact.weight(.medium)).foregroundStyle(Palette.muted)
    }
    private func inputSurface(focused: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7).fill(Palette.surface)
            .overlay(RoundedRectangle(cornerRadius: 7)
                .stroke(focused ? Palette.accent : Palette.line, lineWidth: focused ? 1.5 : 0.75))
    }
    private var timeFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("All day", isOn: Binding(get: { block.isAllDay }, set: { value in
                let start = calendar.calendar.startOfDay(for: block.start)
                if value {
                    let endDay = calendar.calendar.startOfDay(for: block.end)
                    let end = block.end == endDay && endDay > start ? endDay : calendar.calendar.date(byAdding: .day, value: 1, to: endDay)!
                    calendar.editor?.block.timing = .allDay(start: start, exclusiveEnd: end)
                    calendar.editor?.block.trackActual = false
                } else {
                    let begin = calendar.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start)!
                    calendar.editor?.block.timing = .timed(start: begin, end: begin.addingTimeInterval(3600))
                }
                calendar.saveExisting(in: todos)
            })).toggleStyle(.checkbox)
            dateRow("Start", selection: binding(\.start), components: block.isAllDay ? [.date] : [.date, .hourAndMinute])
            if block.isAllDay {
                dateRow("Through", selection: Binding(get: { calendar.calendar.date(byAdding: .day, value: -1, to: block.end)! }, set: { date in
                    calendar.editor?.block.end = calendar.calendar.date(byAdding: .day, value: 1, to: calendar.calendar.startOfDay(for: date))!
                    calendar.saveExisting(in: todos)
                }), components: .date)
                Text("Date-level event · no timed allocation").font(CalendarDesign.compact).foregroundStyle(Palette.muted)
            } else {
                dateRow("End", selection: binding(\.end), components: [.date, .hourAndMinute])
                Text(TimeText.duration(block.duration)).font(CalendarDesign.compact.weight(.medium)).foregroundStyle(Palette.muted)
            }
        }
    }
    private func dateRow(_ title: String, selection: Binding<Date>, components: DatePickerComponents) -> some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(1).frame(width: 64, alignment: .leading)
            DatePicker(title, selection: selection, displayedComponents: components)
                .datePickerStyle(.field).labelsHidden().accessibilityLabel(title)
            Spacer(minLength: 0)
        }
    }

}

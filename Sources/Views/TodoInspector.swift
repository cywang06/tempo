import SwiftUI

struct TodoInspector: View {
    @EnvironmentObject var todos: TodoStore
    let id: String
    @State private var confirmDelete = false
    func binding<T>(_ key: WritableKeyPath<TodoItem, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { todos.item(id)?[keyPath: key] ?? fallback }, set: { value in todos.edit(id) { $0[keyPath: key] = value } })
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if case .scheduling = todos.inspectorMode {
                    Button { todos.inspectorMode = .details } label: { Label("Todo", systemImage: "chevron.left") }.buttonStyle(.plain)
                } else { Text("INTENTION").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(Palette.muted) }
                Spacer()
                Button { todos.dismissInspector() } label: { Image(systemName: "xmark").font(.system(size: 11)) }
                    .buttonStyle(.plain).accessibilityLabel("Close inspector").keyboardShortcut(.escape, modifiers: [])
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)
            if case let .scheduling(minutes) = todos.inspectorMode {
                MiniScheduler(close: { todos.inspectorMode = .details }, id: id, initialMinutes: minutes)
            } else if let todo = todos.item(id) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .top, spacing: 10) {
                                Button { todos.edit(id) { $0.isCompleted.toggle() } } label: {
                                    Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "circle").font(.system(size: 19, weight: .light)).foregroundStyle(Palette.accent)
                                }.buttonStyle(.plain).padding(.top, 4).accessibilityLabel("Complete selected Todo")
                                TextField("Todo title", text: binding(\.title, ""), axis: .vertical).textFieldStyle(.plain)
                                    .font(.system(size: 24, weight: .medium, design: .serif)).strikethrough(todo.isCompleted)
                            }
                            Text(todo.category.rawValue).font(.system(size: 11)).foregroundStyle(Palette.muted).padding(.leading, 29)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Deadline", systemImage: "calendar").font(.system(size: 12, weight: .medium))
                                Spacer()
                                Button(todo.deadline == nil ? "Add date" : "Clear") { todos.edit(id) { $0.deadline = $0.deadline == nil ? Date() : nil; $0.hasDeadlineTime = false } }
                                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.muted)
                            }
                            if todo.deadline != nil {
                                DatePicker("Deadline", selection: Binding(get: { todos.item(id)?.deadline ?? Date() }, set: { value in todos.edit(id) { $0.deadline = value } }), displayedComponents: todo.hasDeadlineTime ? [.date, .hourAndMinute] : [.date])
                                    .labelsHidden().datePickerStyle(.field).font(.system(size: 12))
                                Toggle("Include time", isOn: binding(\.hasDeadlineTime, false)).toggleStyle(.checkbox).font(.system(size: 10)).foregroundStyle(Palette.muted)
                            } else { Text("No deadline").font(.system(size: 12)).foregroundStyle(Palette.muted) }
                        }
                        PlannedTimeControl(minutes: binding(\.plannedMinutes, nil))
                        HStack(spacing: 8) {
                            Circle().fill(todo.priorityColor).frame(width: 7, height: 7)
                            Text(todo.attentionDescription).font(.system(size: 12, weight: .medium)).foregroundStyle(todo.priorityColor)
                            Spacer()
                            Text("Priority").font(.system(size: 10)).foregroundStyle(Palette.muted)
                        }
                        VStack(alignment: .leading, spacing: 13) {
                            Eyebrow(text: "TIME ALLOCATION")
                            TimeAllocationView(todo: todo, detailed: true)
                            ForEach(todos.linked(id)) { block in
                                HStack {
                                    RoundedRectangle(cornerRadius: 2).fill(Palette.accent.opacity(0.45)).frame(width: 3, height: 29)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(block.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.system(size: 11, weight: .medium))
                                        Text(TimeText.range(block)).font(.system(size: 10)).foregroundStyle(Palette.muted)
                                    }
                                    Spacer()
                                    Text(TimeText.duration(block.duration)).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                }
                            }
                            HStack {
                                if todos.remaining(id) > 0 {
                                    Button("Schedule Remaining") { todos.inspectorMode = .scheduling(minutes: min(480, todos.remaining(id))) }.buttonStyle(QuietButton(prominent: true))
                                }
                                Button { todos.inspectorMode = .scheduling(minutes: 60) } label: { Label("Time", systemImage: "plus") }.buttonStyle(QuietButton()).accessibilityLabel("Schedule Time")
                            }
                        }
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Notes").font(.system(size: 12, weight: .medium))
                            TextEditor(text: binding(\.notes, "")).font(.system(size: 12)).frame(minHeight: 65).scrollContentBackground(.hidden)
                                .padding(8).background(Palette.background, in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Notes")
                        }
                        Button("Delete Todo", role: .destructive) {
                            if todos.linked(id).isEmpty { todos.deleteTodo(id) } else { confirmDelete = true }
                        }.buttonStyle(.borderless)
                        DisclosureGroup("Supporting context") {
                            VStack(spacing: 12) {
                                Picker("Category", selection: binding(\.category, .personal)) { ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                                TextField("Location", text: binding(\.location, "")).textFieldStyle(.roundedBorder)
                            }.padding(.top, 12)
                        }.font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }.padding(.horizontal, 22).padding(.bottom, 22)
                }
            }
        }.foregroundStyle(Palette.ink)
            .confirmationDialog("Delete \(todos.item(id)?.title ?? "Todo")?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Todo", role: .destructive) { todos.deleteTodo(id) }
                Button("Cancel", role: .cancel) { }
            } message: { Text("This will also remove \(todos.linked(id).count) scheduled blocks from your calendar. Recorded time will be kept.") }
    }
}

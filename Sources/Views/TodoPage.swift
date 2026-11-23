import SwiftUI

struct TodoPage: View {
    @EnvironmentObject var todos: TodoStore
    @State private var rangePicker = false
    @State private var anchors: [String: CGRect] = [:]
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 25) {
                    header
                    HStack(alignment: .top, spacing: 32) {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Eyebrow(text: "YOUR INTENTIONS")
                                Spacer()
                                Menu {
                                    Picker("Sort", selection: $todos.sort) {
                                        ForEach(TodoSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                    }
                                } label: { HStack(spacing: 5) { Text(todos.sort.rawValue); Image(systemName: "arrow.up.arrow.down").font(.system(size: 9)) } }
                                    .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11)).foregroundStyle(Palette.muted).accessibilityLabel("Sort Todos")
                            }
                            Button { todos.onlyUnscheduled.toggle() } label: {
                                Text("Not Yet Scheduled · \(todos.unscheduledCount)").font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(todos.onlyUnscheduled ? Palette.accent : Palette.muted)
                            }.buttonStyle(.plain).accessibilityValue(todos.onlyUnscheduled ? "Filtered" : "All intentions")
                            TodoListView(creating: $todos.creatingTodo)
                        }.frame(width: max(300, (geometry.size.width - 84) * 0.42))
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Eyebrow(text: "PRIORITY LANDSCAPE")
                                Spacer()
                                Text("Drag to place attention").font(.system(size: 10)).foregroundStyle(Palette.muted)
                            }
                            TodoMatrixView()
                        }
                    }
                }.padding(.horizontal, 26).padding(.top, 17).padding(.bottom, 22)
                if let id = todos.selectedID, todos.item(id) != nil {
                    let key = (todos.selectionSource == .list ? "list-" : "map-") + id
                    let anchor = anchors[key] ?? CGRect(x: 26, y: 150, width: 300, height: 40)
                    let item = todos.item(id)!
                    let desiredHeight: CGFloat = todos.inspectorMode == .details ? CGFloat(548 + (item.deadline == nil ? 0 : 48) + todos.linked(id).count * 42 + (item.notes.isEmpty ? 0 : 24)) : 624
                    let height = min(min(680, desiredHeight), geometry.size.height - 24)
                    let rect = InspectorPlacement.frame(anchor: anchor, workspace: geometry.size, width: 374, height: height)
                    TodoInspector(id: id)
                        .frame(width: rect.width, height: rect.height, alignment: .top)
                        .background(Color(hex: 0xFCFCF8), in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.ink.opacity(0.07), lineWidth: 0.5))
                        .shadow(color: Palette.ink.opacity(0.12), radius: 22, x: 0, y: 8)
                        .offset(x: rect.minX, y: rect.minY).zIndex(10)
                }
            }.coordinateSpace(name: "todoWorkspace")
                .onPreferenceChange(TodoAnchorKey.self) { anchors = $0 }
                .onChange(of: todos.scope) { _, _ in if !todos.visible.contains(where: { $0.id == todos.selectedID }) { todos.dismissInspector() } }
                .onExitCommand { todos.dismissInspector() }
        }.foregroundStyle(Palette.ink)
    }
    private var header: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Todo").font(.system(size: 30, weight: .medium, design: .serif)).tracking(-0.8)
                Text("\(todos.visible.filter { !$0.isCompleted }.count) intentions").font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Picker("Time scope", selection: $todos.scope) {
                ForEach(TodoScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).frame(width: 192).labelsHidden()
            if todos.scope == .range {
                Button { rangePicker.toggle() } label: { Image(systemName: "calendar") }.buttonStyle(.plain)
                    .accessibilityLabel("Choose date range")
                    .popover(isPresented: $rangePicker) {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Choose a range").font(.headline)
                            DatePicker("From", selection: $todos.rangeStart, displayedComponents: .date)
                            DatePicker("Through", selection: $todos.rangeEnd, in: todos.rangeStart..., displayedComponents: .date)
                        }.padding(22).frame(width: 290)
                    }
            }
            Button { todos.creatingTodo = true } label: { Image(systemName: "plus") }.buttonStyle(QuietButton()).accessibilityLabel("Create Todo").help("Create Todo")
        }
    }
}
struct QuickTodoEntry: View {
    @State private var title = ""
    @FocusState private var focused: Bool
    var commit: (String) -> Void
    var cancel: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").foregroundStyle(Palette.accent)
            TextField("What would you like to do?", text: $title).textFieldStyle(.plain)
                .focused($focused).onSubmit { if !title.trimmingCharacters(in: .whitespaces).isEmpty { commit(title) } }
            Button(action: cancel) { Image(systemName: "xmark").font(.system(size: 10)) }.buttonStyle(.plain)
        }.padding(13).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.accent.opacity(0.3)))
            .task { try? await Task.sleep(for: .milliseconds(120)); focused = true }.onExitCommand(perform: cancel)
    }
}

struct TodoListView: View {
    @EnvironmentObject var todos: TodoStore
    @Binding var creating: Bool
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 1).id("quick-entry")
                    if creating {
                        QuickTodoEntry(commit: { _ = todos.create($0); creating = false }, cancel: { creating = false }).padding(.bottom, 12)
                    }
                    ForEach(todos.sortedVisible) { todo in
                        TodoRow(todo: todo).id(todo.id)
                        Rectangle().fill(Palette.line.opacity(0.7)).frame(height: 1).padding(.leading, 34)
                    }
                    HStack(spacing: 8) { Image(systemName: "plus"); Text("Add an intention"); Spacer() }
                        .font(.system(size: 11)).foregroundStyle(Palette.muted).padding(.vertical, 25).padding(.leading, 10)
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                        .contentShape(Rectangle()).onTapGesture(count: 2) { creating = true }.help("Double-click to create a Todo")
                }
            }.onChange(of: creating) { _, value in if value { proxy.scrollTo("quick-entry", anchor: .top) } }
                .onChange(of: todos.selectedID) { _, id in
                    if todos.selectionSource == .landscape, let id { proxy.scrollTo(id, anchor: .center) }
                }
        }
    }
}
struct TodoRow: View {
    @EnvironmentObject var todos: TodoStore
    let todo: TodoItem
    private var highlighted: Bool { todos.selectedID == todo.id || todos.hoveredID == todo.id }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { todos.edit(todo.id) { $0.isCompleted.toggle() } } label: {
                Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .light)).foregroundStyle(todo.isCompleted ? Palette.accent : Palette.muted.opacity(0.65))
            }.buttonStyle(.plain).accessibilityLabel("Complete \(todo.title)")
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(todo.title).font(.system(size: 14, weight: todo.attention > 0.75 ? .semibold : .medium)).strikethrough(todo.isCompleted)
                        .foregroundStyle(todo.isCompleted ? Palette.muted : todo.priorityTitleColor).lineLimit(2)
                    Spacer(minLength: 0)
                    Circle().fill(todo.priorityColor).frame(width: 7, height: 7).accessibilityLabel(todo.attentionDescription)
                }
                TimeAllocationView(todo: todo)
                HStack(spacing: 4) {
                    Text(todo.category.rawValue)
                    if let deadline = todo.deadline {
                        Text("·"); Text("Due \(deadline.formatted(.dateTime.month(.abbreviated).day()))\(todo.hasDeadlineTime ? " · " + TimeText.time(deadline) : "")")
                    }
                }.font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1)
            }
        }.padding(.vertical, 18).padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? todo.priorityColor.opacity(todos.selectedID == todo.id ? 0.08 : 0.04) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle()).onTapGesture { todos.select(todo.id, from: .list) }
            .onHover { todos.hoveredID = $0 ? todo.id : nil }
            .todoAnchor("list-" + todo.id)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Inspect") { todos.select(todo.id, from: .list) }
    }
}

struct TimeAllocationView: View {
    @EnvironmentObject var todos: TodoStore
    let todo: TodoItem
    var detailed = false
    var body: some View {
        let blocks = todos.linked(todo.id)
        let scheduled = todos.scheduled(todo.id)
        let remaining = todos.remaining(todo.id)
        let total = max(1, max(todo.plannedMinutes ?? 0, scheduled))
        VStack(alignment: .leading, spacing: detailed ? 12 : 8) {
            if let planned = todo.plannedMinutes {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    metric(planned, "Planned")
                    Spacer(minLength: 6)
                    metric(scheduled, "Scheduled")
                    Spacer(minLength: 6)
                    metric(remaining, "Remaining")
                }
            } else {
                Text(scheduled > 0 ? "\(TimeText.duration(scheduled * 60)) scheduled · Planned Time not set" : "Planned Time not set")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
            if todo.plannedMinutes != nil || scheduled > 0 {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                            RoundedRectangle(cornerRadius: 2).fill(Palette.accent.opacity(index.isMultiple(of: 2) ? 0.45 : 0.65))
                                .frame(width: max(0, (geo.size.width - Double(max(0, blocks.count)) * 2) * (block.duration / 60) / total))
                                .help("\(block.start.formatted(.dateTime.weekday(.abbreviated))) · \(TimeText.range(block)) · \(TimeText.duration(block.duration)) scheduled")
                        }
                        if remaining > 0 {
                            RoundedRectangle(cornerRadius: 2).fill(Palette.background)
                                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.muted.opacity(0.4), style: StrokeStyle(lineWidth: 0.7, dash: [2, 2])))
                        }
                    }
                }.frame(height: detailed ? 12 : 7)
                    .accessibilityLabel("Time allocation: \(TimeText.duration(scheduled * 60)) scheduled in \(blocks.count) blocks, \(TimeText.duration(remaining * 60)) remaining")
            }
            if let planned = todo.plannedMinutes, scheduled > planned {
                Text("+\(TimeText.duration((scheduled - planned) * 60)) beyond planned").font(.system(size: 10)).foregroundStyle(Palette.accent)
            }
        }
    }
    private func metric(_ minutes: Double, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(TimeText.duration(minutes * 60)).font(.system(size: detailed ? 18 : 12, weight: .medium)).monospacedDigit().foregroundStyle(Palette.ink)
            Text(title).font(.system(size: 9)).foregroundStyle(Palette.muted)
        }
    }
}

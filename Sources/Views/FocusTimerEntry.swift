import SwiftUI

/// A presentation of the shared session, never a separate timer.
struct FocusTimerEntry: View {
    @EnvironmentObject private var store: DashboardStore
    @EnvironmentObject private var todos: TodoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("tempo.focus.draftTitle") private var title = "Focus Session"
    @AppStorage("tempo.focus.draftCategory") private var category: Category = .personal
    @AppStorage("tempo.focus.draftTodo") private var todoID = ""
    @State private var showImmersive = false
    @State private var editingTitle = false
    @State private var editingSessionID: String?
    @State private var draftTitle = ""
    @State private var finished = false

    private var active: PersistentSession? { store.activePersistentSession }
    private var sessionTitle: String {
        active?.standalone?.title ?? active?.block?.title ?? (store.session == nil ? normalized(title) : store.live?.title ?? "Active session")
    }
    private var selectedCategory: Category { active?.standalone?.category ?? active?.block?.category ?? category }
    private var selectedTodoID: String { active?.standalone?.todoID ?? active?.block?.todoID ?? (store.session == nil ? todoID : "") }
    private var todoLabel: String {
        guard !selectedTodoID.isEmpty else { return "Link Todo" }
        return todos.item(selectedTodoID)?.title ?? "Unavailable Todo"
    }
    private var status: String {
        if todos.hasUnsavedChanges { return "Changes not saved" }
        if store.session != nil { return store.paused ? "Paused · active time is held" : "Tracking active time" }
        return finished ? "Session saved · ready again" : "Ready to focus"
    }
    private var canEdit: Bool { !todos.loadFailed && !store.isFinishing && !store.isDemo }
    private func normalized(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Focus Session" : trimmed
    }

    /// Read the latest snapshot at commit time so editing never restores stale timer segments.
    /// Calendar/Todo source records remain independent from this session's Actual metadata.
    private func editSession(title newTitle: String? = nil, category newCategory: Category? = nil, todo newTodo: String? = nil) {
        guard canEdit else { return }
        if var session = todos.activeSession {
            if var details = session.standalone {
                if let newTitle { details.title = normalized(newTitle) }
                if let newCategory { details.category = newCategory }
                if let newTodo { details.todoID = todos.item(newTodo)?.id }
                session.standalone = details
            } else if var block = session.block {
                if let newTitle { block.title = normalized(newTitle) }
                if let newCategory { block.category = newCategory }
                if let newTodo { block.todoID = todos.item(newTodo)?.id }
                session.block = block
            }
            todos.updateSession(session)
        } else if store.session == nil {
            if let newTitle { title = normalized(newTitle) }
            if let newCategory { category = newCategory }
            if let newTodo { todoID = newTodo }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Focus Timer", systemImage: "timer").font(TodayDesign.supporting).foregroundStyle(Palette.muted)
                Spacer()
                Button { showImmersive = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 28, height: 28)
                }.buttonStyle(.borderless).help("Enlarge Focus Timer").accessibilityLabel("Enlarge Focus Timer")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(TimeText.clock(store.elapsed)).font(TodayDesign.elapsed).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel("Elapsed focus time").accessibilityValue(TimeText.clock(store.elapsed))
                Button {
                    draftTitle = sessionTitle
                    editingSessionID = active?.id
                    editingTitle = true
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(sessionTitle).font(TodayDesign.heading).lineLimit(2).multilineTextAlignment(.leading)
                        Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!canEdit).help("Edit session title")
                    .accessibilityLabel("Edit session title: \(sessionTitle)")
                    .popover(isPresented: $editingTitle, arrowEdge: .bottom) {
                        FocusTitleEditor(title: $draftTitle, presented: $editingTitle) {
                            // A session may have finished elsewhere while this editor was open.
                            guard editingSessionID == active?.id else { return }
                            editSession(title: draftTitle)
                        }
                    }
            }
            HStack(alignment: .center, spacing: 10) {
                if store.session != nil {
                    Button { store.togglePause() } label: {
                        Label(store.paused ? "Resume" : "Pause", systemImage: store.paused ? "play.fill" : "pause.fill")
                            .frame(minWidth: 82, minHeight: 18)
                    }.buttonStyle(QuietButton(prominent: true, serif: true))
                        .disabled(store.isFinishing)
                    Button("Finish") {
                        Task {
                            await store.finishAnimated(reduceMotion: reduceMotion)
                            finished = store.session == nil && !todos.hasUnsavedChanges
                        }
                    }.frame(minWidth: 72, minHeight: 18)
                        .buttonStyle(QuietButton(serif: true))
                        .disabled(store.elapsed <= 0 || store.isFinishing).help("Finish and save active time")
                } else {
                    Button {
                        finished = false
                        store.startStandalone(title: title, category: category, todoID: todoID.isEmpty ? nil : todoID)
                    } label: { Label("Start", systemImage: "play.fill").frame(minWidth: 82, minHeight: 18) }
                        .buttonStyle(QuietButton(prominent: true, serif: true))
                        .accessibilityLabel("Start focus timer").disabled(todos.loadFailed || store.isDemo)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 7) {
                Image(systemName: todos.hasUnsavedChanges ? "exclamationmark.circle" : store.session == nil ? "circle" : store.paused ? "pause.circle" : "record.circle")
                    .accessibilityHidden(true)
                Text(status).fixedSize(horizontal: false, vertical: true)
                if todos.hasUnsavedChanges { Button("Retry") { todos.retrySave() }.buttonStyle(.borderless) }
            }.font(TodayDesign.supporting)
                .foregroundStyle(todos.hasUnsavedChanges ? TodayDesign.warning : Palette.muted)
            Divider().overlay(Palette.line)
            HStack(spacing: 16) {
                Menu {
                    Picker("Category", selection: Binding(get: { selectedCategory }, set: { editSession(category: $0) })) {
                        ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(selectedCategory.rawValue, systemImage: selectedCategory.symbol)
                }.fixedSize().accessibilityLabel("Session category").accessibilityValue(selectedCategory.rawValue)
                Menu {
                    Picker("Todo", selection: Binding(get: { selectedTodoID }, set: { editSession(todo: $0) })) {
                        Text("No linked Todo").tag("")
                        if !selectedTodoID.isEmpty && todos.item(selectedTodoID) == nil {
                            Text("Unavailable Todo").tag(selectedTodoID)
                        }
                        ForEach(todos.items) { Text($0.title).tag($0.id) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(todoLabel, systemImage: "link").lineLimit(1).truncationMode(.tail)
                }.accessibilityLabel("Session Todo association").accessibilityValue(todoLabel)
            }.menuStyle(.borderlessButton).font(TodayDesign.supporting).foregroundStyle(Palette.muted)
                .disabled(!canEdit)
        }.padding(TodayDesign.inset).foregroundStyle(Palette.ink)
            .modifier(TodaySurface(emphasized: store.session != nil && !store.paused, paused: store.session != nil && store.paused))
            .sheet(isPresented: $showImmersive) {
                ImmersiveFocus(title: $title, category: $category, todoID: $todoID, presented: $showImmersive)
                    .environmentObject(store).environmentObject(todos)
            }
    }
}

private struct FocusTitleEditor: View {
    @Binding var title: String
    @Binding var presented: Bool
    let save: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Session title").font(.system(size: 17, weight: .medium, design: .serif))
            TextField("Focus Session", text: $title).textFieldStyle(.roundedBorder)
                .accessibilityLabel("Session title").focused($focused)
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("An empty title uses “Focus Session”.").font(TodayDesign.supporting).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 10) {
                Button("Cancel") { presented = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") { save(); presented = false }.keyboardShortcut(.defaultAction)
            }.controlSize(.regular).padding(.top, 2)
        }.font(TodayDesign.body).padding(18).frame(width: 300)
            .foregroundStyle(Palette.ink).background(Palette.background).defaultFocus($focused, true)
            .task { focused = true }
    }
}

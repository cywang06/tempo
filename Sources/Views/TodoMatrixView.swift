import SwiftUI

struct TodoMatrixView: View {
    @EnvironmentObject var todos: TodoStore
    @State private var creating = false
    @State private var point = CGPoint(x: 0.5, y: 0.5)
    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 180)
            let height = max(1, geo.size.height - 90)
            ZStack {
                Color.clear.contentShape(Rectangle()).gesture(SpatialTapGesture(count: 2).onEnded { event in
                    point = CGPoint(x: min(1, max(0, (event.location.x - 90) / width)), y: min(1, max(0, 1 - (event.location.y - 45) / height)))
                    creating = true
                })
                Path { path in
                    path.move(to: CGPoint(x: 30, y: geo.size.height / 2)); path.addLine(to: CGPoint(x: geo.size.width - 30, y: geo.size.height / 2))
                    path.move(to: CGPoint(x: geo.size.width / 2, y: 22)); path.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height - 22))
                }.stroke(Palette.accent.opacity(0.22), lineWidth: 1).allowsHitTesting(false)
                axis("IMPORTANT").position(x: geo.size.width / 2, y: 7)
                axis("NOT IMPORTANT").position(x: geo.size.width / 2, y: geo.size.height - 7)
                axis("NOT URGENT").position(x: 40, y: geo.size.height / 2 + 18)
                axis("URGENT").position(x: geo.size.width - 28, y: geo.size.height / 2 + 18)
                ForEach(todos.visible) { todo in
                    let x = 90 + todo.urgency * width
                    let y = 45 + (1 - todo.importance) * height
                    PriorityLandscapeNode(todo: todo, width: width, height: height).position(x: x, y: y)
                }
                if creating {
                    QuickTodoEntry(commit: { _ = todos.create($0, urgency: point.x, importance: point.y); creating = false }, cancel: { creating = false })
                        .frame(width: min(250, geo.size.width - 20))
                        .position(x: min(geo.size.width - 130, max(130, 90 + point.x * width)), y: 45 + (1 - point.y) * height)
                }
            }.coordinateSpace(name: "priorityLandscape")
        }
    }
    private func axis(_ name: String) -> some View {
        Text(name).font(.system(size: 8, weight: .medium)).tracking(1.4).foregroundStyle(Palette.muted).allowsHitTesting(false)
    }
}

/// Gesture translation stays in this node. The authoritative Todo changes once on drop.
private struct PriorityLandscapeNode: View {
    let todo: TodoItem
    let width: CGFloat
    let height: CGFloat
    @EnvironmentObject private var todos: TodoStore
    @GestureState private var translation: CGSize?
    @State private var cancelled = false
    @State private var started = false
    @FocusState private var focused: Bool

    private var offset: CGSize {
        guard !cancelled, let translation else { return .zero }
        let point = PriorityDragPosition(origin: CGPoint(x: todo.urgency, y: todo.importance),
                                         translation: translation, size: CGSize(width: width, height: height))
        return CGSize(width: (point.urgency - todo.urgency) * width,
                      height: (todo.importance - point.importance) * height)
    }

    private var label: some View {
        Text(todo.title)
            .font(.system(size: 12, weight: focused || todos.selectedID == todo.id || todo.attention > 0.75 ? .semibold : .regular))
            .strikethrough(todo.isCompleted).lineLimit(1)
            .foregroundStyle(todo.isCompleted ? Palette.muted : todo.priorityColor)
            .padding(.horizontal, 7).padding(.vertical, 8)
            .background((focused || todos.selectedID == todo.id || todos.hoveredID == todo.id) ? todo.priorityColor.opacity(0.09) : Palette.background.opacity(0.9), in: Capsule())
            .frame(width: 164)
            .offset(offset)
            // Report the layout position, not every transient pointer offset, to the inspector.
            .todoAnchor("map-" + todo.id)
            .transaction { $0.animation = nil }
            .onTapGesture { todos.select(todo.id, from: .landscape) }
            .onHover { if translation == nil { todos.hoveredID = $0 ? todo.id : nil } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("priorityLandscape"))
                .updating($translation) { value, state, transaction in
                    state = value.translation
                    transaction.animation = nil
                }
                .onChanged { _ in
                    if !started {
                        started = true
                        cancelled = false
                        todos.beginPriorityDrag(todo.id)
                    }
                }
                .onEnded { value in
                    if !cancelled {
                        let point = PriorityDragPosition(origin: CGPoint(x: todo.urgency, y: todo.importance),
                                                         translation: value.translation, size: CGSize(width: width, height: height))
                        todos.commitPriorityDrag(todo.id, position: point)
                    }
                    started = false
                    todos.endPriorityDrag()
                }
    }

    private var interactiveLabel: some View {
        label.gesture(drag)
            .onChange(of: translation == nil) { _, ended in
                if ended && started {
                    started = false
                    todos.endPriorityDrag()
                }
            }
            .onDisappear { if started { todos.endPriorityDrag() } }
            .focusable().focusEffectDisabled().focused($focused)
            .onExitCommand { cancelled = true; todos.endPriorityDrag() }
    }

    var body: some View {
        interactiveLabel
            .onKeyPress(.return) { todos.select(todo.id, from: .landscape); return .handled }
            .onKeyPress(.leftArrow) { adjust(-0.05, 0); return .handled }
            .onKeyPress(.rightArrow) { adjust(0.05, 0); return .handled }
            .onKeyPress(.upArrow) { adjust(0, 0.05); return .handled }
            .onKeyPress(.downArrow) { adjust(0, -0.05); return .handled }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(todo.title), \(todo.attentionDescription)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { todos.select(todo.id, from: .landscape) }
            .accessibilityAction(named: "More urgent") { adjust(0.05, 0) }
            .accessibilityAction(named: "Less urgent") { adjust(-0.05, 0) }
            .accessibilityAction(named: "More important") { adjust(0, 0.05) }
            .accessibilityAction(named: "Less important") { adjust(0, -0.05) }
    }

    private func adjust(_ urgency: Double, _ importance: Double) {
        guard !started else { return }
        todos.edit(todo.id) { $0.urgency += urgency; $0.importance += importance }
    }
}

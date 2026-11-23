import Foundation

@MainActor enum TodoTests {
    private static func priorityDrag() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TodoStore.persistent(directory: root)
        let id = store.create("Synthetic drag")!
        let other = store.create("Stationary")!
        let original = store.item(id)!
        let stationary = store.item(other)!
        let group = root.appendingPathComponent("snapshot")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        var reloads = 0
        store.enableWidgetPublication(WidgetPublisher(directory: group) { if $0 == "tempo.todo" { reloads += 1 } })
        reloads = 0
        store.beginPriorityDrag(id)
        let before = DispatchTime.now().uptimeNanoseconds
        var position = PriorityDragPosition(origin: CGPoint(x: original.urgency, y: original.importance),
                                            translation: .zero, size: CGSize(width: 300, height: 500))
        for i in 0..<100 {
            position = PriorityDragPosition(origin: CGPoint(x: original.urgency, y: original.importance),
                                            translation: CGSize(width: i, height: -i), size: CGSize(width: 300, height: 500))
        }
        assert(store.item(id) == original && reloads == 0)
        store.endPriorityDrag()
        assert(TodoStore.persistent(directory: root).item(id) == original, "Cancel never writes movement")
        store.beginPriorityDrag(id)
        store.commitPriorityDrag(id, position: position)
        store.commitPriorityDrag(id, position: position)
        store.endPriorityDrag()
        assert(reloads == 1 && store.item(other) == stationary)
        assert(TodoStore.persistent(directory: root).item(id)?.urgency == position.urgency)
        let edge = PriorityDragPosition(origin: .zero, translation: CGSize(width: 9999, height: -9999), size: .zero)
        assert(edge.urgency == 1 && edge.importance == 1)
        print("PASS: priority drag 100 transient updates, cancellation, single persisted drop, repeated drop and stable neighbors; elapsed ms \(Double(DispatchTime.now().uptimeNanoseconds - before) / 1e6)")
    }

    static func run() {
        try! priorityDrag()
        let defaults = UserDefaults(suiteName: "tempo.tests.v02")!
        defaults.removePersistentDomain(forName: "tempo.tests.v02")
        defer { defaults.removePersistentDomain(forName: "tempo.tests.v02") }
        let store = TodoStore(preferences: defaults)
        assert(store.scheduled("project") == 120 && store.remaining("project") == 60)
        store.schedule("project", start: store.today.addingTimeInterval(18 * 3600), minutes: 120)
        assert(store.scheduled("project") == 240 && store.remaining("project") == 0)
        store.edit("project") { $0.isCompleted = true }
        assert(store.linked("project").allSatisfy { !$0.completed })
        store.blocks[0].completed = true
        assert(store.item("midterm")?.isCompleted == false)
        let id = store.create("  New intention  ", urgency: 0.237, importance: 0.819)!
        assert(store.item(id)?.title == "New intention" && store.item(id)?.plannedMinutes == nil)
        assert(store.item(id)?.urgency == 0.237 && store.item(id)?.importance == 0.819)
        store.edit(id) { $0.urgency = -1; $0.importance = 2 }
        assert(store.item(id)?.urgency == 0 && store.item(id)?.importance == 1)
        assert(store.create("  ") == nil)
        assert(store.visible.contains { $0.id == id })
        store.scope = .range
        store.rangeStart = store.today.addingTimeInterval(86400 * 20)
        store.rangeEnd = store.rangeStart
        assert(store.visible.contains { $0.id == "email" }, "Open overdue tasks carry forward")
        assert(!store.visible.contains { $0.id == "project" }, "Completed past tasks do not carry forward")
        store.select(id, from: .list); store.select(id, from: .landscape)
        assert(store.selectedID == id)
        store.scope = .today
        assert(store.sort == .priority)
        let order = store.sortedVisible.map(\.id)
        store.beginPriorityDrag("room")
        store.edit("room") { $0.urgency = 1; $0.importance = 1 }
        assert(store.sortedVisible.map(\.id) == order, "List order must remain frozen throughout dragging")
        store.endPriorityDrag()
        assert(store.sortedVisible.first?.id == "room", "Drop commits new priority order")
        store.sort = .deadline
        let dated = store.sortedVisible.compactMap(\.deadline)
        assert(!dated.isEmpty)
        assert(store.sortedVisible.last?.deadline == nil)
        assert(TodoStore(preferences: defaults).sort == .deadline, "Sort preference survives store recreation")
        assert(store.item("room")?.urgency == 1, "Deadline sort never changes urgency")
        store.inspectorMode = .scheduling(minutes: 60)
        store.select("email", from: .landscape)
        assert(store.inspectorMode == .details, "Changing selected task cancels uncommitted scheduling")
        let space = CGSize(width: 1000, height: 720)
        let right = InspectorPlacement.frame(anchor: CGRect(x: 30, y: 100, width: 200, height: 40), workspace: space, width: 374, height: 650)
        let left = InspectorPlacement.frame(anchor: CGRect(x: 800, y: 100, width: 160, height: 40), workspace: space, width: 374, height: 650)
        assert(right.minX == 242 && left.maxX == 788)
        assert(right.minY >= 12 && right.maxY <= 708)
        print("PASS: frozen-drag ordering, priority/deadline sort, remembered preference, inspector mode and anchor geometry")
        print("PASS: Todo allocation, overscheduling, separate completion, quick create, continuous priority, scope and selection")
    }
}

import Foundation

@MainActor enum PersistenceTests {
    static func run() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TodoStore.persistent(directory: root)
        assert(!store.loadFailed && store.items.isEmpty && store.blocks.isEmpty)
        let id = store.create("Persistence test")!
        store.edit(id) { $0.plannedMinutes = 180 }
        store.schedule(id, start: Date(), minutes: 60)
        let blockID = store.blocks[0].id
        let restored = TodoStore.persistent(directory: root)
        assert(restored.item(id)?.plannedMinutes == 180 && restored.block(blockID) != nil)
        for index in 0..<20 { store.edit(id) { $0.notes = "Revision \(index)" } }
        assert(TodoStore.persistent(directory: root).item(id)?.notes == "Revision 19")
        store.deleteTodo(id)
        assert(TodoStore.persistent(directory: root).items.isEmpty)
        assert(TodoStore.persistent(directory: root).blocks.isEmpty)
        let url = root.appendingPathComponent("records.json")
        let corrupt = Data("invalid".utf8)
        try! corrupt.write(to: url)
        let failed = TodoStore.persistent(directory: root)
        assert(failed.loadFailed && failed.storageError != nil)
        _ = failed.create("Must not overwrite")
        assert(failed.items.isEmpty)
        assert(try! Data(contentsOf: url) == corrupt)
        // A v0.6 active event session upgrades in memory without rewriting its original file.
        var previous = TempoDocument()
        let start = Date(), oldBlock = TimeBlock(id: "legacy-block", title: "Legacy", category: .personal, start: start, end: start.addingTimeInterval(1800))
        previous.blocks = [oldBlock]
        previous.activeSession = PersistentSession(block: oldBlock, runningSince: start, checkpoint: start)
        var previousJSON = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(previous)) as! [String: Any]
        previousJSON["schemaVersion"] = 2
        var oldSession = previousJSON["activeSession"] as! [String: Any]; oldSession.removeValue(forKey: "standalone"); previousJSON["activeSession"] = oldSession
        let legacyData = try! JSONSerialization.data(withJSONObject: previousJSON)
        try! legacyData.write(to: url)
        let migrated = TodoStore.persistent(directory: root)
        assert(!migrated.loadFailed && migrated.activeSession?.block?.id == oldBlock.id && migrated.activeSession?.standalone == nil)
        assert(try! Data(contentsOf: url) == legacyData)
        var unsupported = TempoDocument(); unsupported.schemaVersion = 99
        try! JSONEncoder().encode(unsupported).write(to: url)
        assert(TodoStore.persistent(directory: root).loadFailed)
        try! FileManager.default.removeItem(at: url)
        let fresh = TodoStore.persistent(directory: root)
        let first = fresh.create("Retain memory on failure")!
        try! FileManager.default.removeItem(at: root)
        try! Data("directory blocked".utf8).write(to: root)
        fresh.edit(first) { $0.notes = "unsaved" }
        assert(!fresh.canQuitSafely && !fresh.retryBeforeQuit())
        assert(fresh.hasUnsavedChanges && fresh.storageError != nil && fresh.item(first)?.notes == "unsaved")
        try! FileManager.default.removeItem(at: root)
        assert(fresh.retryBeforeQuit() && fresh.canQuitSafely)
        assert(!fresh.hasUnsavedChanges && TodoStore.persistent(directory: root).item(first)?.notes == "unsaved")
        let fixture = TodoStore(fixture: CalendarQAFixture.make("Normal Week"))
        fixture.edit("essay") { $0.notes = "QA only" }
        assert(TodoStore.persistent(directory: root).item("essay") == nil)
        print("PASS: persistent Todo/Calendar reload, stable IDs, ordered edits, cascade deletion, corruption/schema rejection, failure retry and fixture isolation")
    }
}

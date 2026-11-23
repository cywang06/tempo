import Foundation

@MainActor enum WidgetSlotTests {
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func read(_ id: String) throws -> HubTabMode { try WidgetSlotSelection(directory: root).mode(for: id) }
        let storage = WidgetSlotSelection(directory: root)
        try storage.select(.now, for: "slot-1"); try storage.select(.time, for: "slot-2")
        try storage.select(.todo, for: "slot-1")
        let first = try read("slot-1"), second = try read("slot-2")
        assert(first == .todo && second == .time)
        for mode in HubTabMode.allCases {
            try storage.select(mode, for: "slot-2")
            let stillFirst = try read("slot-1"); assert(stillFirst == .todo)
        }
        assert(WidgetSlotID.collides("slot-1", configuredIDs: ["slot-1", "slot-1"]))
        assert(!WidgetSlotID.collides("slot-1", configuredIDs: ["slot-1", "slot-2"]))
        for bad in ["", "a", "slot-0", "slot-01", "slot-10001", "../records", "slot-1/../records"] {
            assert(WidgetSlotID(bad) == nil)
            do { try storage.select(.time, for: bad); assertionFailure("Invalid slot wrote a file") } catch { }
        }
        assert(WidgetSlotID("slot-10000")?.number == 10000)
        let legacy = root.appendingPathComponent("tempo-hub-tab-experiment-a.json")
        try Data("legacy channel untouched".utf8).write(to: legacy)
        try storage.select(.now, for: "slot-3")
        assert(try! String(contentsOf: legacy) == "legacy channel untouched")
        let missing = try storage.mode(for: "slot-4", initial: .todo); assert(missing == .todo)
        try storage.select(.now, for: "slot-4")
        let changed = try storage.mode(for: "slot-4", initial: .todo); assert(changed == .now)
        try Data("broken".utf8).write(to: root.appendingPathComponent("tempo-hub-slot-4.json"))
        do { _ = try read("slot-4"); assertionFailure("Corrupt slot became an empty/default selection") } catch { }
        do { _ = try WidgetSlotSelection(directory: nil).mode(for: "slot-1"); assertionFailure("Missing group accepted") } catch { }
        print("PASS: independent explicit widget slots, repeated switching/reload, duplicate detection, invalid/stale IDs, first selection and legacy channel isolation")
    }
}

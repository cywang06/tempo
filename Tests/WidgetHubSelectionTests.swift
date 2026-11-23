import Foundation

@MainActor enum WidgetHubSelectionTests {
    private static func check(_ condition: @autoclosure () throws -> Bool, _ message: String = "") throws {
        let result = try condition()
        assert(result, message)
    }
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for url in [root, other] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        defer { for url in [root, other] { try? FileManager.default.removeItem(at: url) } }
        let records = root.appendingPathComponent("records.json")
        let snapshot = root.appendingPathComponent(WidgetSnapshot.filename)
        let sentinel = Data("domain records must not change".utf8)
        try sentinel.write(to: records)
        try Data().write(to: snapshot)
        let fresh = WidgetHubSelection(directory: other)
        try check(try fresh.mode(for: .a, initial: .todo) == .todo)
        try fresh.select(.now, channel: .a)
        try check(try fresh.mode(for: .a, initial: .todo) == .now,
                  "The first NOW click must override an initial configured TODO, even before a preference file exists")
        var writes = 0
        var selection = WidgetHubSelection(directory: root)
        selection.writeData = { data, url in writes += 1; try data.write(to: url, options: .atomic) }
        try check(try selection.mode(for: .a) == .now)
        for mode: HubTabMode in [.todo, .time, .now] {
            try selection.select(mode, channel: .a)
            try check(try WidgetHubSelection(directory: root).mode(for: .a) == mode)
        }
        try selection.select(.now, channel: .a)
        try check(writes == 3, "Repeated same-mode actions never rewrite presentation preferences")
        try selection.select(.todo, channel: .b)
        try check(try selection.mode(for: .a) == .now && selection.mode(for: .b) == .todo)
        try check(try WidgetHubSelection(directory: other).mode(for: .b) == .now, "App Group directories isolate mode")
        try selection.select(.time, channel: .b)
        try check(try WidgetHubSelection(directory: root).mode(for: .b) == .time,
               "Two instances deliberately configured for B read the same durable mode")
        try check(try Data(contentsOf: records) == sentinel && Data(contentsOf: snapshot).isEmpty,
               "Switching is presentation only and works without a usable domain snapshot")
        var writeFailure = selection
        writeFailure.writeData = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        do { try writeFailure.select(.todo, channel: .a); assertionFailure("Write failure must escape") }
        catch { assert((error as NSError).code == CocoaError.fileWriteNoPermission.rawValue) }
        try check(try selection.mode(for: .a) == .now, "Failed selection leaves prior durable mode")
        var readFailure = selection
        readFailure.readData = { _ in throw CocoaError(.fileReadNoPermission) }
        do { _ = try readFailure.mode(for: .a); assertionFailure("Read failure must not become NOW") }
        catch { assert((error as NSError).code == CocoaError.fileReadNoPermission.rawValue) }
        do { try readFailure.select(.todo, channel: .a); assertionFailure("Failed read must block write") }
        catch { }
        try selection.select(.todo, channel: .a)
        try check(try selection.mode(for: .a) == .todo, "Retry succeeds after a transient write failure")
        do { _ = try WidgetHubSelection(directory: nil).mode(for: .a); assertionFailure("No substitute container") }
        catch { }
        let modeFile = root.appendingPathComponent("tempo-hub-tab-experiment-a.json")
        for data in [Data("broken".utf8), Data("{\"version\":99,\"mode\":\"now\"}".utf8)] {
            try data.write(to: modeFile)
            do { _ = try selection.mode(for: .a); assertionFailure("Corrupt or unsupported mode is unavailable") }
            catch { }
        }
        print("PASS: Hub tab transitions/repetition, channel sharing and independence, reload reads, App Group isolation, failed reads/writes/retry, schema and no domain mutations")
    }
}

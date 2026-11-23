import Foundation

@MainActor enum WidgetOwnerTests {
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var lease: TempoStoreLease? = try TempoStoreLease(directory: root)
        let file = root.appendingPathComponent("records.json")
        let sentinel = Data("authoritative records must stay untouched".utf8)
        try sentinel.write(to: file)
        func secondOwner() throws -> Int32 {
            let process = Process(); process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = ["--widget-owner-child", root.path]
            try process.run(); process.waitUntilExit(); return process.terminationStatus
        }
        let denied = try withExtendedLifetime(lease) { try secondOwner() }
        assert(denied == 73)
        lease = nil
        let allowed = try secondOwner()
        assert(allowed == 0 && (try! Data(contentsOf: file)) == sentinel)
        print("PASS: real subprocess ownership exclusion, lease release/reacquisition and unchanged authoritative records")
    }
}

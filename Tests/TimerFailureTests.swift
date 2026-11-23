import Foundation

@MainActor enum TimerFailureTests {
    static func run() {
        for operation in ["checkpoint", "pause", "resume", "deactivate", "finish"] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let records = TodoStore.persistent(directory: root)
            var now = Date()
            let dashboard = DashboardStore(ticking: false, clock: { now }, monotonic: { now.timeIntervalSinceReferenceDate })
            dashboard.connect(to: records)
            let id = records.create("Failure path")!
            records.schedule(id, start: now, minutes: 60)
            dashboard.refresh(); dashboard.start(records.blocks[0])
            if operation == "resume" { dashboard.togglePause() }
            let durable = records.durableSession!
            let disk = try! Data(contentsOf: root.appendingPathComponent("records.json"))
            try! FileManager.default.removeItem(at: root)
            try! Data("blocked".utf8).write(to: root)
            now.addTimeInterval(30); dashboard.refresh()
            switch operation {
            case "pause", "resume": dashboard.togglePause()
            case "deactivate": dashboard.checkpoint(at: now)
            case "finish": dashboard.finish()
            default: break
            }
            assert(records.hasUnsavedChanges && records.durableSession == durable)
            assert(records.activeSession?.id == durable.id)
            try! FileManager.default.removeItem(at: root)
            try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try! disk.write(to: root.appendingPathComponent("records.json"))
            let restarted = TodoStore.persistent(directory: root)
            assert(restarted.activeSession == durable && restarted.actualEntries.isEmpty)
            records.edit(id) { $0.notes = "Newer mutation" }
            records.retrySave()
            if operation == "finish" { dashboard.finish(); dashboard.finish() }
            let restored = TodoStore.persistent(directory: root)
            assert(!records.hasUnsavedChanges && restored.item(id)?.notes == "Newer mutation")
            if operation == "finish" { assert(restored.actualEntries.count == 1 && restored.activeSession == nil) }
        }
        for jump in [-3600.0, 3600.0] {
            let records = TodoStore(fixture: CalendarQAFixture(reference: Date(), items: [], blocks: []))
            var wall = Date(); var ticks = 0.0
            let dashboard = DashboardStore(ticking: false, clock: { wall }, monotonic: { ticks })
            dashboard.connect(to: records)
            let id = records.create("Clock")!; records.schedule(id, start: wall, minutes: 60)
            dashboard.refresh(); dashboard.start(records.blocks[0])
            wall.addTimeInterval(jump); ticks += 1; dashboard.refresh()
            assert(dashboard.paused && dashboard.elapsed == 0 && dashboard.recovered)
        }
        print("PASS: forward/backward wall-clock jumps conservatively pause without invented duration")
        print("PASS: five independent storage failure paths: checkpoint, pause, resume, deactivation and Finish; durable-boundary reload, retry and newer-mutation preservation")
    }
}

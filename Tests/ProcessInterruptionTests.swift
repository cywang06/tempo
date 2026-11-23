import Foundation
import Darwin

@MainActor enum ProcessInterruptionTests {
    static func child(_ point: String, root: URL) {
        let records = TodoStore.persistent(directory: root)
        let start = Date(timeIntervalSince1970: 1792692000)
        let id = records.create("Committed before interruption")!
        records.edit(id) { $0.notes = "Keep this edit" }
        records.schedule(id, start: start, minutes: 90)
        var session = PersistentSession(block: records.blocks[0], runningSince: start, checkpoint: start)
        records.updateSession(session)
        if point != "before-checkpoint" {
            session.pause(at: start.addingTimeInterval(30))
            session.runningSince = start.addingTimeInterval(30)
            records.updateSession(session)
        }
        if point == "after-finish" {
            session.pause(at: start.addingTimeInterval(45))
            assert(records.finishSession(session))
        }
        // Abrupt process death: no application shutdown or cleanup handlers.
        kill(getpid(), SIGKILL)
        fatalError("SIGKILL returned")
    }
    static func run() {
        for point in ["before-checkpoint", "after-checkpoint", "before-finish", "after-finish"] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = ["--interruption-child", point, root.path]
            try! process.run(); process.waitUntilExit()
            assert(process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL)
            let records = TodoStore.persistent(directory: root)
            assert(!records.loadFailed && records.items.count == 1 && records.items[0].notes == "Keep this edit")
            assert(records.blocks.count == 1 && records.blocks[0].duration == 5400)
            if point == "after-finish" {
                assert(records.activeSession == nil && records.actualEntries.count == 1 && records.actualEntries[0].duration == 45)
            } else {
                let saved = records.activeSession!
                assert(saved.duration == (point == "before-checkpoint" ? 0 : 30))
                let dashboard = DashboardStore(ticking: false)
                dashboard.connect(to: records)
                assert(dashboard.paused && records.activeSession!.id == saved.id)
                dashboard.finish(); dashboard.finish()
                assert(records.actualEntries.count == (point == "before-checkpoint" ? 0 : 1))
            }
        }
        print("PASS: real SIGKILL subprocesses before/after checkpoint and before/after Finish; committed edits, durable boundary, paused recovery and no duplicate Actual")
    }
}

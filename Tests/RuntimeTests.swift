import Foundation

@MainActor enum RuntimeTests {
    static func run() {
        let fixed = Date(timeIntervalSince1970: 1792866600)
        let production = DashboardStore(ticking: false, demo: false, clock: { fixed })
        assert(!production.isDemo && production.now == fixed && production.blocks.isEmpty && production.session == nil)
        production.reset(); assert(production.blocks.isEmpty && production.now == fixed)
        let qa = DashboardStore(ticking: false)
        assert(qa.isDemo && qa.now == DemoDay.initialNow && !qa.blocks.isEmpty)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let records = TodoStore.persistent(directory: root)
        production.connect(to: records)
        assert(production.now == fixed && production.blocks.isEmpty && !records.loadFailed)
        let id = records.create("Production connection")!
        records.schedule(id, start: fixed, minutes: 90)
        production.refresh()
        assert(production.blocks.map(\.id) == records.blocks.map(\.id))
        production.start(records.blocks[0])
        let sessionID = records.activeSession!.id
        production.connect(to: records) // SwiftUI may appear again; do not recover a live session.
        assert(!production.paused && !production.recovered && records.activeSession?.id == sessionID)
        production.now = fixed.addingTimeInterval(10)
        production.finish()
        let reloaded = TodoStore.persistent(directory: root)
        assert(reloaded.actualEntries.count == 1 && reloaded.actualEntries[0].duration == 10)
        assert(reloaded.actualEntries[0].sessionID == sessionID)
        let calendar = CalendarStore(clock: { fixed })
        assert(calendar.now == fixed && Calendar.current.isDate(calendar.reference, inSameDayAs: fixed))
        assert(production.dayStart == Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: fixed))
        let path = try! TempoDocumentStorage.personalDirectory()
        assert(path.path.hasSuffix("/Application Support/Tempo") && path != root)
        print("PASS: real-runtime clock injection, no production demo seed/reset, QA clock isolation, current calendar boundaries and separate temporary storage")
    }
}

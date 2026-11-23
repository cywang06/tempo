import Foundation

@MainActor enum BackupTests {
    static func run() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TodoStore.persistent(directory: root)
        let id = store.create("Backup round trip")!
        store.edit(id) { $0.notes = "Unicode 🌿\nsecond line"; $0.plannedMinutes = 180 }
        store.schedule(id, start: Date(), minutes: 90)
        let exported = try! store.exportBackup()
        let original = try! store.validateBackup(exported)
        store.edit(id) { $0.notes = "changed" }
        do { _ = try store.restoreBackup(original, confirmed: false); assertionFailure() } catch {}
        assert(store.item(id)?.notes == "changed")
        let recovery = try! store.restoreBackup(original, confirmed: true)
        assert(store.item(id)?.notes == original.todos[0].notes)
        assert(try! store.validateBackup(Data(contentsOf: recovery)).todos[0].notes == "changed")
        let restoredExport = try! store.exportBackup()
        let restored = try! store.validateBackup(restoredExport)
        assert(restored.todos == original.todos && restored.blocks == original.blocks && restored.entries == original.entries)
        assert(restored.widgetTimerToken != original.widgetTimerToken)
        assert(TodoStore.persistent(directory: root).blocks == original.blocks)
        for malformed in [Data("bad".utf8), Data("{\"schemaVersion\":99}".utf8)] {
            do { _ = try store.validateBackup(malformed); assertionFailure() } catch {}
        }
        var duplicate = original; duplicate.todos.append(original.todos[0])
        do { _ = try store.restoreBackup(duplicate, confirmed: true); assertionFailure() } catch {}
        assert(try! store.exportBackup() == restoredExport)
        store.updateSession(PersistentSession(block: store.blocks[0], runningSince: Date(), checkpoint: Date()))
        do { _ = try store.restoreBackup(original, confirmed: true); assertionFailure() } catch {}
        do { _ = try store.exportBackup(); assertionFailure() } catch {}
        print("PASS: backup round trip, replacement confirmation, recovery copy, restart, invalid payload rejection and active-session protection")
    }
}

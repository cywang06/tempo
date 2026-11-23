import Foundation

@MainActor enum CalendarImportTests {
    static let source = ImportCalendarSource(id: "source-a", title: "Same name", sourceTitle: "Synthetic A")
    static let other = ImportCalendarSource(id: "source-b", title: "Same name", sourceTitle: "Synthetic B")
    nonisolated static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return value
    }
    nonisolated static func date(_ month: Int, _ day: Int, _ hour: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }
    static func event(_ id: String = "one", start: Date = date(10, 27), minutes: Double = 60) -> CalendarImportEvent {
        CalendarImportEvent(calendarID: source.id, itemID: id, externalID: "external-" + id, title: "Synthetic import", start: start, end: start.addingTimeInterval(minutes * 60))
    }
    static func root() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("Tempo-import-" + UUID().uuidString) }
    static func run() async {
        await authorizationAndPreview()
        transactionsAndHistory()
        boundariesAndSharedData()
        eventKitAllDayBoundaries()
        await changesAndFailure()
    }
    static func eventKitAllDayBoundaries() {
        // Captured real EventKit representation: Oct 28 00:00 through 23:59:59.
        let start = date(10, 28, 0), next = date(10, 29, 0)
        let end = CalendarImportDates.exclusiveAllDayEnd(next.addingTimeInterval(-1), calendar: calendar)
        assert(end == next)
        var value = event("real-all-day", start: start); value.allDay = true; value.end = end
        assert(value.validationIssue(calendar: calendar) == nil)
        assert(value.block(category: .personal, importedAt: start).scheduled(in: DateInterval(start: start, end: next)) == 0)
        // Already exclusive inputs are unchanged, and multi-day intervals keep their full span.
        assert(CalendarImportDates.exclusiveAllDayEnd(next, calendar: calendar) == next)
        let multiEnd = date(10, 31, 0)
        assert(CalendarImportDates.exclusiveAllDayEnd(multiEnd.addingTimeInterval(-1), calendar: calendar) == multiEnd)
        // DST day lengths must follow calendar boundaries, never a fixed 86,400 seconds.
        for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
            let first = date(month, day, 0), last = calendar.date(byAdding: .day, value: 1, to: date(month, day, 0))!
            assert(last.timeIntervalSince(first) == Double(hours * 3600))
            assert(CalendarImportDates.exclusiveAllDayEnd(last.addingTimeInterval(-1), calendar: calendar) == last)
        }
        // Do not normalize arbitrary times, fractional near-midnights, or non-finite input.
        for bad in [date(10, 28, 12), next.addingTimeInterval(-2), next.addingTimeInterval(-0.5)] {
            assert(CalendarImportDates.exclusiveAllDayEnd(bad, calendar: calendar) == bad)
            value.end = bad; assert(value.validationIssue(calendar: calendar) != nil)
        }
        assert(CalendarImportDates.exclusiveAllDayEnd(Date(timeIntervalSinceReferenceDate: .infinity), calendar: calendar).timeIntervalSinceReferenceDate.isInfinite)
        print("PASS: real EventKit inclusive all-day end normalization, exclusive/multiday preservation, 23h/25h DST days and ambiguous-boundary rejection")
    }
    static func authorizationAndPreview() async {
        let path = root(); defer { try? FileManager.default.removeItem(at: path) }
        let store = TodoStore.persistent(directory: path)
        for status in [CalendarImportAccess.notDetermined, .authorized, .denied, .restricted] {
            let provider = SyntheticCalendarProvider(access: status, sources: [source, other], events: [event()])
            let model = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
            let requests = await provider.requestCount; let reads = await provider.eventReadCount
            assert(requests == 0 && reads == 0 && model.selectedSources.isEmpty)
            await model.loadSources()
            if status == .notDetermined || status == .authorized {
                assert(model.sources.count == 2 && model.sources[0].title == model.sources[1].title && model.sourceLabel(source.id) != model.sourceLabel(other.id))
                assert(model.categories.values.allSatisfy { $0 == .personal } && model.selectedSources.isEmpty)
                await model.preview(in: store); assert(model.error != nil && model.rows.isEmpty)
                model.selectedSources = [source.id]; await model.preview(in: store)
                assert(model.rows.count == 1 && model.selectedEvents.count == 1 && store.blocks.isEmpty)
                await provider.setAccess(.denied); await model.commit(in: store)
                assert(model.error != nil && store.blocks.isEmpty) // access revoked after preview
            } else {
                assert(model.sources.isEmpty && model.error != nil)
                let eventReads = await provider.eventReadCount; assert(eventReads == 0)
            }
        }
        let provider = SyntheticCalendarProvider(sources: [source], events: [event()])
        let model = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await model.loadSources(); model.selectedSources = ["missing"]; await model.preview(in: store)
        assert(model.error != nil && model.rows.isEmpty)
        model.selectedSources = [source.id]; await provider.setSources([]); await model.preview(in: store)
        assert(model.error != nil && store.blocks.isEmpty)
        await provider.setSources([source]); await provider.setEvents([]); await model.preview(in: store)
        assert(model.rows.isEmpty && model.stage == .preview && store.blocks.isEmpty)
        assert(!FileManager.default.fileExists(atPath: path.appendingPathComponent("records.json").path))
        let failedRequest = SyntheticCalendarProvider(access: .notDetermined, sources: [source], events: [event()])
        await failedRequest.setRequestFailure(true)
        let failedModel = CalendarImportModel(provider: failedRequest, now: date(10, 27))
        await failedModel.loadSources()
        let failedReads = await failedRequest.eventReadCount
        assert(failedModel.error != nil && failedReads == 0 && !failedModel.busy)
        print("PASS: import authorization, no startup reads/prompts, same-name source selection, missing sources, revoked access, empty preview and no preview writes")
    }
    static func transactionsAndHistory() {
        let path = root(); defer { try? FileManager.default.removeItem(at: path) }
        let store = TodoStore.persistent(directory: path)
        let todo = store.create("Existing Todo")!; store.edit(todo) { $0.plannedMinutes = 180 }
        store.schedule(todo, start: date(10, 26), minutes: 30)
        let nativeID = store.blocks[0].id
        var first = event(); first.title = "  "; first.location = ""; first.notes = String(repeating: "private synthetic note\n", count: 1_000)
        var second = event("two"); second.title = first.title // same title/time, genuinely different identity
        let batch = try! store.importCalendarEvents([first, second], categories: [source.id: .study], now: date(10, 27), calendar: calendar)
        assert(batch.imported == 2 && store.blocks.count == 3 && store.items.count == 1 && store.actualEntries.isEmpty)
        let imported = store.blocks.filter { $0.importProvenance != nil }
        assert(imported.allSatisfy { $0.todoID == nil && !$0.trackActual && !$0.completed && $0.category == .study })
        assert(imported[0].title == "Untitled Event" && imported[0].notes == first.notes && imported[0].location.isEmpty)
        assert(store.item(todo)?.plannedMinutes == 180 && store.block(nativeID) != nil)
        let repeatBatch = try! store.importCalendarEvents([first, second], categories: [source.id: .health], calendar: calendar)
        assert(repeatBatch.imported == 0 && repeatBatch.alreadyImported == 2)
        var edited = imported[0]; edited.title = "Independent Tempo edit"; edited.start.addTimeInterval(900); edited.category = .health
        assert(store.saveBlock(edited, calendar: calendar))
        _ = try! store.importCalendarEvents([first], categories: [source.id: .personal], calendar: calendar)
        assert(store.block(edited.id)?.title == edited.title && store.block(edited.id)?.start == edited.start)
        let reloaded = TodoStore.persistent(directory: path)
        assert(reloaded.importDisposition(first, calendar: calendar) == .alreadyImported)
        let backup = try! reloaded.exportBackup(); let decoded = try! reloaded.validateBackup(backup)
        assert(decoded.importReceipts.count == 2)
        reloaded.deleteBlock(imported[0].id)
        assert(reloaded.importDisposition(first, calendar: calendar) == .deleted)
        let deletedResult = try! reloaded.importCalendarEvents([first], categories: [source.id: .personal], calendar: calendar)
        assert(deletedResult.imported == 0 && deletedResult.skipped == 1)
        let deletedBackup = try! reloaded.exportBackup()
        let afterDelete = TodoStore.persistent(directory: path)
        _ = try! afterDelete.restoreBackup(afterDelete.validateBackup(deletedBackup), confirmed: true)
        assert(afterDelete.importDisposition(first, calendar: calendar) == .deleted)
        let deliberate = try! afterDelete.importCalendarEvents([first], categories: [source.id: .personal], allowDeleted: [first.id], calendar: calendar)
        assert(deliberate.imported == 1 && afterDelete.blocks.count == 3)
        _ = try! afterDelete.restoreBackup(decoded, confirmed: true)
        assert(afterDelete.importDisposition(first, calendar: calendar) == .alreadyImported && afterDelete.blocks.count == 3)
        var changedID = first; changedID.itemID = "changed-after-account-sync"
        if case .review = afterDelete.importDisposition(changedID, calendar: calendar) {} else { assertionFailure("External identity alone must require review") }
        var differentCalendar = first; differentCalendar.calendarID = other.id
        assert(afterDelete.importDisposition(differentCalendar, calendar: calendar) == .ready)
        let collision = try! afterDelete.importCalendarEvents([differentCalendar], categories: [other.id: .class], calendar: calendar)
        assert(collision.imported == 1)
        // Decode an actual v0.5-shaped document, without provenance or receipts.
        var legacy = try! JSONSerialization.jsonObject(with: backup) as! [String: Any]
        legacy["schemaVersion"] = 1; legacy.removeValue(forKey: "importReceipts")
        var legacyBlocks = legacy["blocks"] as! [[String: Any]]
        for i in legacyBlocks.indices { legacyBlocks[i].removeValue(forKey: "importProvenance") }
        legacy["blocks"] = legacyBlocks
        var version2 = try! JSONSerialization.jsonObject(with: backup) as! [String: Any]
        version2["schemaVersion"] = 2
        let previousBackup = try! JSONSerialization.data(withJSONObject: version2)
        let previousDocument = try! afterDelete.validateBackup(previousBackup)
        assert(previousDocument.schemaVersion == 3 && previousDocument.importReceipts.count == 2)
        let old = try! JSONSerialization.data(withJSONObject: legacy)
        let migrated = try! afterDelete.validateBackup(old)
        assert(migrated.schemaVersion == 3 && migrated.importReceipts.isEmpty && migrated.blocks.count == 3 && migrated.todos.count == 1)
        _ = try! afterDelete.restoreBackup(migrated, confirmed: true)
        assert(TodoStore.persistent(directory: path).blocks.count == 3)
        let legacyPath = path.appendingPathComponent("v05-load")
        try! FileManager.default.createDirectory(at: legacyPath, withIntermediateDirectories: true)
        try! old.write(to: legacyPath.appendingPathComponent("records.json"))
        let legacyStore = TodoStore.persistent(directory: legacyPath)
        assert(!legacyStore.loadFailed && legacyStore.blocks.count == 3)
        assert(try! Data(contentsOf: legacyPath.appendingPathComponent("records.json")) == old)
        legacyStore.edit(todo) { $0.notes = "First v0.6 save" }
        let savedJSON = try! JSONSerialization.jsonObject(with: Data(contentsOf: legacyPath.appendingPathComponent("records.json"))) as! [String: Any]
        assert(savedJSON["schemaVersion"] as? Int == 3)
        print("PASS: atomic import mapping, independent edits, repeated import, durable receipts/deletion choice, relaunch, backup/restore, source collisions and v0.5 migration")
    }
    static func boundariesAndSharedData() {
        let path = root(); defer { try? FileManager.default.removeItem(at: path) }
        let store = TodoStore.persistent(directory: path)
        let start = date(10, 27, 0), end = calendar.date(byAdding: .day, value: 1, to: start)!
        let interval = try! CalendarImportRange.interval(from: start, through: start, calendar: calendar)
        var allDay = event("all-day", start: start); allDay.allDay = true; allDay.end = end
        var multiple = allDay; multiple.itemID = "multi-day"; multiple.externalID = "multi"; multiple.end = calendar.date(byAdding: .day, value: 3, to: start)!
        let cross = event("cross", start: start.addingTimeInterval(-1800), minutes: 60)
        assert(CalendarImportRange.overlaps(cross, interval))
        assert(!CalendarImportRange.overlaps(event("outside", start: end), interval))
        let daily = (0..<4).map { i -> CalendarImportEvent in
            var e = event("series", start: calendar.date(byAdding: .day, value: i, to: date(10, 27))!)
            e.recurring = true; e.occurrence = e.start; return e
        }
        let weekly = (0..<4).map { i -> CalendarImportEvent in
            var e = event("weekly", start: calendar.date(byAdding: .day, value: i*7, to: date(10, 27))!)
            e.recurring = true; e.occurrence = e.start; return e
        }
        var moved = daily[1]; moved.start.addTimeInterval(3600); moved.end.addTimeInterval(3600)
        var cancelled = daily[2]; cancelled.cancelled = true
        let first = try! store.importCalendarEvents([allDay, multiple, cross] + daily + weekly, categories: [source.id: .class], calendar: calendar)
        assert(first.imported == 11)
        let repeated = try! store.importCalendarEvents([moved, cancelled, daily[0], daily[3]] + weekly, categories: [source.id: .class], calendar: calendar)
        assert(repeated.imported == 0 && repeated.skipped == 1) // canceled occurrence skipped; original Tempo copy untouched
        var newMoved = moved; newMoved.itemID = "new-moved"; newMoved.externalID = "new-moved"; newMoved.occurrence = daily[1].start
        let movedImport = try! store.importCalendarEvents([newMoved], categories: [source.id: .health], calendar: calendar)
        assert(movedImport.imported == 1 && store.blocks.last?.start == newMoved.start)
        let dashboard = DashboardStore(ticking: false, demo: false, clock: { date(10, 27, 12) })
        dashboard.connect(to: store); dashboard.refresh()
        let sharedIDs = Set(store.blocks.filter { $0.start < end && $0.end > start }.map(\.id))
        assert(Set(dashboard.blocks.map(\.id)) == sharedIDs)
        dashboard.start(store.blocks.first { !$0.isAllDay }!)
        assert(dashboard.session == nil && store.activeSession == nil)
        dashboard.start(store.blocks.first { $0.isAllDay }!)
        assert(dashboard.session == nil && store.activeSession == nil)
        let time = TimeStore(); time.connect(to: store)
        let expected = store.blocks.reduce(0) { $0 + $1.scheduled(in: interval) }
        assert(time.analysis(in: interval).scheduled == expected && expected == 9000)
        assert(time.analysis(in: interval).actual == 0 && store.actualEntries.isEmpty && store.items.isEmpty)
        assert(store.blocks.filter(\.isAllDay).allSatisfy { $0.duration == 0 })
        let spring = try! CalendarImportRange.interval(from: date(3, 8), through: date(3, 8), calendar: calendar)
        let fall = try! CalendarImportRange.interval(from: date(11, 1), through: date(11, 1), calendar: calendar)
        assert(spring.duration == 23*3600 && fall.duration == 25*3600)
        do { _ = try CalendarImportRange.interval(from: date(1, 1), through: calendar.date(byAdding: .day, value: 367, to: date(1, 1))!, calendar: calendar); assertionFailure() } catch {}
        do { _ = try CalendarImportRange.interval(from: date(10, 28), through: date(10, 27), calendar: calendar); assertionFailure() } catch {}
        var uncertain = daily[0]; uncertain.occurrence = nil
        if case .invalid = store.importDisposition(uncertain, calendar: calendar) {} else { assertionFailure() }
        var floating = allDay; floating.itemID = "floating-series"; floating.externalID = "floating-series"; floating.recurring = true; floating.occurrence = floating.start; floating.occurrenceDay = "2026-10-27"
        var shifted = floating; shifted.occurrence = floating.start.addingTimeInterval(3*3600)
        assert(floating.id == shifted.id) // floating recurrence identity is a calendar date
        let floatingResult = try! store.importCalendarEvents([floating], categories: [source.id: .personal], calendar: calendar)
        assert(floatingResult.imported == 1)
        assert(store.importDisposition(shifted, calendar: calendar) == .alreadyImported)
        var invalid = event("bad-dates"); invalid.end = invalid.start
        assert(try! store.importCalendarEvents([invalid], categories: [source.id: .personal], calendar: calendar).skipped == 1)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let absolute = event("absolute-zone", start: date(10, 27))
        assert(absolute.block(category: .personal, importedAt: date(10, 27)).duration == 3600)
        assert(utc.component(.hour, from: absolute.start) != calendar.component(.hour, from: absolute.start) || utc.timeZone == calendar.timeZone)
        print("PASS: daily/weekly recurrence, moved/canceled occurrences, overlapping windows, cross-midnight/all-day semantics, DST, bounded ranges and shared Today/Time analytics")
    }
    static func changesAndFailure() async {
        let path = root(); defer { try? FileManager.default.removeItem(at: path) }
        let store = TodoStore.persistent(directory: path)
        let todo = store.create("Preserved edit")!; store.schedule(todo, start: date(10, 26), minutes: 30)
        let history = TimeEntry(title: "Existing Actual", start: date(10, 26), end: date(10, 26).addingTimeInterval(600), category: .personal)
        store.actualEntries = [history]
        let original = try! Data(contentsOf: path.appendingPathComponent("records.json"))
        let provider = SyntheticCalendarProvider(sources: [source], events: [event(), event("two")])
        let model = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await model.loadSources(); model.selectedSources = [source.id]; await model.preview(in: store)
        assert(model.rows.count == 2)
        let preserved = path.appendingPathExtension("preserved")
        try! FileManager.default.moveItem(at: path, to: preserved)
        try! Data("QA obstruction".utf8).write(to: path)
        await model.commit(in: store)
        assert(model.stage == .preview && model.error != nil && store.blocks.count == 1 && store.importReceipts.isEmpty)
        assert(try! Data(contentsOf: preserved.appendingPathComponent("records.json")) == original)
        try! FileManager.default.removeItem(at: path); try! FileManager.default.moveItem(at: preserved, to: path)
        store.edit(todo) { $0.notes = "Newer user edit during import review" }
        await model.commit(in: store)
        assert(model.result?.imported == 2 && store.blocks.count == 3 && store.item(todo)?.notes == "Newer user edit during import review")
        await model.commit(in: store); assert(store.blocks.count == 3)
        let reload = TodoStore.persistent(directory: path); assert(reload.importReceipts.count == 2 && reload.item(todo)?.notes == store.item(todo)?.notes)
        let changing = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await changing.loadSources(); changing.selectedSources = [source.id]
        var new = event("new"); await provider.setEvents([new]); await changing.preview(in: store)
        new.notes = "Changed externally after preview"; await provider.setEvents([new]); await changing.commit(in: store)
        assert(changing.result?.imported == 0 && changing.result?.skipped == 1 && store.blocks.count == 3)
        let deselect = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await deselect.loadSources(); deselect.selectedSources = [source.id]; await deselect.preview(in: store); deselect.selectedEvents = []
        await deselect.commit(in: store); assert(deselect.result?.deselected == 1 && deselect.result?.skipped == 0)
        let missing = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await missing.loadSources(); missing.selectedSources = [source.id]; await missing.preview(in: store)
        await provider.setSources([]); await missing.commit(in: store); assert(missing.error != nil && store.blocks.count == 3)
        await provider.setSources([source]); await provider.setReadFailure(true)
        await missing.preview(in: store); assert(missing.error != nil && store.blocks.count == 3)
        var conflict = event("conflict"); var conflict2 = conflict; conflict2.notes = "Different source snapshot"
        let conflicts = try! store.importCalendarEvents([conflict, conflict2], categories: [source.id: .personal], calendar: calendar)
        assert(conflicts.imported == 0 && conflicts.skipped == 2)
        conflict.cancelled = true
        assert(try! store.importCalendarEvents([conflict], categories: [source.id: .personal], calendar: calendar).imported == 0)
        let noCategory = try! store.importCalendarEvents([event("no-mapping")], categories: [:], calendar: calendar)
        assert(noCategory.imported == 0 && noCategory.skipped == 1)
        let gated = GatedImportProvider(source: source, event: event("gated"))
        let race = CalendarImportModel(provider: gated, calendar: calendar, now: date(10, 27))
        await race.loadSources(); race.selectedSources = [source.id]; await race.preview(in: store)
        await gated.setGate(true)
        let operation = Task { await race.commit(in: store) }
        await gated.waitForGate()
        store.edit(todo) { $0.title = "Newest title during provider await" }
        await gated.release(); await operation.value
        assert(race.result?.imported == 1 && store.item(todo)?.title == "Newest title during provider await")
        let cancelled = CalendarImportModel(provider: gated, calendar: calendar, now: date(10, 27))
        await gated.setGate(false); await cancelled.loadSources(); cancelled.selectedSources = [source.id]
        await gated.setGate(true)
        let previewTask = Task { await cancelled.preview(in: store) }
        await gated.waitForGate(); cancelled.cancel(); await gated.release(); await previewTask.value
        assert(cancelled.rows.isEmpty && !cancelled.busy)
        let capacity = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await provider.setReadFailure(false)
        await provider.setEvents((0..<5_001).map { event("capacity-\($0)") })
        await capacity.loadSources(); capacity.selectedSources = [source.id]; await capacity.preview(in: store)
        assert(capacity.error != nil && capacity.rows.isEmpty)
        let navigation = CalendarImportModel(provider: provider, calendar: calendar, now: date(10, 27))
        await provider.setEvents([event("navigation-overlap", start: date(10, 27, 0).addingTimeInterval(-1800))])
        await navigation.loadSources(); navigation.selectedSources = [source.id]; await navigation.preview(in: store)
        await navigation.commit(in: store)
        assert(navigation.result?.imported == 1 && navigation.result?.firstDate == date(10, 27, 0))
        print("PASS: import failure/retry without partial batches, no duplicate retry, newer edit preservation, changed/unavailable events, deselection counts and identity review")
    }
}


private actor GatedImportProvider: AppleCalendarProviding {
    let source: ImportCalendarSource
    let event: CalendarImportEvent
    var gate = false
    var blocked: CheckedContinuation<Void, Never>?
    var waiting: CheckedContinuation<Void, Never>?
    init(source: ImportCalendarSource, event: CalendarImportEvent) { self.source = source; self.event = event }
    func authorization() -> CalendarImportAccess { .authorized }
    func requestAccess() -> CalendarImportAccess { .authorized }
    func calendars() -> [ImportCalendarSource] { [source] }
    func events(calendarIDs: Set<String>, interval: DateInterval) async -> [CalendarImportEvent] {
        if gate {
            await withCheckedContinuation { continuation in
                blocked = continuation; waiting?.resume(); waiting = nil
            }
        }
        return [event]
    }
    func setGate(_ value: Bool) { gate = value }
    func waitForGate() async {
        if blocked != nil { return }
        await withCheckedContinuation { waiting = $0 }
    }
    func release() { blocked?.resume(); blocked = nil }
}

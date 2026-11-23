import Foundation

@MainActor enum CalendarTests {
    static func run() {
        let cal = CalendarQAFixture.calendar
        let fixture = CalendarQAFixture.make("Normal Week")
        let defaults = UserDefaults(suiteName: "tempo.calendar.tests")!
        defer { defaults.removePersistentDomain(forName: "tempo.calendar.tests") }
        let store = TodoStore(preferences: defaults, fixture: fixture)
        var clock = CalendarQAFixture.now
        let ui = CalendarStore(calendar: cal, clock: { clock })
        assert(ui.scope == .week)
        assert(store.linked("essay").count == 2 && store.scheduled("essay") == 180)
        assert(store.remainingAllocation("essay") == 120 && store.remainingAllocation("unscheduled") == nil)
        let before = store.blocks
        store.edit("essay") { $0.plannedMinutes = 420 }
        assert(store.blocks == before && store.remainingAllocation("essay") == 240)
        store.edit("essay") { $0.plannedMinutes = 300; $0.isCompleted = true }
        assert(store.blocks == before, "Completion does not mutate scheduling")
        ui.newBlock(); assert(store.blocks == before)
        ui.cancel(); assert(store.blocks == before && ui.editor == nil && ui.preview == nil)
        ui.newBlock(); ui.editor?.block.title = "Independent"
        let independentID = ui.editor!.id
        assert(ui.editor?.block.trackActual == false)
        assert(ui.confirm(in: store) && store.blocks.count == before.count + 1)
        assert(!ui.confirm(in: store), "Repeated confirmation cannot duplicate")
        assert(store.items.count == fixture.items.count, "Calendar cannot create a Todo")
        ui.inspect(store.block(independentID)!)
        ui.associate("essay", in: store); ui.saveExisting(in: store)
        assert(store.scheduled("essay") == 240 && store.block(independentID)!.trackActual)
        ui.editor?.block.category = .health; ui.saveExisting(in: store)
        assert(store.block(independentID)?.todoID == "essay")
        ui.editor?.block.trackActual = false; ui.editor?.block.trackingExplicit = true
        ui.associate("presentation", in: store); ui.saveExisting(in: store)
        assert(store.scheduled("essay") == 180 && store.scheduled("presentation") == 210)
        assert(store.block(independentID)?.trackActual == false)
        ui.associate(nil, in: store); ui.saveExisting(in: store)
        assert(store.block(independentID)?.todoID == nil && store.scheduled("presentation") == 150)
        var moved = store.block(independentID)!
        moved.start = moved.start.addingTimeInterval(900); moved.end = moved.end.addingTimeInterval(900)
        assert(store.saveBlock(moved, calendar: cal) && store.block(independentID) == moved)
        var invalid = moved; invalid.end = invalid.start
        assert(!store.saveBlock(invalid, calendar: cal) && store.block(independentID) == moved)
        ui.inspect(moved); ui.editor?.block.end = moved.start; ui.saveExisting(in: store)
        assert(store.block(independentID) == moved)
        ui.cancel(); assert(store.block(independentID) == moved)
        var resized = moved; resized.todoID = "essay"; resized.end = resized.start.addingTimeInterval(4 * 3600)
        assert(store.saveBlock(resized, calendar: cal))
        assert(store.scheduled("essay") == 420 && store.remainingAllocation("essay") == 0)
        store.deleteBlock(independentID)
        assert(store.item("essay")?.plannedMinutes == 300 && store.scheduled("essay") == 180)
        let start = cal.startOfDay(for: clock)
        let allDay = TimeBlock(id: "all-day-linked", title: "Conference", category: .class, start: start, end: cal.date(byAdding: .day, value: 3, to: start)!, todoID: "essay", allDay: true)
        assert(store.saveBlock(allDay, calendar: cal) && store.scheduled("essay") == 180)
        assert(allDay.duration == 0 && allDay.scheduled(in: ui.interval) == 0)
        let records = [TimeEntry(title: "Historical essay", start: start, end: start.addingTimeInterval(3600), category: .study, todoID: "essay", timeBlockID: "outline")]
        let history = TimeAnalysis(interval: ui.interval, entries: records, blocks: store.blocks, calendar: cal).actual
        store.select("essay", from: .list); store.deleteTodo("essay")
        assert(store.item("essay") == nil && store.linked("essay").isEmpty && store.selectedID == nil)
        assert(store.block("walk") != nil && store.block("studio") != nil)
        assert(TimeAnalysis(interval: ui.interval, entries: records, blocks: store.blocks, calendar: cal).actual == history)
        ui.reference = cal.date(byAdding: .month, value: -2, to: clock)!
        let reference = ui.reference
        ui.scope = .month; assert(ui.reference == reference)
        ui.navigate(1); assert(cal.component(.month, from: ui.reference) == 9)
        ui.scope = .day; ui.navigate(-1); assert(cal.component(.day, from: ui.reference) == 13)
        clock = clock.addingTimeInterval(3600); ui.today(); assert(ui.reference == clock)
        inspectorText(cal)
        dayWorkspace(cal)
        geometry(cal)
        print("PASS: Calendar shared scheduling, draft confirmation/cancellation, association, tracking defaults, valid autosave, deletion, independent history, all-day semantics, navigation, overlap geometry and DST")
    }
    private static func inspectorText(_ cal: Calendar) {
        let defaults = UserDefaults(suiteName: "tempo.calendar.inspector.tests")!
        defer { defaults.removePersistentDomain(forName: "tempo.calendar.inspector.tests") }
        let store = TodoStore(preferences: defaults, fixture: CalendarQAFixture.make("Cross-midnight"))
        let ui = CalendarStore(calendar: cal, clock: { CalendarQAFixture.now })
        ui.scope = .day
        let notes = "First line\n\nBring the outline.\n最后一行 — café"
        for id in ["writing", "conference", "midnight"] {
            let original = store.block(id)!
            let otherBlocks = store.blocks.filter { $0.id != id }
            let items = store.items
            let scheduled = store.scheduled("essay")
            ui.inspect(original)
            ui.editor?.block.location = "Library · Room 2"
            ui.editor?.block.notes = notes
            assert(store.block(id) == original, "Text remains pending until editing completes")
            ui.saveExisting(in: store)
            let saved = store.block(id)!
            assert(saved.location == "Library · Room 2" && saved.notes == notes)
            var expected = original; expected.location = saved.location; expected.notes = notes
            assert(saved == expected, "Text editing changes no scheduling, association or tracking fields")
            assert(store.blocks.filter { $0.id != id } == otherBlocks && store.items == items)
            assert(store.scheduled("essay") == scheduled && saved.duration == original.duration)
            ui.cancel(); ui.inspect(store.block(id)!)
            assert(ui.editor?.block.notes == notes && ui.editor?.block.location == saved.location)
            ui.editor?.block.notes = "Uncommitted replacement"
            assert(ui.escape(in: store) && ui.editor?.block.notes == notes)
        }
        let before = store.blocks
        ui.newBlock(); ui.editor?.block.title = "Draft with details"
        ui.editor?.block.location = "Studio"; ui.editor?.block.notes = notes
        ui.saveExisting(in: store)
        assert(store.blocks == before)
        ui.cancel(); assert(store.blocks == before)
        ui.newBlock(); ui.editor?.block.title = "Confirmed with details"
        ui.editor?.block.location = "Studio"; ui.editor?.block.notes = notes
        let id = ui.editor!.id
        assert(ui.confirm(in: store) && store.block(id)?.notes == notes && store.block(id)?.location == "Studio")
        assert(ui.selectedID == id && !ui.confirm(in: store))
        // Native dismissal is distinct from Escape: save valid edits, retain invalid ones,
        // and never turn a dismissed creation draft into a stored event.
        ui.scope = .week
        ui.inspect(store.block(id)!)
        ui.editor?.block.title = "Renamed on dismissal"
        assert(ui.dismissInspector(in: store) && ui.editor == nil)
        assert(store.block(id)?.title == "Renamed on dismissal")
        ui.inspect(store.block(id)!)
        ui.editor?.block.title = "   "
        assert(!ui.dismissInspector(in: store) && ui.editor != nil)
        assert(store.block(id)?.title == "Renamed on dismissal")
        assert(ui.escape(in: store) && ui.editor?.block.title == "Renamed on dismissal")
        ui.editor?.block.end = ui.editor!.block.start.addingTimeInterval(-60)
        assert(!ui.dismissInspector(in: store) && ui.editor != nil)
        ui.editor?.block.end = ui.editor!.block.start.addingTimeInterval(1800)
        assert(ui.dismissInspector(in: store) && store.block(id)?.duration == 1800)
        let count = store.blocks.count
        ui.newBlock(); ui.editor?.block.title = "Dismissed popover draft"
        let draftID = ui.editor!.id
        assert(ui.dismissInspector(in: store) && store.blocks.count == count && store.block(draftID) == nil)
        print("PASS: native Inspector dismissal saves valid edits, retains invalid title/time, supports Escape recovery and discards drafts")
        print("PASS: Inspector text autosave, exact multiline preservation, isolated draft cancel/confirm, stable IDs and unchanged scheduling for timed/all-day/cross-midnight records")
    }
    private static func dayWorkspace(_ cal: Calendar) {
        let defaults = UserDefaults(suiteName: "tempo.calendar.day.tests")!
        defer { defaults.removePersistentDomain(forName: "tempo.calendar.day.tests") }
        let store = TodoStore(preferences: defaults, fixture: CalendarQAFixture.make("Normal Week"))
        let ui = CalendarStore(calendar: cal, clock: { CalendarQAFixture.now })
        assert(!ui.usesContextPanel)
        ui.scope = .month; assert(!ui.usesContextPanel)
        ui.scope = .day; assert(ui.usesContextPanel && ui.selectedID == nil)
        let initial = ui.reference
        ui.browseMonth(3)
        assert(ui.reference == initial && cal.component(.year, from: ui.miniMonth) == 2027)
        let historical = cal.date(from: DateComponents(year: 2025, month: 12, day: 31))!
        ui.selectDay(historical, in: store)
        assert(ui.reference == historical && !cal.isDate(ui.reference, inSameDayAs: ui.now))
        ui.navigate(1, in: store)
        assert(cal.component(.year, from: ui.reference) == 2026 && cal.component(.month, from: ui.miniMonth) == 1)
        ui.today(in: store); assert(ui.reference == ui.now && cal.isDate(ui.miniMonth, equalTo: ui.now, toGranularity: .month))
        let before = store.blocks
        let writing = store.block("writing")!
        ui.inspect(writing); assert(ui.selectedID == writing.id)
        ui.deselect(in: store); assert(ui.editor == nil && store.blocks == before)
        ui.newBlock(); ui.editor?.block.title = "Day draft"
        ui.associate("essay", in: store)
        let id = ui.editor!.id
        assert(store.blocks == before && ui.selectedID == nil)
        assert(ui.confirm(in: store) && ui.selectedID == id && ui.editor?.isNew == false)
        assert(!ui.confirm(in: store) && store.blocks.count == before.count + 1)
        ui.editor?.block.title = "Updated"; ui.saveExisting(in: store)
        assert(store.block(id)?.title == "Updated" && ui.selectedID == id)
        ui.editor?.block.end = ui.editor!.block.start
        ui.saveExisting(in: store); assert(store.block(id)!.duration > 0)
        assert(ui.escape(in: store) && ui.editor?.block == store.block(id))
        let allocation = store.scheduled("essay")
        var resized = store.block(id)!; resized.end = resized.end.addingTimeInterval(3600)
        ui.commitGesture(resized, in: store)
        assert(ui.selectedID == id && ui.editor?.block == resized && store.scheduled("essay") == allocation + 60)
        ui.escape(in: store); assert(ui.editor == nil)
        ui.newBlock(); ui.editor?.block.title = "Cancel me"; ui.escape(in: store)
        assert(store.blocks.count == before.count + 1 && ui.preview == nil)
        ui.newBlock(); ui.selectDay(historical, in: store)
        assert(ui.editor == nil && ui.preview == nil && store.blocks.count == before.count + 1)
        ui.inspect(writing); ui.editor?.block.title = "Saved on navigation"
        ui.navigate(1, in: store)
        assert(ui.editor == nil && store.block(writing.id)?.title == "Saved on navigation")
        let allDay = store.blocks.first { $0.isAllDay }!
        ui.inspect(allDay); assert(ui.selectedID == allDay.id && ui.editor!.block.duration == 0)
        for width in [CGFloat(870), 1010, 1220] {
            let empty = CalendarDayLayout.widths(available: width)
            ui.inspect(writing)
            let selected = CalendarDayLayout.widths(available: width)
            assert(empty.canvas == selected.canvas && empty.context == selected.context)
            assert(selected.canvas >= 500 && selected.context >= 330)
            assert(abs(selected.canvas + selected.context + CalendarDayLayout.gap - width) < 0.01)
        }
        print("PASS: Day context presentation, fixed split, mini-month navigation, retained confirmed selection, escape rollback, selected resize synchronization and navigation draft disposal")
    }
    private static func geometry(_ cal: Calendar) {
        let fixture = CalendarQAFixture.make("Overlaps")
        let date = CalendarQAFixture.now
        let segments = CalendarLayout.segments(fixture.blocks, on: date, calendar: cal)
        assert(segments.filter { $0.lanes == 3 }.count == 3)
        assert(Set(segments.filter { $0.lanes == 3 }.map(\.lane)).count == 3)
        for a in segments { for b in segments where a.id != b.id && a.start < b.end && a.end > b.start { assert(a.lane != b.lane) } }
        let linked = segments.first { $0.id == "writing" }!
        assert(linked.height(hourHeight: 46) == 46)
        let overlapTotal = fixture.blocks.reduce(0) { $0 + $1.scheduled(in: CalendarLayout.day(date, calendar: cal)) }
        assert(overlapTotal == 6.5 * 3600, "Overlaps sum separately")
        let move = CalendarLayout.adjusted(linked.block, seconds: 1000, days: 1, edge: 0, calendar: cal)
        assert(move.id == linked.id && move.todoID == linked.block.todoID && move.duration == linked.block.duration)
        assert(move.start == cal.date(byAdding: .day, value: 1, to: linked.start)!.addingTimeInterval(900))
        let longer = CalendarLayout.adjusted(linked.block, seconds: 3600, days: 0, edge: 1, calendar: cal)
        assert(longer.duration == 7200 && longer.id == linked.id)
        let minimum = CalendarLayout.adjusted(linked.block, seconds: -7200, days: 0, edge: 1, calendar: cal)
        assert(minimum.duration == 900)
        let midnight = CalendarQAFixture.make("Cross-midnight").blocks.first { $0.id == "midnight" }!
        let day = CalendarLayout.day(date, calendar: cal)
        let next = CalendarLayout.day(day.end, calendar: cal)
        assert(midnight.scheduled(in: day) == 3600 && midnight.scheduled(in: next) == 7200)
        assert(CalendarLayout.segments([midnight], on: day.start, calendar: cal)[0].id == CalendarLayout.segments([midnight], on: next.start, calendar: cal)[0].id)
        for (month, date, hours) in [(3, 8, 23), (11, 1, 25)] {
            let start = cal.date(from: DateComponents(year: 2026, month: month, day: date))!
            let end = cal.date(byAdding: .day, value: 1, to: start)!
            let timed = TimeBlock(id: "dst", title: "Clock change", category: .personal, start: start, end: end)
            assert(timed.duration == Double(hours) * 3600)
            assert(CalendarLayout.segments([timed], on: start, calendar: cal)[0].height(hourHeight: 46) == Double(hours) * 46)
            assert(CalendarLayout.date(at: Double(hours) * 46, on: start, hourHeight: 46, calendar: cal) == end)
            let all = TimeBlock(id: "dst-all", title: "All day", category: .class, start: start, end: end, allDay: true)
            assert(all.isValid(calendar: cal) && all.duration == 0)
        }
        let month = CalendarLayout.monthDates(date, calendar: cal)
        assert(month.count % 7 == 0 && Set(month).count == month.count)
        let events = CalendarLayout.events(CalendarQAFixture.make("Month").blocks, on: date, calendar: cal)
        assert(events.first?.isAllDay == true && events.count == 10)
        assert(Array(events.dropFirst()).map(\.start) == Array(events.dropFirst()).map(\.start).sorted())
    }
}

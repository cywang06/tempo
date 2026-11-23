import Foundation

struct CalendarQAFixture {
    let reference: Date
    let items: [TodoItem]
    let blocks: [TimeBlock]
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!; cal.firstWeekday = 1
        return cal
    }
    static var now: Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 10, minute: 15))! }
    static func make(_ scenario: String) -> CalendarQAFixture {
        let cal = calendar
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))! }
        let items = [TodoItem(id: "essay", title: "Finish History Essay", category: .study, plannedMinutes: 300, urgency: 0.7, importance: 0.85),
                     TodoItem(id: "presentation", title: "Prepare seminar", category: .class, plannedMinutes: 240, urgency: 0.3, importance: 0.7),
                     TodoItem(id: "unscheduled", title: "Read the new chapter", category: .study, urgency: 0.45, importance: 0.3)]
        func timed(_ id: String, _ title: String, _ day: Int, _ hour: Int, _ minutes: Double, _ category: Category, _ todo: String? = nil) -> TimeBlock {
            TimeBlock(id: id, title: title, category: category, start: date(day, hour), end: date(day, hour).addingTimeInterval(minutes * 60), todoID: todo, trackActual: todo != nil)
        }
        var blocks = [timed("outline", "Essay · outline", 12, 9, 120, .study, "essay"),
                      timed("writing", "Essay · writing", 14, 11, 60, .study, "essay"),
                      timed("class", "Design seminar", 13, 10, 90, .class),
                      timed("walk", "Walk by the lake", 14, 8, 60, .health),
                      timed("lunch", "Lunch with Maya", 15, 12, 60, .personal),
                      timed("studio", "Studio time", 16, 14, 150, .class, "presentation"),
                      TimeBlock(id: "conference", title: "Design week", category: .class, start: date(13), end: date(16), allDay: true)]
        if scenario == "Overlaps" {
            blocks += [timed("overlap-a", "Project review", 14, 10, 150, .personal), timed("overlap-b", "Study group", 14, 11, 120, .study)]
        }
        if scenario == "Cross-midnight" {
            blocks.append(TimeBlock(id: "midnight", title: "Late-night reading", category: .study, start: date(14, 23), end: date(15, 2), todoID: "essay", trackActual: true))
        }
        if scenario == "Month" {
            for i in 0..<7 { blocks.append(timed("month-\(i)", ["Coffee with Alex", "Library visit", "Reading circle", "Lunch", "Project review", "Gym", "Evening walk"][i], 14, 9 + i, 60, Category.allCases[i % 4])) }
        }
        if scenario == "Empty" { blocks = [] }
        if scenario == "Todo scheduling" { blocks.removeAll { $0.todoID == "essay" } }
        return CalendarQAFixture(reference: now, items: items, blocks: blocks)
    }
}

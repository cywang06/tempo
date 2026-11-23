import Foundation

enum DemoDay {
    static let calendar = Calendar.current
    static let day = calendar.startOfDay(for: Date())
    static func at(_ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: second, of: day)!
    }
    static let initialNow = at(15, 24, 37)
    static let start = at(9)
    static let end = at(21)
    static func blocks() -> [TimeBlock] {
        [TimeBlock(id: "lecture", title: "CS Lecture", category: .class, start: at(9), end: at(10, 15), completed: true, actualSeconds: 4500),
         TimeBlock(id: "lunch", title: "Lunch", category: .personal, start: at(12), end: at(12, 45), completed: true, actualSeconds: 2700),
         TimeBlock(id: "deep-work", title: "Deep Work", category: .study, start: at(14), end: at(16)),
         TimeBlock(id: "gym", title: "Gym", category: .health, start: at(17, 30), end: at(18, 30)),
         TimeBlock(id: "dinner", title: "Dinner", category: .personal, start: at(19, 30), end: at(20, 30))]
    }
}

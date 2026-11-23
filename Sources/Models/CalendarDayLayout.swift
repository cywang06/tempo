import Foundation

// Selection is intentionally absent: inspecting an event never changes canvas geometry.
enum CalendarDayLayout {
    static let gap: CGFloat = 20
    static func widths(available: CGFloat) -> (canvas: CGFloat, context: CGFloat) {
        let usable = max(0, available - gap)
        let context = min(440, max(330, usable * 0.4))
        return (max(0, usable - context), context)
    }
}

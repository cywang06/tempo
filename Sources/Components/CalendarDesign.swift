import SwiftUI

/// Scheduling roles derived from the approved Today typography and product palette.
/// Event geometry remains owned by CalendarLayout, never by visual styling.
enum CalendarDesign {
    static let title = TodayDesign.title
    static let heading = TodayDesign.heading
    static let body = TodayDesign.body
    static let metadata = TodayDesign.supporting
    static let event = Font.system(size: 12, weight: .medium, design: .serif)
    static let compact = Font.system(size: 11, design: .serif)
    static let radius: CGFloat = 12
    static let selectedText = Color.adaptive(light: 0xFFFFFF, dark: 0x1D2B23)
}

/// Workspace sits quietly under events; floating editors have stronger, purposeful depth.
struct CalendarSurface: ViewModifier {
    var floating = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: CalendarDesign.radius)
        content.background {
            ZStack {
                if reduceTransparency || contrast == .increased {
                    shape.fill(Palette.surface)
                } else {
                    shape.fill(.regularMaterial)
                        .overlay(shape.fill(Palette.surface.opacity(floating ? 0.94 : 0.86)))
                }
            }.shadow(color: .black.opacity(floating ? 0.14 : 0.035), radius: floating ? 18 : 8, x: 0, y: floating ? 7 : 2)
        }
        .overlay(shape.strokeBorder(contrast == .increased ? Palette.muted : Palette.line, lineWidth: 1))
    }
}

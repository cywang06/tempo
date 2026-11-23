import SwiftUI

/// Today-only roles; shared product colors and other pages retain their existing treatment.
enum TodayDesign {
    static let inset: CGFloat = 24
    static let gap: CGFloat = 24
    static let radius: CGFloat = 16
    static let title = Font.system(size: 32, weight: .medium, design: .serif)
    static let heading = Font.system(size: 20, weight: .medium, design: .serif)
    static let body = Font.system(size: 14, design: .serif)
    static let supporting = Font.system(size: 12, design: .serif)
    static let elapsed = Font.system(size: 54, weight: .regular, design: .serif)
    static let warning = Color.adaptive(light: 0x845623, dark: 0xE9C28A)
}

struct TodaySurface: ViewModifier {
    var emphasized = false
    var paused = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.background {
            let shape = RoundedRectangle(cornerRadius: TodayDesign.radius)
            if reduceTransparency || contrast == .increased {
                shape.fill(Palette.surface)
            } else {
                shape.fill(.regularMaterial)
                    .overlay(shape.fill(Palette.surface.opacity(0.88)))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: TodayDesign.radius)
            .strokeBorder(contrast == .increased ? Palette.muted : (emphasized ? Palette.accent.opacity(0.34) : paused ? Palette.accent.opacity(0.18) : Palette.line), lineWidth: 1))
        .shadow(color: .black.opacity(emphasized ? 0.085 : paused ? 0.055 : 0.035), radius: emphasized ? 17 : paused ? 11 : 8, x: 0, y: emphasized ? 6 : paused ? 4 : 2)
    }
}

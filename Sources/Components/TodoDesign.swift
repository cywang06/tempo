import SwiftUI

extension TodoItem {
    // Continuous temperature; these are interpolation anchors, not priority buckets.
    private var priorityRGB: (Double, Double, Double) {
        let stops: [(Double, Double, Double)] = [
            (33 / 255, 108 / 255, 82 / 255),   // pine green #216C52
            (73 / 255, 112 / 255, 57 / 255),  // green olive #497039
            (140 / 255, 107 / 255, 23 / 255), // ochre amber #8C6B17
            (172 / 255, 77 / 255, 34 / 255),  // burnt orange #AC4D22
            (173 / 255, 48 / 255, 60 / 255)   // warm red #AD303C
        ]
        let value = min(1, max(0, attention)) * Double(stops.count - 1)
        let index = min(stops.count - 2, Int(value)), blend = value - Double(index)
        let a = stops[index], b = stops[index + 1]
        return (a.0 + (b.0 - a.0) * blend, a.1 + (b.1 - a.1) * blend, a.2 + (b.2 - a.2) * blend)
    }
    var priorityColor: Color {
        let rgb = priorityRGB
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
    var priorityTitleColor: Color {
        let rgb = priorityRGB
        // Keep list text dark while carrying the same temperature as the landscape.
        return Color(red: 0.5 * rgb.0 + 0.5 * 41 / 255,
                     green: 0.5 * rgb.1 + 0.5 * 58 / 255,
                     blue: 0.5 * rgb.2 + 0.5 * 50 / 255)
    }
}

struct TodoAnchorKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, latest in latest }) }
}
extension View {
    func todoAnchor(_ key: String) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: TodoAnchorKey.self, value: [key: geo.frame(in: .named("todoWorkspace"))])
        })
    }
}

struct PlannedTimeControl: View {
    @Binding var minutes: Double?
    @FocusState private var focused: Bool
    private var value: Double { minutes ?? 15 }
    private func update(_ raw: Double) { minutes = min(480, max(15, (raw / 15).rounded() * 15)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Planned Time").font(.system(size: 12, weight: .medium))
                Spacer()
                Text(minutes.map { TimeText.duration($0 * 60) } ?? "Not set").font(.system(size: 21, weight: .medium, design: .rounded)).monospacedDigit()
            }
            track.frame(height: 24).focusable().focused($focused)
                .onKeyPress(.leftArrow) { update(value - 15); return .handled }
                .onKeyPress(.rightArrow) { update(value + 15); return .handled }
                .accessibilityElement(children: .ignore).accessibilityLabel("Planned Time")
                .accessibilityValue(minutes.map { TimeText.duration($0 * 60) } ?? "Not set")
                .accessibilityAdjustableAction { direction in update(value + (direction == .increment ? 15 : -15)) }
            HStack { Text("15m"); Spacer(); Text("8h") }.font(.system(size: 9)).foregroundStyle(Palette.muted)
            HStack {
                ForEach([30.0, 60, 120, 240], id: \.self) { duration in
                    Button(TimeText.duration(duration * 60)) { minutes = duration }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.accent).padding(.trailing, 9)
                }
                Spacer()
                if minutes != nil { Button("Clear") { minutes = nil }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(Palette.muted) }
            }
        }
    }
    private var track: some View {
            GeometryReader { geo in
                let width = max(1, geo.size.width - 14)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line).frame(height: 5)
                    Capsule().fill(Palette.accent.opacity(0.32)).frame(width: max(5, (value - 15) / 465 * width + 7), height: 5)
                    ForEach([15.0, 30, 60, 120, 240, 480], id: \.self) { tick in
                        Rectangle().fill(Palette.muted.opacity(0.5)).frame(width: 1, height: tick == 120 || tick == 240 ? 12 : 8).offset(x: 7 + (tick - 15) / 465 * width)
                    }
                    Circle().fill(Palette.background).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Palette.accent, lineWidth: focused ? 2 : 1.5))
                        .offset(x: (value - 15) / 465 * width)
                }.frame(height: 24).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { update(15 + Double(($0.location.x - 7) / width) * 465); focused = true })
            }
    }
}

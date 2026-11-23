import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var store: DashboardStore
    private let items = [("Today", "sun.max"), ("Calendar", "calendar"), ("Todo", "checkmark.circle"), ("Time", "chart.bar.xaxis")]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "circle.lefthalf.filled").font(.system(size: 21, weight: .medium))
                Text("tempo").font(.system(size: 21, weight: .semibold, design: store.navigation == "Today" ? .serif : .rounded)).tracking(-1)
            }.foregroundStyle(Palette.ink).padding(.horizontal, 17).padding(.top, 28).padding(.bottom, 38)
            ForEach(items, id: \.0) { title, symbol in
                Button { store.navigation = title } label: {
                    HStack(spacing: 9) {
                        Image(systemName: symbol).font(.system(size: 16)).frame(width: 20)
                        Text(title).font(.system(size: 13, weight: store.navigation == title ? .semibold : .regular, design: store.navigation == "Today" ? .serif : .default)).lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                        Spacer(minLength: 0)
                        if store.navigation == title { Circle().fill(Palette.accent).frame(width: 5, height: 5) }
                    }.foregroundStyle(store.navigation == title ? Palette.ink : Palette.muted)
                        .padding(.horizontal, 10).frame(height: 40)
                        .background(store.navigation == title ? (store.navigation == "Today" ? Palette.surface.opacity(0.85) : Color.white.opacity(0.38)) : .clear, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).modifier(HoverSurface()).padding(.horizontal, 12).padding(.bottom, 5)
            }
            Spacer()
            Button { store.navigation = "Settings" } label: {
                Label("Settings", systemImage: "gearshape").font(.system(size: 13, design: store.navigation == "Today" ? .serif : .default)).foregroundStyle(Palette.muted).padding(22)
            }.buttonStyle(.plain)
        }.frame(width: 146)
            .modifier(SidebarSurface(integrated: store.navigation == "Today"))
    }
}

private struct SidebarSurface: ViewModifier {
    let integrated: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if integrated {
            content.padding(.horizontal, 12).padding(.top, 16)
                .background {
                    if reduceTransparency || contrast == .increased { Palette.sidebar }
                    else { Rectangle().fill(.regularMaterial).overlay(Palette.sidebar.opacity(0.8)) }
                }
                .overlay(alignment: .trailing) { Rectangle().fill(contrast == .increased ? Palette.muted : Palette.line).frame(width: 1) }
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.65), lineWidth: 0.5))
                .shadow(color: Palette.ink.opacity(0.075), radius: 18, x: 0, y: 5).padding(16)
        }
    }
}

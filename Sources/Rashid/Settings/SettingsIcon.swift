import SwiftUI

/// The picture of a page in the sidebar.
struct SettingsIcon: View {
    var page: SettingsPage

    private static let side: CGFloat = 22

    var body: some View {
        content
            .frame(width: Self.side, height: Self.side)
            .background(ground)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.18), radius: 0.5, y: 0.5)
            .accessibilityHidden(true)
    }

    private func gradient(_ top: OKLCH, _ bottom: OKLCH) -> AnyShapeStyle {
        AnyShapeStyle(LinearGradient(colors: [top.color, bottom.color], startPoint: .top, endPoint: .bottom))
    }

    private var ground: some View {
        let style = switch page {
        case .interface: gradient(OKLCH(0.68, 0.12, 245), OKLCH(0.50, 0.14, 262))
        case .themes: AnyShapeStyle(AngularGradient(colors: [30, 85, 150, 215, 265, 325, 390].map { OKLCH(0.72, 0.15, $0).color }, center: .center))
        case .terminal, .colors, .cursor: gradient(OKLCH(0.34, 0.02, 215), OKLCH(0.20, 0.02, 230))
        case .shortcuts: gradient(OKLCH(0.62, 0.012, 250), OKLCH(0.42, 0.014, 250))
        case .notifications: gradient(OKLCH(0.74, 0.17, 45), OKLCH(0.60, 0.21, 28))
        case .general: gradient(OKLCH(0.76, 0.01, 240), OKLCH(0.55, 0.014, 240))
        }
        return Rectangle().fill(style)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: symbol("gearshape.fill", 13)
        case .shortcuts: symbol("command", 12)
        case .notifications: symbol("bell.fill", 11.5)
        case .interface: windowPicture
        case .themes:
            Circle().fill(.white).frame(width: 10, height: 10)
                .overlay(Circle().trim(from: 0, to: 0.5).fill(OKLCH(0.25, 0.02, 250).color).rotationEffect(.degrees(-45)).padding(1.5))
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
        case .terminal, .colors, .cursor:
            Path { path in
                path.move(to: CGPoint(x: 5.5, y: 7))
                path.addLine(to: CGPoint(x: 9.5, y: 11))
                path.addLine(to: CGPoint(x: 5.5, y: 15))
                path.move(to: CGPoint(x: 11.5, y: 15.5))
                path.addLine(to: CGPoint(x: 16.5, y: 15.5))
            }
            .stroke(OKLCH(0.86, 0.13, 190).color, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        }
    }

    private func symbol(_ name: String, _ size: CGFloat) -> some View {
        Image(systemName: name).font(.system(size: size, weight: .medium)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
    }

    /// A small window with two panes.
    private var windowPicture: some View {
        VStack(spacing: 1.5) {
            HStack(spacing: 1.2) {
                ForEach([25.0, 85, 145], id: \.self) { Circle().fill(OKLCH(0.74, 0.16, $0).color).frame(width: 2, height: 2) }
                Spacer(minLength: 0)
            }
            HStack(spacing: 1.2) {
                RoundedRectangle(cornerRadius: 1).fill(OKLCH(0.62, 0.10, 250).color)
                RoundedRectangle(cornerRadius: 1).fill(OKLCH(0.80, 0.05, 250).color)
            }
        }
        .padding(1.8)
        .frame(width: 15, height: 12.5)
        .background(.white, in: .rect(cornerRadius: 2.5))
        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

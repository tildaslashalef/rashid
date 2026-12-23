import AppKit
import SwiftUI

/// The blurred desktop behind the window.
struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A bright hairline that catches light at two corners.
struct Rim: View {
    var radius: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(contrast == .increased ? AnyShapeStyle(theme.text) : AnyShapeStyle(LinearGradient(
                stops: [.init(color: theme.rimBright, location: 0), .init(color: theme.rimFaint, location: 0.32),
                        .init(color: theme.rimFaint, location: 0.68), .init(color: theme.rimBright, location: 1)],
                startPoint: .topLeading, endPoint: .bottomTrailing)), lineWidth: 1)
            .allowsHitTesting(false)
    }
}

/// A panel that floats over the terminal.
struct FloatingGlass: ViewModifier {
    var radius: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if reduceTransparency {
                content.background(theme.solidPanel, in: shape)
            } else {
                content.background(theme.panel(clear: Settings.shared.transparency), in: shape).glassEffect(.regular, in: shape)
            }
        }
        .clipShape(shape)
        .overlay(Rim(radius: radius))
        .overlay(shape.stroke(theme.edge, lineWidth: 0.5).allowsHitTesting(false))
        .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.2), radius: 22, y: 12)
    }
}

extension View {
    func floatingGlass(radius: CGFloat) -> some View { modifier(FloatingGlass(radius: radius)) }
}

struct Keycap: View {
    var text: String
    var color: Color?
    @Environment(\.theme) private var theme

    init(_ text: String, color: Color? = nil) { (self.text, self.color) = (text, color) }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .tracking(0.7)
            .foregroundStyle(color ?? theme.muted)
            .padding(.leading, 6).padding(.trailing, 5)
            .frame(height: 18)
            .background(theme.hover, in: .rect(cornerRadius: 5))
            .fixedSize()
    }
}

// MARK: Tooltips

/// The tooltip of a window: what a button does and its shortcut.
@Observable
final class Tips {
    struct Tip: Equatable { var title: String; var shortcut: String?; var anchor: CGRect }
    private(set) var shown: Tip?
    @ObservationIgnored private var pending: DispatchWorkItem?
    @ObservationIgnored private var hiddenAt = Date.distantPast

    /// After a pause, or at once when another tip was just showing.
    func show(_ tip: Tip) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.shown = tip }
        pending = work
        let isMoving = shown != nil || hiddenAt.timeIntervalSinceNow > -0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + (isMoving ? 0 : 0.45), execute: work)
    }

    func hide() {
        pending?.cancel()
        pending = nil
        if shown != nil { shown = nil; hiddenAt = .now }
    }
}

struct TipLayer: View {
    var tips: Tips
    @Environment(\.theme) private var theme
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { space in
            if let tip = tips.shown {
                HStack(spacing: 8) {
                    Text(tip.title).font(.system(size: 12)).foregroundStyle(theme.text)
                    if let shortcut = tip.shortcut { Keycap(shortcut) }
                }
                .padding(.leading, 10)
                .padding(.trailing, tip.shortcut == nil ? 10 : 6)
                .frame(height: 28)
                .fixedSize()
                .floatingGlass(radius: 9)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: min(max(8, tip.anchor.midX - size.width / 2), space.size.width - size.width - 8), y: tip.anchor.maxY + 7)
                .opacity(size == .zero ? 0 : 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An icon with a tooltip. Everything it does is an action, so its shortcut
/// is always known.
struct IconButton<Icon: View>: View {
    var action: Action
    var title: String?
    var isOn = false
    var isAvailable = true
    var showsShortcut = true
    var size: CGFloat = 26
    var perform: () -> Void
    @ViewBuilder var icon: (Bool) -> Icon

    @Environment(\.theme) private var theme
    @Environment(Tips.self) private var tips
    @State private var isHovered = false
    @State private var frame = CGRect.zero

    var body: some View {
        Button {
            tips.hide()
            if isAvailable { perform() }
        } label: {
            icon(isHovered && isAvailable)
                .frame(width: 16, height: 16)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(IconStyle(isOn: isOn, isHovered: isHovered && isAvailable))
        .opacity(isAvailable ? 1 : 0.35)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("window")) } action: { frame = $0 }
        .onHover { inside in
            isHovered = inside
            if inside { tips.show(.init(title: title ?? action.title, shortcut: isAvailable && showsShortcut ? action.shortcut?.label : nil, anchor: frame)) } else { tips.hide() }
        }
        .accessibilityLabel(title ?? action.title)
    }
}

private struct IconStyle: ButtonStyle {
    var isOn: Bool
    var isHovered: Bool
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? theme.accent : isHovered ? theme.text : theme.muted)
            .background(isOn ? theme.mark : configuration.isPressed ? theme.press : isHovered ? theme.hover : .clear, in: .circle)
    }
}

/// Line icons on a 16 by 16 grid.
struct LineIcon: View {
    var path: (inout Path) -> Void
    /// Fills in while the pointer is over the button.
    var fill: ((inout Path) -> Void)?
    var isFilled = false

    var body: some View {
        ZStack {
            if let fill { Path { fill(&$0) }.fill().opacity(isFilled ? 0.45 : 0) }
            Path { path(&$0) }.stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 16, height: 16)
    }

    private static func box(_ path: inout Path) { path.addRoundedRect(in: CGRect(x: 2, y: 3, width: 12, height: 10), cornerSize: CGSize(width: 2, height: 2)) }
    private static func lines(_ path: inout Path, _ lines: [[CGFloat]]) {
        for line in lines {
            path.move(to: CGPoint(x: line[0], y: line[1]))
            for i in stride(from: 2, to: line.count, by: 2) { path.addLine(to: CGPoint(x: line[i], y: line[i + 1])) }
        }
    }

    static func splitRight(_ filled: Bool) -> LineIcon {
        LineIcon(path: { box(&$0); lines(&$0, [[8, 3, 8, 13]]) },
                 fill: { $0.addPath(UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2).path(in: CGRect(x: 8, y: 3, width: 6, height: 10))) }, isFilled: filled)
    }
    static func splitDown(_ filled: Bool) -> LineIcon {
        LineIcon(path: { box(&$0); lines(&$0, [[2, 8, 14, 8]]) },
                 fill: { $0.addPath(UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2).path(in: CGRect(x: 2, y: 8, width: 12, height: 5))) }, isFilled: filled)
    }
    static let zoom = LineIcon(path: { lines(&$0, [[9.5, 2.5, 13.5, 2.5, 13.5, 6.5], [13.5, 2.5, 9, 7], [6.5, 13.5, 2.5, 13.5, 2.5, 9.5], [2.5, 13.5, 7, 9]]) })
    static let restore = LineIcon(path: { lines(&$0, [[13, 7, 9, 7, 9, 3], [9, 7, 13.5, 2.5], [3, 9, 7, 9, 7, 13], [7, 9, 2.5, 13.5]]) })
    static let close = LineIcon(path: { lines(&$0, [[4, 4, 12, 12], [12, 4, 4, 12]]) })
    static let plus = LineIcon(path: { lines(&$0, [[8, 3, 8, 13], [3, 8, 13, 8]]) })
}

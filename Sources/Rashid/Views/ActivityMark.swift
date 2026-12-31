import RashidCore
import SwiftUI

extension Activity {
    var title: String { switch self { case .working: "Working"; case .needsYou: "Needs you"; case .failed: "Failed"; case .done: "Finished" } }
}

/// What is going on in a tab or a pane, told by its shape as well as its colour.
struct ActivityMark: View {
    var activity: Activity
    var percent: Int?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch activity {
            case .working: Ring(percent: percent, isStill: reduceMotion || Development.isScripted)
            case .needsYou: symbol("exclamationmark.circle.fill", theme.yellow)
            case .failed: symbol("xmark.circle.fill", theme.red)
            case .done: symbol("checkmark.circle.fill", theme.green)
            }
        }
        .frame(width: 13, height: 13)
        .accessibilityLabel(activity == .working ? percent.map { "Working, \($0) percent" } ?? activity.title : activity.title)
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 12, weight: .semibold)).symbolRenderingMode(.palette).foregroundStyle(theme.solidPane, color)
    }

    private struct Ring: View {
        var percent: Int?
        var isStill: Bool
        @Environment(\.theme) private var theme
        @State private var turns = 0.0

        var body: some View {
            ZStack {
                Circle().stroke(theme.line, lineWidth: 2)
                Circle().trim(from: 0, to: percent.map { max(0.04, Double($0) / 100) } ?? 0.3)
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90 + turns * 360))
            }
            .padding(1.5)
            .onAppear {
                guard percent == nil, !isStill else { return }
                withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { turns = 1 }
            }
            .id(percent == nil)
        }
    }
}

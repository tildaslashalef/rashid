import RashidCore
import SwiftUI

/// Shows how the runs of a line were ordered. Click a line to choose it.
struct InspectorView: View {
    var pane: Pane
    var maxHeight: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("BiDi Inspector").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.text)
                Text(summary).font(.system(size: 13)).foregroundStyle(theme.muted).lineLimit(1)
                Spacer(minLength: 0)
                Button { pane.isInspecting = false } label: { LineIcon.close.foregroundStyle(theme.muted).frame(width: 26, height: 26).contentShape(.circle) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Inspector")
            }
            if let runs = pane.inspection?.runs, !runs.isEmpty {
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                        GridRow {
                            ForEach(["Read", "Text", "Direction", "Level", "Stored", "On screen"], id: \.self) { Text($0).fontWeight(.medium).foregroundStyle(theme.muted) }
                        }
                        ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                            Rectangle().fill(theme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                            GridRow {
                                Text("\(index + 1)")
                                Group {
                                    if run.text.trimmingCharacters(in: .whitespaces).isEmpty { Text("space") } else { ShapedText(text: run.text, isRightToLeft: run.isRightToLeft) }
                                }
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .clipped()
                                Text(run.isRightToLeft ? "Right to left" : "Left to right")
                                Text("\(run.level)")
                                Text(range(run.columns))
                                Text(range(run.places))
                            }
                            .foregroundStyle(theme.text)
                        }
                    }
                    .font(.system(size: 12))
                    .monospacedDigit()
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.init(top: 8, leading: 16, bottom: 12, trailing: 10))
        .frame(maxHeight: max(120, maxHeight), alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .floatingGlass(radius: 10)
    }

    private var summary: String {
        guard let inspection = pane.inspection, !inspection.runs.isEmpty else { return "Click a line with text." }
        return inspection.isReordered ? "Some of this line is shown in another order than it is stored" : "This line is shown as it is stored"
    }

    private func range(_ range: ClosedRange<Int>) -> String { range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound)" }
}

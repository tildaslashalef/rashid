import CoreGraphics
import Foundation

enum SplitAxis: String, Codable { case row, column }

/// How a tab's panes share it: a pane, or two halves side by side or one
/// over the other.
indirect enum PaneTree: Equatable, Codable {
    case pane(UUID)
    case split(id: UUID, axis: SplitAxis, ratio: Double, PaneTree, PaneTree)

    static var gap: CGFloat { Settings.shared.paneStyle.gap }
    static let smallest = CGSize(width: 190, height: 96)

    struct Divider: Identifiable {
        var id: UUID
        var axis: SplitAxis
        var frame: CGRect
        /// The space its two halves share.
        var space: CGRect
        var ratio: Double
    }

    var panes: [UUID] {
        switch self {
        case .pane(let id): [id]
        case .split(_, _, _, let a, let b): a.panes + b.panes
        }
    }

    func layout(in space: CGRect) -> (panes: [UUID: CGRect], dividers: [Divider]) {
        switch self {
        case .pane(let id): return ([id: space], [])
        case .split(let id, let axis, let ratio, let a, let b):
            var first = space, second = space, between = space
            if axis == .row {
                let width = ((space.width - Self.gap) * ratio).rounded()
                first.size.width = width
                between = CGRect(x: space.minX + width, y: space.minY, width: Self.gap, height: space.height)
                second = CGRect(x: between.maxX, y: space.minY, width: space.width - width - Self.gap, height: space.height)
            } else {
                let height = ((space.height - Self.gap) * ratio).rounded()
                first.size.height = height
                between = CGRect(x: space.minX, y: space.minY + height, width: space.width, height: Self.gap)
                second = CGRect(x: space.minX, y: between.maxY, width: space.width, height: space.height - height - Self.gap)
            }
            let one = a.layout(in: first), two = b.layout(in: second)
            return (one.panes.merging(two.panes) { a, _ in a },
                    [Divider(id: id, axis: axis, frame: between, space: space, ratio: ratio)] + one.dividers + two.dividers)
        }
    }

    func splitting(_ pane: UUID, axis: SplitAxis, with new: UUID) -> PaneTree {
        switch self {
        case .pane(let id): id == pane ? .split(id: UUID(), axis: axis, ratio: 0.5, self, .pane(new)) : self
        case .split(let id, let own, let ratio, let a, let b):
            .split(id: id, axis: own, ratio: ratio, a.splitting(pane, axis: axis, with: new), b.splitting(pane, axis: axis, with: new))
        }
    }

    func removing(_ pane: UUID) -> PaneTree? {
        switch self {
        case .pane(let id): return id == pane ? nil : self
        case .split(let id, let axis, let ratio, let a, let b):
            guard let first = a.removing(pane) else { return b }
            guard let second = b.removing(pane) else { return a }
            return .split(id: id, axis: axis, ratio: ratio, first, second)
        }
    }

    func settingRatio(_ value: Double, of split: UUID) -> PaneTree {
        guard case .split(let id, let axis, let ratio, let a, let b) = self else { return self }
        return .split(id: id, axis: axis, ratio: id == split ? min(max(value, 0.1), 0.9) : ratio,
                      a.settingRatio(value, of: split), b.settingRatio(value, of: split))
    }

    /// Gives every pane along a direction the same room.
    func balanced() -> PaneTree {
        guard case .split(let id, let axis, _, let a, let b) = self else { return self }
        let first = a.count(along: axis), second = b.count(along: axis)
        return .split(id: id, axis: axis, ratio: Double(first) / Double(first + second), a.balanced(), b.balanced())
    }

    private func count(along axis: SplitAxis) -> Int {
        guard case .split(_, let own, _, let a, let b) = self, own == axis else { return 1 }
        return a.count(along: axis) + b.count(along: axis)
    }

    /// The closest split around a pane that divides an axis.
    func split(around pane: UUID, axis: SplitAxis) -> (id: UUID, ratio: Double)? {
        guard case .split(let id, let own, let ratio, let a, let b) = self, panes.contains(pane) else { return nil }
        return a.split(around: pane, axis: axis) ?? b.split(around: pane, axis: axis) ?? (own == axis ? (id, ratio) : nil)
    }
}

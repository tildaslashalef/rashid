import AppKit
import RashidCore

extension PointerShape {
    /// The Mac's pointer for it, or the nearest one it has.
    var cursor: NSCursor {
        switch self {
        case .standard, .help, .progress, .wait: .arrow
        case .contextMenu: .contextualMenu
        case .link: .pointingHand
        case .cell, .crosshair: .crosshair
        case .text: .iBeam
        case .verticalText: .iBeamCursorForVerticalLayout
        case .alias: .dragLink
        case .copy: .dragCopy
        case .noDrop, .notAllowed: .operationNotAllowed
        case .move, .allScroll, .grab: .openHand
        case .grabbing: .closedHand
        case .resizeColumn, .resizeLeftRight: .columnResize
        case .resizeRow, .resizeUpDown: .rowResize
        case .resizeTop: .frameResize(position: .top, directions: .all)
        case .resizeRight: .frameResize(position: .right, directions: .all)
        case .resizeBottom: .frameResize(position: .bottom, directions: .all)
        case .resizeLeft: .frameResize(position: .left, directions: .all)
        case .resizeTopRight, .resizeRising: .frameResize(position: .topRight, directions: .all)
        case .resizeTopLeft, .resizeFalling: .frameResize(position: .topLeft, directions: .all)
        case .resizeBottomRight: .frameResize(position: .bottomRight, directions: .all)
        case .resizeBottomLeft: .frameResize(position: .bottomLeft, directions: .all)
        case .zoomIn: .zoomIn
        case .zoomOut: .zoomOut
        }
    }
}

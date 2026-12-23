import AppKit
import SwiftUI

/// Everything in a window: the bar with the tabs, the panes, and what floats
/// over them.
struct WindowView: View {
    var workspace: Workspace
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let theme = Theme.chosen(isDark: scheme == .dark)
        ZStack(alignment: .top) {
            if reduceTransparency {
                theme.solidWindow
            } else {
                Backdrop()
                theme.window(clear: Settings.shared.transparency)
            }
            VStack(spacing: 0) {
                Bar(workspace: workspace).frame(height: WorkspaceWindow.barHeight)
                PanesView(workspace: workspace)
                    .padding(.horizontal, Settings.shared.paneStyle.margin)
                    .padding(.bottom, Settings.shared.paneStyle.margin)
            }
            if workspace.panel.isOpen {
                Color.clear.contentShape(.rect)
                    .onTapGesture { workspace.panel.close(); workspace.focusActive() }
                CommandPanel(workspace: workspace, model: workspace.panel).padding(.top, 64)
            }
            TipLayer(tips: workspace.tips)
        }
        .coordinateSpace(.named("window"))
        .ignoresSafeArea()
        .environment(\.theme, theme)
        .environment(workspace.tips)
        .onChange(of: theme, initial: true) { workspace.theme = theme }
    }
}

private struct Bar: View {
    var workspace: Workspace
    @Environment(\.theme) private var theme
    @Environment(\.appearsActive) private var appearsActive

    private func perform(_ action: Action) { (NSApp.delegate as? AppDelegate)?.perform(action) }

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(workspace.tabs) { TabButton(workspace: workspace, tab: $0) }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .fixedSize(horizontal: workspace.tabs.count < 4, vertical: true)
            IconButton(action: .newTab, perform: { perform(.newTab) }) { _ in LineIcon.plus }
            Color.clear.contentShape(.rect)
                .gesture(WindowDragGesture())
                .simultaneousGesture(TapGesture(count: 2).onEnded { workspace.window?.performZoom(nil) })
            IconButton(action: .commands, isOn: workspace.panel.isOpen, perform: { perform(.commands) }) { _ in
                Image(systemName: "command").font(.system(size: 13))
            }
            IconButton(action: .settings, perform: { perform(.settings) }) { _ in
                Image(systemName: "slider.horizontal.3").font(.system(size: 13))
            }
        }
        .padding(.leading, 88)
        .padding(.trailing, 10)
        .opacity(appearsActive ? 1 : 0.6)
    }
}

private struct TabButton: View {
    var workspace: Workspace
    var tab: Tab
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        let isSelected = workspace.selectedID == tab.id
        Button { workspace.select(tab) } label: {
            HStack(spacing: 6) {
                if Settings.shared.marksTabs, let activity = tab.activity { ActivityMark(activity: activity, percent: tab.percent) }
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isSelected || isHovered ? theme.text : theme.muted)
            }
                .padding(.horizontal, 14)
                .frame(minWidth: 52, maxWidth: 220)
                .frame(height: 28)
                .background(isSelected ? theme.selected : isHovered ? theme.hover : .clear, in: .capsule)
                .overlay { if isSelected { Rim(radius: 14) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Rename Tab…") {
                workspace.select(tab)
                workspace.panel.open(at: .renameTab)
            }
            Button("Close Tab") { workspace.close(tab) }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PanesView: View {
    var workspace: Workspace

    var body: some View {
        GeometryReader { geometry in
            let space = CGRect(origin: .zero, size: geometry.size)
            if let tab = workspace.selected {
                let layout = tab.tree.layout(in: space)
                let shown = tab.zoomedID.map { [$0] } ?? tab.tree.panes
                ZStack(alignment: .topLeading) {
                    ForEach(shown.compactMap { tab.panes[$0] }) { pane in
                        let frame = tab.zoomedID == nil ? layout.panes[pane.id] ?? space : space
                        PaneView(workspace: workspace, tab: tab, pane: pane, size: frame.size)
                            .frame(width: max(0, frame.width), height: max(0, frame.height))
                            .offset(x: frame.minX, y: frame.minY)
                    }
                    if tab.zoomedID == nil {
                        ForEach(layout.dividers) { DividerView(workspace: workspace, divider: $0) }
                    }
                }
                .id(tab.id)
            }
        }
        .coordinateSpace(.named("panes"))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { workspace.space = $0 }
    }
}

private struct DividerView: View {
    var workspace: Workspace
    var divider: PaneTree.Divider
    @Environment(\.theme) private var theme
    @State private var isHovered = false
    @State private var isDragged = false

    var body: some View {
        let isRow = divider.axis == .row
        let area = divider.frame.insetBy(dx: isRow ? -3 : 0, dy: isRow ? 0 : -3)
        ZStack {
            Color.clear.contentShape(.rect)
            Capsule().fill(theme.accent)
                .frame(width: isRow ? 2 : 44, height: isRow ? 44 : 2)
                .opacity(isHovered || isDragged ? 1 : 0)
        }
        .frame(width: area.width, height: area.height)
        .offset(x: area.minX, y: area.minY)
        .onHover { isHovered = $0 }
        .pointerStyle(isRow ? .columnResize : .rowResize)
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("panes"))
            .onChanged { drag in
                isDragged = true
                let space = divider.space
                let ratio = isRow ? (drag.location.x - space.minX - PaneTree.gap / 2) / (space.width - PaneTree.gap)
                    : (drag.location.y - space.minY - PaneTree.gap / 2) / (space.height - PaneTree.gap)
                workspace.setRatio(ratio, of: divider.id)
            }
            .onEnded { _ in isDragged = false })
        .onTapGesture(count: 2) { workspace.balance() }
        .accessibilityHidden(true)
    }
}

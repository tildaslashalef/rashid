import AppKit
import SwiftUI

/// Everything in a window: the bar with the tabs, the panes, and what floats
/// over them.
struct WindowView: View {
    var workspace: Workspace
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        // Asking for it here draws again when it changes.
        let theme = Theme(Settings.shared.theme(isDark: scheme == .dark), isStrong: contrast == .increased || Development.actsStrong)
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
        // For the Window menu and Mission Control.
        .onChange(of: workspace.selected?.title, initial: true) { _, title in workspace.window?.title = title ?? "Rashid" }
    }
}

private struct Bar: View {
    var workspace: Workspace
    @Environment(\.theme) private var theme
    @Environment(\.appearsActive) private var appearsActive

    @State private var tabsWidth: CGFloat = 60
    @State private var frames: [UUID: CGRect] = [:]

    private func perform(_ action: Action) { (NSApp.delegate as? AppDelegate)?.perform(action) }

    /// The tab goes past another one once the pointer is over its middle.
    private func drag(_ tab: Tab, to x: CGFloat) {
        guard let from = workspace.tabs.firstIndex(where: { $0 === tab }) else { return }
        for (index, other) in workspace.tabs.enumerated() where index != from {
            guard let frame = frames[other.id], index < from ? x < frame.midX : x > frame.midX else { continue }
            if index < from { workspace.move(tab, to: index); return }
            if index + 1 == workspace.tabs.count || x < frames[workspace.tabs[index + 1].id]?.midX ?? .infinity { workspace.move(tab, to: index); return }
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(workspace.tabs) { tab in
                        TabButton(workspace: workspace, tab: tab)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("tabs")) } action: { frames[tab.id] = $0 }
                            .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .named("tabs")).onChanged { drag(tab, to: $0.location.x) })
                    }
                }
                .coordinateSpace(.named("tabs"))
                .animation(.snappy(duration: 0.2), value: workspace.tabs.map(\.id))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tabsWidth = $0 }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: tabsWidth)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            IconButton(action: .newTab, perform: { perform(.newTab) }) { _ in LineIcon.plus }
            Color.clear.frame(minWidth: 40).contentShape(.rect)
                .gesture(WindowDragGesture(), isEnabled: !workspace.isQuick)
                .simultaneousGesture(TapGesture(count: 2).onEnded { workspace.window?.performZoom(nil) }, isEnabled: !workspace.isQuick)
            IconButton(action: .commands, isOn: workspace.panel.isOpen, perform: { perform(.commands) }) { _ in
                Image(systemName: "command").font(.system(size: 13))
            }
            IconButton(action: .settings, perform: { perform(.settings) }) { _ in
                Image(systemName: "slider.horizontal.3").font(.system(size: 13))
            }
        }
        .padding(.leading, workspace.isQuick ? 10 : 88)
        .padding(.trailing, 10)
        .opacity(appearsActive ? 1 : 0.6)
    }
}

private struct TabButton: View {
    var workspace: Workspace
    var tab: Tab
    @Environment(\.theme) private var theme
    private var isHovered: Bool { workspace.hoveredID == tab.id }

    var body: some View {
        let isSelected = workspace.selectedID == tab.id
        Button { workspace.select(tab) } label: {
            HStack(spacing: 6) {
                if Settings.shared.marksTabs, let activity = tab.activity { ActivityMark(activity: activity, percent: tab.percent) }
                Text(tab.label.program)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .truncationMode(.tail)
                    .foregroundStyle(isSelected || isHovered ? theme.text : theme.muted)
                // The end of a path says the most.
                if !tab.label.path.isEmpty {
                    Text(tab.label.path).font(.system(size: 13)).truncationMode(.head).foregroundStyle(theme.muted)
                }
            }
                .lineLimit(1)
                .mask { fade }
                .padding(.horizontal, 14)
                .frame(minWidth: 52, maxWidth: 260)
                .frame(height: 28)
                .background(isSelected ? theme.selected : isHovered ? theme.hover : .clear, in: .capsule)
                .overlay { if isSelected { Rim(radius: 14) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if isHovered {
                IconButton(action: .closeTab, size: 20, perform: { workspace.close(tab) }) { _ in LineIcon.close.scaleEffect(0.8) }.padding(.trailing, 4)
            }
        }
        .onHover { inside in
            if inside { workspace.hoveredID = tab.id } else if isHovered { workspace.hoveredID = nil }
        }
        .accessibilityAction(named: "Close Tab") { workspace.close(tab) }
        .contextMenu {
            Button("Rename Tab…") {
                workspace.select(tab)
                workspace.panel.open(at: .renameTab)
            }
            Divider()
            Button("Move Left") { workspace.select(tab); workspace.moveTab(by: -1) }.disabled(workspace.tabs.first === tab)
            Button("Move Right") { workspace.select(tab); workspace.moveTab(by: 1) }.disabled(workspace.tabs.last === tab)
            Divider()
            Button("Close Tab") { workspace.close(tab) }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Makes room for the close button without moving the text.
    private var fade: some View {
        HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: isHovered ? 16 : 0)
            Color.clear.frame(width: isHovered ? 11 : 0)
        }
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

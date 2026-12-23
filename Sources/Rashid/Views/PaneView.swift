import AppKit
import RashidCore
import SwiftUI

/// Holds a pane's terminal. The view belongs to the pane, so it keeps its
/// screen while tabs change and splits move.
private struct TerminalHost: NSViewRepresentable {
    var view: TerminalView
    /// False once the pane has moved to another tab or window: this place
    /// can be updated once more after that, and must not take the view back.
    var isItsPlace: () -> Bool

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        attach(to: holder)
        return holder
    }

    func updateNSView(_ holder: NSView, context: Context) { attach(to: holder) }

    private func attach(to holder: NSView) {
        guard view.superview !== holder, isItsPlace() else { return }
        view.frame = holder.bounds
        view.autoresizingMask = [.width, .height]
        holder.addSubview(view)
    }
}

struct PaneView: View {
    var workspace: Workspace
    var tab: Tab
    var pane: Pane
    var size: CGSize

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    private var isActive: Bool { tab.activeID == pane.id }
    /// A direction of its own always shows.
    private var hasHeader: Bool { Settings.shared.paneHeaders == .always || tab.panes.count > 1 || pane.ownDirection != nil }

    var body: some View {
        let style = Settings.shared.paneStyle
        let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
        VStack(spacing: 0) {
            if hasHeader { header.frame(height: style.headerHeight) }
            TerminalHost(view: pane.view) { pane.workspace === workspace && tab.panes[pane.id] != nil }
                .padding(.top, hasHeader ? 0 : 6)
                .opacity(pane.page != nil ? 0 : isActive || theme.isStrong ? 1 : Settings.shared.inactiveStrength)
                .overlay {
                    if let page = pane.page { ReadingView(pane: pane, page: page) { act { pane.page = nil } }.opacity(isActive || theme.isStrong ? 1 : Settings.shared.inactiveStrength) }
                }
                .overlay(alignment: .topTrailing) {
                    if pane.finder.isOpen { FindBar(workspace: workspace, finder: pane.finder).frame(maxWidth: size.width - 16, alignment: .trailing).padding(8) }
                }
                .overlay(alignment: .topLeading) {
                    // The header has it when there is one.
                    if !hasHeader, let command = pane.command {
                        CommandLabel(command: command) { act { pane.session.scroll(to: command) } }.floatingGlass(radius: 12).frame(maxWidth: size.width * 0.6, alignment: .leading).padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let link = pane.link {
                        Text(link).font(.system(size: 12)).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
                            .padding(.horizontal, 10).frame(height: 26).floatingGlass(radius: 9)
                            .frame(maxWidth: size.width * 0.8, alignment: .leading).padding(8)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .top) {
                    if let asker = pane.clipboardAsker { ClipboardQuestion(asker: asker, isNarrow: size.width < 560) { access in act { pane.answerClipboard(access) } }.padding(8) }
                }
                .overlay(alignment: .bottom) {
                    if tab.warnsOfPasswords, isActive, tab.zoomedID == nil {
                        Label("Over ssh, a password you type goes to every pane too", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 12)).foregroundStyle(theme.text).multilineTextAlignment(.leading)
                            .padding(.horizontal, 12).padding(.vertical, 8).floatingGlass(radius: 12).padding(10)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let selecting = pane.selecting { SelectingHint(selecting: selecting, isNarrow: size.width < 460).padding(10) }
                }
                .overlay(alignment: .bottom) {
                    if pane.isInspecting { InspectorView(pane: pane, maxHeight: size.height * 0.52).padding(6) }
                }
        }
        .background(reduceTransparency ? theme.solidPane : theme.pane(clear: Settings.shared.transparency), in: shape)
        .clipShape(shape)
        .overlay(Rim(radius: style.radius))
        .overlay(shape.stroke(theme.edge, lineWidth: 0.5).allowsHitTesting(false))
        .shadow(color: .black.opacity(theme.isDark ? 0.3 : 0.1), radius: 1.5, y: 1)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pane.title)
    }

    private var header: some View {
        HStack(spacing: 4) {
            if tab.panes.count > 1, Settings.shared.marksTabs, let activity = pane.activity {
                ActivityMark(activity: activity, percent: pane.percent).padding(.trailing, 2)
            }
            Text(pane.title)
                .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? theme.text : theme.muted)
                .lineLimit(1)
                .layoutPriority(1)
                .padding(.trailing, 4)
            if let command = pane.command, size.width > 260 {
                CommandLabel(command: command, hidesText: pane.title == PlainText.line(command.text)) { act { pane.session.scroll(to: command) } }
            } else if size.width > 380 {
                Text(pane.path).font(.system(size: 13)).foregroundStyle(theme.muted).lineLimit(1).truncationMode(.middle)
            }
            if pane.hidesInput {
                Label("Password", systemImage: "lock.fill").font(.system(size: 12)).foregroundStyle(theme.accent).labelIconToTitleSpacing(4).fixedSize().padding(.leading, 6)
                    .accessibilityLabel("What you type is hidden")
            }
            if tab.typesInAll, tab.zoomedID == nil {
                Label("Typing in all", systemImage: "keyboard").labelStyle(CompactLabel(isNarrow: size.width < 420)).font(.system(size: 12)).foregroundStyle(theme.accent).fixedSize().padding(.leading, 6)
            }
            if size.width > 380 || pane.ownDirection != nil { DirectionMenu(pane: pane) }
            Spacer(minLength: 0)
            HStack(spacing: 1) {
                let canSplitRight = (size.width - PaneTree.gap) / 2 >= PaneTree.smallest.width
                let canSplitDown = (size.height - PaneTree.gap) / 2 >= PaneTree.smallest.height
                IconButton(action: .splitRight, title: canSplitRight ? nil : "No room to split", isAvailable: canSplitRight,
                           perform: { act { workspace.split(.row) } }) { LineIcon.splitRight($0) }
                IconButton(action: .splitDown, title: canSplitDown ? nil : "No room to split", isAvailable: canSplitDown,
                           perform: { act { workspace.split(.column) } }) { LineIcon.splitDown($0) }
                IconButton(action: .zoomPane, title: tab.zoomedID == nil ? (tab.panes.count > 1 ? nil : "Only one pane") : "Restore Splits",
                           isOn: tab.zoomedID != nil, isAvailable: tab.panes.count > 1,
                           perform: { act { workspace.toggleZoom() } }) { _ in tab.zoomedID == nil ? LineIcon.zoom : LineIcon.restore }
                IconButton(action: .closePane, perform: { act { workspace.close(pane) } }) { _ in LineIcon.close }
            }
            .opacity(isActive || isHovered ? 1 : 0)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .contentShape(.rect)
        .onTapGesture { act {} }
    }

    /// Buttons act on their own pane, which becomes the active one.
    private func act(_ body: () -> Void) {
        workspace.activate(pane)
        body()
        workspace.focusActive()
    }
}

/// Only its icon where there is little room.
private struct CompactLabel: LabelStyle {
    var isNarrow: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            if !isNarrow { configuration.title }
        }
    }
}

/// A program wants to know what is on the clipboard. It was told nothing; a
/// yes is for the next time it asks.
private struct ClipboardQuestion: View {
    var asker: String
    var isNarrow: Bool
    var answer: (TerminalSession.ClipboardAccess) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(asker.isEmpty ? "A program" : asker) wants to read the clipboard").foregroundStyle(theme.text)
                Text("If you allow it, paste in it again").font(.system(size: 11)).foregroundStyle(theme.muted)
            }
            HStack(spacing: 6) {
                Button("Don't Allow") { answer(.refused) }
                Button("Once") { answer(.once) }
                Button("Until It Ends") { answer(.untilPrompt) }
            }
            .controlSize(.small)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .floatingGlass(radius: 12)
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

/// The keys of selecting with the keyboard.
private struct SelectingHint: View {
    var selecting: Pane.Selecting
    var isNarrow: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            if selecting == .moving { key("Space", "start here") } else { key("↩", "copy") }
            if !isNarrow { key("⇧ ←→↑↓", "select") }
            key("esc", "stop")
        }
        .padding(.horizontal, 12).frame(height: 34).floatingGlass(radius: 12).fixedSize()
        .allowsHitTesting(false)
    }

    private func key(_ keys: String, _ meaning: String) -> some View {
        HStack(spacing: 6) {
            Keycap(keys)
            Text(meaning).font(.system(size: 12)).foregroundStyle(theme.text)
        }
    }
}

/// The direction of a pane, in its header.
private struct DirectionMenu: View {
    var pane: Pane
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        let isForced = pane.ownDirection != nil
        Menu {
            choice(.automatic, "Each line follows its first letter")
            choice(.rightToLeft, "Lines with Arabic start at the right edge")
            choice(.leftToRight, "For logs and technical output")
            Divider()
            Toggle("BiDi Inspector", isOn: Binding(get: { pane.isInspecting }, set: { pane.isInspecting = $0 }))
        } label: {
            Text(pane.direction == .automatic ? "Auto" : pane.direction.title)
                .font(.system(size: 12))
                .foregroundStyle(isForced ? theme.accent : isHovered ? theme.text : theme.muted)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(isForced ? theme.mark : isHovered ? theme.hover : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
        .accessibilityLabel("Text Direction")
        .accessibilityValue(pane.direction.title)
    }

    private func choice(_ direction: TextDirection, _ caption: String) -> some View {
        Toggle(isOn: Binding(get: { pane.direction == direction }, set: { _ in pane.choose(direction) })) {
            Text(direction.title)
            Text(caption)
        }
    }
}

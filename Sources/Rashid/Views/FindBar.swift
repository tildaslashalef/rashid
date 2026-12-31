import SwiftUI

struct FindBar: View {
    var workspace: Workspace
    @Bindable var finder: Finder
    @Environment(\.theme) private var theme
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField("Find", text: $finder.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(theme.text)
                .focused($isFocused)
                .frame(minWidth: 60, maxWidth: 180)
                // New matches start at the bottom, so Return goes up.
                .onKeyPress(keys: [.return], phases: [.down, .repeat]) { press in
                    finder.step(press.modifiers.contains(.shift) ? 1 : -1)
                    return .handled
                }
                .onKeyPress(.escape) { close(); return .handled }
            Text(count)
                .font(.system(size: 12)).monospacedDigit()
                .foregroundStyle(finder.hasQuery && finder.matches.isEmpty ? theme.red : theme.muted)
                .fixedSize()
                .padding(.horizontal, 6)
            IconButton(action: .findPrevious, isAvailable: !finder.matches.isEmpty, perform: { finder.step(-1) }) { _ in chevron("chevron.up") }
            IconButton(action: .findNext, isAvailable: !finder.matches.isEmpty, perform: { finder.step(1) }) { _ in chevron("chevron.down") }
            IconButton(action: .find, title: "Close, esc", showsShortcut: false, perform: close) { _ in LineIcon.close }
        }
        .padding(.leading, 13)
        .padding(.trailing, 5)
        .frame(height: 36)
        .floatingGlass(radius: 12)
        .onAppear { isFocused = true }
        .onChange(of: finder.focusRequests) { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Find")
    }

    private var count: String {
        guard finder.hasQuery else { return "" }
        guard let index = finder.index else { return "No matches" }
        return "\(index + 1) of \(finder.matches.count)"
    }

    private func chevron(_ name: String) -> some View { Image(systemName: name).font(.system(size: 11, weight: .semibold)) }

    private func close() {
        finder.close()
        workspace.focusActive()
    }
}

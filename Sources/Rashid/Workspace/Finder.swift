import AppKit
import Observation
import RashidCore

/// Looks for text in a pane, scrollback included.
@Observable
final class Finder {
    @ObservationIgnored weak var pane: Pane?
    private(set) var isOpen = false
    /// Goes up when the field should take the keyboard again.
    private(set) var focusRequests = 0
    var query = "" { didSet { if query != oldValue { look(isNew: true) } } }
    private(set) var matches: [TextSearch.Match] = []
    private(set) var index: Int?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isWaiting = false
    @ObservationIgnored private(set) var isLooking = false
    /// Where the next search goes on: the rows before can't change.
    @ObservationIgnored private var settled = 0
    @ObservationIgnored private var columns = 0

    var hasQuery: Bool { TextSearch(query) != nil }

    func open() {
        focusRequests += 1
        if let selected = pane?.session.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines), !selected.isEmpty, selected.count < 200, !selected.contains("\n") {
            query = selected
        }
        guard !isOpen else { return }
        isOpen = true
        look(isNew: true)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        task?.cancel()
        matches = []
        index = nil
        pane?.view.highlight(nil, current: nil)
    }

    /// 1 for the next match down, -1 for the one above.
    func step(_ step: Int) {
        guard isOpen else { open(); return }
        guard !matches.isEmpty else { NSSound.beep(); return }
        index = ((index ?? 0) + step + matches.count) % matches.count
        show(scrolls: true)
    }

    /// The program wrote something, or the user scrolled.
    func screenChanged() {
        guard isOpen, !isWaiting, hasQuery else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.isWaiting = false
            self?.look(isNew: false)
        }
    }

    private func look(isNew: Bool) {
        task?.cancel()
        guard isOpen, let session = pane?.session else { return }
        guard let search = TextSearch(query) else {
            matches = []
            index = nil
            pane?.view.highlight(nil, current: nil)
            return
        }
        isLooking = true
        task = Task { [weak self] in
            // Another width wraps every line anew.
            let goesOn = !isNew && self?.columns == session.columnCount
            let start = goesOn ? self?.settled ?? 0 : 0
            let work = Task.detached { session.matches(of: search, from: start) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled, let self else { return }
            isLooking = false
            settled = result.settled
            columns = session.columnCount
            let found = (goesOn ? matches.filter { $0.line < start && $0.row >= result.dropped } : []) + result.matches
            let old = index.flatMap { self.matches.indices.contains($0) ? self.matches[$0] : nil }
            matches = found
            if found.isEmpty {
                index = nil
            } else if isNew {
                // The newest one that is not below the screen.
                let bar = session.scrollbar
                index = found.lastIndex { $0.row < bar.firstRow + bar.length } ?? 0
            } else {
                index = old.flatMap { old in found.firstIndex(of: old) } ?? min(index ?? found.count - 1, found.count - 1)
            }
            show(scrolls: isNew)
        }
    }

    private func show(scrolls: Bool) {
        guard let pane else { return }
        let current = index.map { matches[$0] }
        pane.view.highlight(TextSearch(query), current: current)
        guard scrolls, let current else { return }
        let bar = pane.session.scrollbar
        // The first rows can be under the find bar.
        if current.row < bar.firstRow + 2 || current.row >= bar.firstRow + bar.length - 1 { pane.session.scroll(to: .row(current.row - bar.length / 2)) }
    }
}

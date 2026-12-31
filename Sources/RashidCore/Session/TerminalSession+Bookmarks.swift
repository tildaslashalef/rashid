import GhosttyVt

/// Lines the user marked, to come back to. The marks stay on their text while
/// it scrolls and wraps, and go with it.
extension TerminalSession {
    private static let mostBookmarks = 100

    /// Marks a line, or takes its mark away.
    public func toggleBookmark(at position: Position) {
        lock.withLock {
            let row = position.row - countDropped()
            guard showsUsualScreen else { return }
            if let index = bookmarks.firstIndex(where: { place($0)?.row == row }) {
                ghostty_tracked_grid_ref_free(bookmarks.remove(at: index))
            } else {
                var reference: GhosttyTrackedGridRef?
                guard !isBlank(row), ghostty_terminal_grid_ref_track(terminal, Self.point(row: row), &reference) == GHOSTTY_SUCCESS, let reference else { return }
                bookmarks.append(reference)
                if bookmarks.count > Self.mostBookmarks { ghostty_tracked_grid_ref_free(bookmarks.removeFirst()) }
            }
        }
        notify()
    }

    /// Shows the marked line above the first one in view, or the one below;
    /// around from the last to the first. False when nothing is marked.
    @discardableResult
    public func scrollToBookmark(forward: Bool) -> Bool {
        let target: Int? = lock.withLock {
            guard showsUsualScreen else { return nil }
            forgetClearedBookmarks { _ in true }
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            // A line is shown one row below the top.
            let first = Int(bar.offset) + 1
            let rows = bookmarkRows
            let next = forward ? rows.first { $0 > first } ?? rows.first : rows.last { $0 < first } ?? rows.last
            return next.map { $0 + countDropped() }
        }
        guard let target else { return false }
        scroll(to: .row(target - 1))
        return true
    }

    /// In the order of the text. The lock is held.
    private var bookmarkRows: [Int] { bookmarks.compactMap { place($0)?.row }.sorted() }

    /// For the usual screen only. The lock is held.
    func readBookmarks(offset: Int) {
        guard !bookmarks.isEmpty else { return }
        forgetClearedBookmarks { $0 >= offset && $0 < offset + screen.rows.count }
        screen.bookmarks = Set(bookmarkRows.map { $0 - offset + screen.above }.filter(screen.rows.indices.contains))
    }

    /// Clearing the screen leaves the marks at their places, without the
    /// text they were for.
    private func forgetClearedBookmarks(in range: (Int) -> Bool) {
        bookmarks.removeAll { reference in
            if let row = place(reference)?.row, !range(row) || !isBlank(row) { return false }
            ghostty_tracked_grid_ref_free(reference)
            return true
        }
    }

    private func isBlank(_ row: Int) -> Bool {
        guard let start = reference(row: row, column: 0), let end = reference(row: row, column: columns - 1) else { return true }
        return text(GhosttySelection(start: start, end: end, rectangle: false))?.allSatisfy(\.isWhitespace) != false
    }

    private var showsUsualScreen: Bool {
        var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
        return active == GHOSTTY_TERMINAL_SCREEN_PRIMARY
    }

    func forgetBookmarks() {
        bookmarks.forEach { ghostty_tracked_grid_ref_free($0) }
        bookmarks = []
    }
}

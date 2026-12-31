import Foundation
import GhosttyVt
import Synchronization

/// The library can pack what is above the screen into a fraction of its
/// memory, and unpacks it by itself where something reads it.
extension TerminalSession {
    private static let packing = DispatchQueue(label: "rashid.history", qos: .utility)
    // MARK: Counting rows

    /// How many rows are gone from the top. Everything outside this file
    /// counts them too, so that a row keeps its number while the history
    /// moves under it; the library counts from the first one it still has.
    func countDropped() -> Int {
        var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
        // The other screen has no history.
        guard active == GHOSTTY_TERMINAL_SCREEN_PRIMARY else { return dropped }
        if let ruler {
            var place = GhosttyPointCoordinate()
            let isThere = ghostty_tracked_grid_ref_point(ruler, GHOSTTY_POINT_TAG_SCREEN, &place) == GHOSTTY_SUCCESS
            dropped = isThere ? rulerRow - Int(place.y) : rulerRow + 1
        }
        // The last row of the history: nothing changes it any more, and it
        // stays the longest.
        var history = 0
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBACK_ROWS, &history)
        guard history > 0 else {
            ghostty_tracked_grid_ref_free(ruler)
            ruler = nil
            return dropped
        }
        let point = Self.point(row: history - 1)
        rulerRow = dropped + history - 1
        if ruler == nil { ghostty_terminal_grid_ref_track(terminal, point, &ruler) } else { ghostty_tracked_grid_ref_set(ruler, terminal, point) }
        return dropped
    }

    /// Lines wrap anew at another width, and no number means the same row
    /// any more.
    func startCountingAnew() {
        var total = 0
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_TOTAL_ROWS, &total)
        dropped = countDropped() + total
        ghostty_tracked_grid_ref_free(ruler)
        ruler = nil
    }

    static func point(row: Int, column: Int = 0) -> GhosttyPoint {
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_SCREEN
        point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: column), y: UInt32(clamping: row))
        return point
    }

    /// Takes away what is above the screen. What is on it stays.
    public func clearHistory() {
        lock.withLock {
            // So that the rows that stay keep their numbers.
            _ = countDropped()
            clearSelectionLocked()
            scrollToBottom()
            var bytes = 0
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)
            bytes = .max
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)
            _ = countDropped()
        }
        notify()
    }

    // MARK: Packing

    /// Packs the history once nothing has changed for a while.
    func packWhenQuiet() {
        guard !packPending.exchange(true, ordering: .relaxed) else { return }
        waitForQuiet(since: nil)
    }

    private func waitForQuiet(since old: UInt64?) {
        Self.packing.asyncAfter(deadline: .now() + quietTime) { [weak self] in
            guard let self else { return }
            let now = lock.withLock { historyActivity }
            guard now == old else { waitForQuiet(since: now); return }
            packPending.store(false, ordering: .relaxed)
            // A step at a time, so that nothing waits long for the lock.
            while pack(ifStill: now) {}
        }
    }

    /// The memory the history takes: as it is read, and packed.
    var historyMemory: (loose: Int, packed: Int) {
        lock.withLock {
            var usage = GhosttyTerminalMemoryUsage()
            usage.size = MemoryLayout<GhosttyTerminalMemoryUsage>.size
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &usage)
            return (Int(usage.primary_resident_bytes), Int(usage.primary_compressed_bytes))
        }
    }

    private var historyActivity: UInt64 {
        var token: UInt64 = 0
        ghostty_terminal_compression_activity(terminal, &token)
        return token
    }

    /// Does one step. False when there is nothing more to do, or something
    /// changed: then this starts over at the next quiet moment.
    private func pack(ifStill activity: UInt64) -> Bool {
        lock.withLock {
            guard historyActivity == activity else { packWhenQuiet(); return false }
            var result = GHOSTTY_TERMINAL_COMPRESSION_RESULT_COMPLETE
            return ghostty_terminal_compress(terminal, GHOSTTY_TERMINAL_COMPRESSION_MODE_INCREMENTAL, &result) == GHOSTTY_SUCCESS
                && result == GHOSTTY_TERMINAL_COMPRESSION_RESULT_PENDING
        }
    }
}

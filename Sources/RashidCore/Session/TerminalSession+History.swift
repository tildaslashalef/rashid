import Foundation
import GhosttyVt
import Synchronization

/// The library can pack what is above the screen into a fraction of its
/// memory, and unpacks it by itself where something reads it.
extension TerminalSession {
    private static let packing = DispatchQueue(label: "rashid.history", qos: .utility)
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

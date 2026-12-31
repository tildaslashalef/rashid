import Foundation
import GhosttyVt

/// Keeps what a terminal holds, to show it again after the app was closed.
/// The programs are gone by then: only their text comes back.
extension TerminalSession {
    /// A terminal as the library writes it. That format changes from one
    /// version to the next without a word, so the version is kept too, and
    /// another one's is not read.
    struct Kept: Codable {
        var library: String
        var columns: Int
        var rows: Int
        var terminal: Data
    }

    static let library: String = {
        var version = GhosttyString()
        guard ghostty_build_info(GHOSTTY_BUILD_INFO_VERSION_STRING, &version) == GHOSTTY_SUCCESS else { return "" }
        return string(version)
    }()

    /// More than this is not worth the wait at the next start.
    private static let mostKept = 64 << 20

    /// The screen and the history with their colours. Nil when there is
    /// nothing to keep, or a password is being typed.
    public func keep() -> Data? {
        guard !hidesInput else { return nil }
        return lock.withLock {
            var pointer: UnsafeMutablePointer<UInt8>?
            var count = 0
            guard ghostty_snapshot_encode_alloc(terminal, nil, &pointer, &count) == GHOSTTY_SUCCESS, let pointer else { return nil }
            defer { ghostty_free(nil, pointer, count) }
            guard count <= Self.mostKept else { return nil }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            return try? encoder.encode(Kept(library: Self.library, columns: columns, rows: rows, terminal: Data(bytes: pointer, count: count)))
        }
    }

    /// A terminal that was kept, ready for a new shell; nil when this
    /// version can't read it. Nothing listens to it yet, so nothing answers
    /// what is written here.
    static func terminal(from kept: Data) -> GhosttyTerminal? {
        guard let kept = try? PropertyListDecoder().decode(Kept.self, from: kept), kept.library == library, !library.isEmpty else { return nil }
        let terminal: GhosttyTerminal? = kept.terminal.withUnsafeBytes { bytes in
            var decoder: GhosttySnapshotDecoder?
            guard let start = bytes.bindMemory(to: UInt8.self).baseAddress,
                  ghostty_snapshot_decoder_new_buf(nil, &decoder, start, bytes.count) == GHOSTTY_SUCCESS, let decoder else { return nil }
            defer { ghostty_snapshot_decoder_free(decoder) }
            var none = 0, packs = true, pictures: UInt64 = 0
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_MAX_CONTINUATION_BYTES, &none)
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_COMPRESS_HISTORY, &packs)
            ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_KITTY_IMAGE_STORAGE_LIMIT, &pictures)
            var terminal: GhosttyTerminal?
            return ghostty_snapshot_decoder_decode(decoder, &terminal) == GHOSTTY_SUCCESS ? terminal : nil
        }
        guard let terminal else { return nil }
        var column: UInt16 = 0
        // What the last program set must not reach the next one: the other
        // screen, modes of the mouse, keys and pasting, colours, a link.
        let modes = [1, 9, 1000, 1002, 1003, 1004, 1005, 1006, 1015, 1016, 2004, 2026, 2031, 2048, 5522].map { "\u{1B}[?\($0)l" }.joined()
        // Leaving the other screen takes the cursor back to where it was; from
        // the usual one it would only take it to the top.
        var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
        write((active == GHOSTTY_TERMINAL_SCREEN_PRIMARY ? "" : "\u{1B}[?1049l") + modes + "\u{1B}[!p\u{1B}[=0;1u\u{1B}[>4;0m\u{1B}[?25h\u{1B}[0 q\u{1B}[m\u{1B}]8;;\u{7}\u{1B}]104\u{7}\u{1B}]110\u{7}\u{1B}]111\u{7}\u{1B}]112\u{7}\u{1B}]22;\u{7}\u{1B}]2;\u{7}\u{1B}]133;D\u{7}", to: terminal)
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_X, &column)
        write(column == 0 ? "" : "\r\n", to: terminal)
        return terminal
    }

    private static func write(_ text: String, to terminal: GhosttyTerminal) {
        let bytes = Array(text.utf8)
        ghostty_terminal_vt_write(terminal, bytes, bytes.count)
    }
}

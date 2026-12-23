import Foundation
import GhosttyVt

/// Programs that ask what is on the clipboard (OSC 52 and 5522). It can hold
/// anything, a password too, so the answer is no until the user says yes.
///
/// The question can't wait for the user: the terminal stands still until it
/// is answered. So the first one gets an empty clipboard and the user is
/// asked; a yes counts from the next one on.
extension TerminalSession {
    public enum ClipboardAccess: Sendable, Equatable { case refused, once, untilPrompt }

    static let mostClipboard = 1 << 20

    /// What the user decided, with the text on the clipboard now. The owner
    /// keeps the text up to date as long as access lasts.
    public func allowClipboard(_ access: ClipboardAccess, text: String?) {
        lock.withLock {
            clipboardAccess = access
            clipboardAsker = pty.foreground
            clipboardText = access == .refused ? nil : text
        }
    }

    public func updateClipboard(_ text: String?) {
        lock.withLock { if clipboardAccess == .once || clipboardAccess == .untilPrompt { clipboardText = text } }
    }

    /// The program that was answered is gone, as far as the owner can tell.
    public func forgetClipboardAccess() { lock.withLock { endClipboardAccess() } }

    /// The next prompt ends what was allowed, and what was refused. The lock
    /// is held.
    func endClipboardAccess() {
        (clipboardAccess, clipboardText, clipboardAsker, pastedText) = (nil, nil, nil, nil)
    }

    /// A program can print a prompt mark too: that must not undo a no.
    func promptEndsClipboardAccess() {
        if clipboardAccess == .refused, clipboardAsker == pty.foreground, pty.foreground != pty.process { return }
        endClipboardAccess()
    }

    func answerClipboardReads() {
        let read: GhosttyTerminalClipboardReadFn = { _, userdata, request in
            guard let request else { return }
            TerminalSession.from(userdata).answer(request)
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ, unsafeBitCast(read, to: UnsafeRawPointer.self))
    }

    private func answer(_ request: UnsafePointer<GhosttyClipboardRead>) {
        let wanted = UnsafeBufferPointer(start: request.pointee.mimes, count: request.pointee.mimes_len).map(Self.string)
        var reply = GhosttyClipboardReadReply()
        reply.size = MemoryLayout<GhosttyClipboardReadReply>.size
        func send(_ result: GhosttyClipboardReadResult, _ text: String? = nil) {
            reply.result = result
            var mime = Array("text/plain".utf8), data = Array((text ?? "").utf8)
            mime.withUnsafeMutableBufferPointer { mime in
                data.withUnsafeMutableBufferPointer { data in
                    var type = GhosttyString(ptr: UnsafePointer(mime.baseAddress), len: mime.count)
                    var content = GhosttyClipboardContent()
                    content.mime = type
                    content.data = GhosttyString(ptr: UnsafePointer(data.baseAddress), len: data.count)
                    withUnsafePointer(to: &type) { type in
                        withUnsafePointer(to: &content) { content in
                            if text != nil { (reply.contents, reply.contents_len) = (content, 1) }
                            if request.pointee.list { (reply.available, reply.available_len) = (type, 1) }
                            request.pointee.reply(request, &reply)
                        }
                    }
                }
            }
        }
        // Which kinds there are is no secret.
        guard !wanted.isEmpty else { send(GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS); return }
        guard wanted.contains(where: { $0.hasPrefix("text/plain") }) else { send(GHOSTTY_CLIPBOARD_READ_RESULT_UNSUPPORTED); return }
        // What the user has just pasted, for a program that fetches it itself.
        if request.pointee.granted, let text = pastedText {
            pastedText = nil
            send(GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS, text)
            return
        }
        // The answer was for another program.
        if clipboardAccess != nil, clipboardAsker != pty.foreground { endClipboardAccess() }
        switch clipboardAccess {
        case .once, .untilPrompt:
            let text = clipboardText ?? ""
            if clipboardAccess == .once { endClipboardAccess() }
            send(text.utf8.count <= Self.mostClipboard ? GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS : GHOSTTY_CLIPBOARD_READ_RESULT_IO_ERROR, text)
        case .refused: send(GHOSTTY_CLIPBOARD_READ_RESULT_DENIED)
        case nil:
            send(GHOSTTY_CLIPBOARD_READ_RESULT_DENIED)
            DispatchQueue.main.async { self.delegate?.sessionWantsClipboard(self) }
        }
    }
}

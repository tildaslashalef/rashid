import AppKit

/// Times what a script does in a real window, for make perf: from the change
/// until the picture is with the window server. The screen shows it at its next
/// refresh; what happens after that can't be seen from in here.
final class FrameClock {
    private(set) var frames: [Double] = []
    /// When the newest picture was handed over.
    private(set) var last = ContinuousClock.now
    /// The first picture with text from the shell, counted from when the process
    /// started.
    private(set) var firstText: Double?
    private var start: ContinuousClock.Instant?
    private var view: TerminalView?
    private var waiting: (column: Int?, resume: CheckedContinuation<ContinuousClock.Instant, Never>)?

    init() {
        // After Core Animation's own, which draws and commits.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.commit() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// A view takes the newest screen.
    func begin() { if start == nil { start = .now } }

    func draw(_ view: TerminalView) {
        begin()
        self.view = view
    }

    private func commit() {
        defer { (start, view) = (nil, nil) }
        guard let start, let view else { return }
        last = .now
        frames.append(start.duration(to: last) / .milliseconds(1))
        if firstText == nil, view.screen.rows.contains(where: { $0.textEnd > 0 }) { firstText = Self.sinceLaunch }
        if let waiting, view.screen.cursor?.column != waiting.column {
            self.waiting = nil
            waiting.resume.resume(returning: last)
        }
    }

    func forget() { frames = [] }

    /// How long until the cursor is seen in another column, in milliseconds.
    func delay(in view: TerminalView, of change: () -> Void) async -> Double {
        let column = view.screen.cursor?.column
        let start = ContinuousClock.now
        let end = await withCheckedContinuation { waiting = (column, $0); change() }
        return start.duration(to: end) / .milliseconds(1)
    }

    /// The middle one of some times, and the one that all but a few percent are
    /// not above.
    static func summary(_ times: [Double], few: Double = 1) -> (middle: Double, slowest: Double) {
        let sorted = times.sorted()
        guard !sorted.isEmpty else { return (0, 0) }
        return (sorted[sorted.count / 2], sorted[Int((Double(sorted.count) * (1 - few / 100)).rounded(.up)) - 1])
    }

    private static var sinceLaunch: Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_un.__p_starttime
        return (Date.now.timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000) * 1000
    }
}

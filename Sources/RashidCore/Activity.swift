import Foundation

/// What is going on in a pane, for its tab. The later ones matter more.
public enum Activity: Int, Comparable, Sendable, CaseIterable {
    case done, working, failed, needsYou
    public static func < (a: Activity, b: Activity) -> Bool { a.rawValue < b.rawValue }
}

/// What a program said about itself, by the terminal's protocols only: program
/// status (OSC 7501), progress (OSC 9;4), notifications (OSC 9, 777), the
/// bell, and the marks around commands (OSC 133).
public enum SessionEvent: Equatable, Sendable {
    public struct Report: Equatable, Sendable {
        public enum State: Sendable { case idle, working, done, blocked, error, clear }
        public var state: State
        /// Which part of the program's work; empty for the program itself. A
        /// slash makes one the child of another.
        public var id: String
        public var percent: Int?
        public var message: String

        public init(_ state: State, id: String = "", percent: Int? = nil, message: String = "") {
            (self.state, self.id, self.percent, self.message) = (state, id, percent, message)
        }
    }

    public enum Progress: Equatable, Sendable { case none, percent(Int), busy, failed, paused }

    case report(Report)
    case progress(Progress)
    case notification(title: String, body: String)
    case promptStarted
    case commandStarted
    case commandEnded(exitCode: Int?)
}

/// Follows what a pane's programs report, and says what of it the user should
/// be told.
public struct ActivityTracker: Sendable {
    public struct Alert: Equatable, Sendable {
        public var activity: Activity
        /// What the program calls it; empty when it didn't say.
        public var title = ""
        public var message = ""
        /// It is something the program wrote for the user, which says itself
        /// what it is about, and not a state that Rashid has words for.
        public var isNotification = false

        /// What to call it, for a program without a title of its own.
        public func headline(program: String) -> String {
            let name = title.isEmpty ? program : title
            if isNotification { return name }
            return switch activity {
            case .needsYou: "\(name) needs you"
            case .failed: "\(name) failed"
            case .done, .working: "\(name) finished"
            }
        }
    }

    private var records: [(id: String, report: SessionEvent.Report)] = []
    private var progress = SessionEvent.Progress.none
    /// Something was said that nobody has looked at yet.
    private var unseen: Activity?
    private var commandStart: Date?

    /// Commands that took at least this long are worth telling about.
    public var longCommand: TimeInterval?
    static let mostRecords = 256

    public init() {}

    public var activity: Activity? {
        var found = [unseen].compactMap { $0 }
        for (_, report) in records {
            switch report.state {
            case .working: found.append(.working)
            case .blocked: found.append(.needsYou)
            default: break
            }
        }
        switch progress {
        case .percent, .busy: found.append(.working)
        case .paused: found.append(.needsYou)
        case .none, .failed: break
        }
        return found.max()
    }

    /// From 0 to 100, when the program in front says how far it is.
    public var percent: Int? {
        if case .percent(let value) = progress { return value }
        return records.first { $0.report.state == .working && $0.report.percent != nil }?.report.percent
    }

    /// Takes an event, and returns what to tell the user when the pane isn't
    /// in view.
    public mutating func take(_ event: SessionEvent, now: Date = .now) -> Alert? {
        switch event {
        case .report(let report): return take(report)
        case .progress(let new):
            let old = progress
            progress = new
            if new == .failed, old != .failed { return tell(Alert(activity: .failed)) }
            return nil
        case .notification(let title, let body):
            return tell(Alert(activity: .needsYou, title: PlainText.line(title), message: PlainText.line(body), isNotification: true))
        case .promptStarted:
            // What was still going on when the program went away.
            records.removeAll { [.working, .blocked, .idle].contains($0.report.state) }
            progress = .none
            return nil
        case .commandStarted:
            commandStart = now
            return nil
        case .commandEnded(let code):
            defer { commandStart = nil }
            guard let start = commandStart, let longCommand, now.timeIntervalSince(start) >= longCommand else { return nil }
            // Ending it with Control-C is no surprise.
            guard code != 130 else { return nil }
            return tell(Alert(activity: code ?? 0 == 0 ? .done : .failed, message: Self.length(now.timeIntervalSince(start), code: code)))
        }
    }

    public mutating func ring() -> Alert? { tell(Alert(activity: .needsYou)) }

    /// The user looked at the pane.
    public mutating func see() {
        unseen = nil
        records.removeAll { [.done, .error].contains($0.report.state) }
    }

    private mutating func tell(_ alert: Alert) -> Alert {
        unseen = max(unseen ?? alert.activity, alert.activity)
        return alert
    }

    private mutating func take(_ report: SessionEvent.Report) -> Alert? {
        if report.state == .clear {
            if report.id.isEmpty { records = [] } else { records.removeAll { $0.id == report.id || $0.id.hasPrefix(report.id + "/") } }
            return nil
        }
        let old = records.first { $0.id == report.id }?.report
        records.removeAll { $0.id == report.id }
        records.append((report.id, report))
        if records.count > Self.mostRecords { records.removeFirst() }
        guard report.state != old?.state else { return nil }
        let message = PlainText.line(report.message)
        switch report.state {
        // It shows for as long as the program waits, seen or not.
        case .blocked: return Alert(activity: .needsYou, message: message)
        case .error: return tell(Alert(activity: .failed, message: message))
        // Parts of the work finish all the time.
        case .done: return report.id.isEmpty ? tell(Alert(activity: .done, message: message)) : nil
        default: return nil
        }
    }

    private static func length(_ time: TimeInterval, code: Int?) -> String {
        let length = Duration.seconds(time.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated).locale(Locale(identifier: "en")))
        guard let code, code != 0 else { return "After \(length)" }
        return "Exit code \(code), after \(length)"
    }
}

import Foundation
import Testing
@testable import RashidCore

@Suite struct ActivityTests {
    private func report(_ state: SessionEvent.Report.State, id: String = "", percent: Int? = nil, message: String = "") -> SessionEvent {
        .report(.init(state, id: id, percent: percent, message: message))
    }

    @Test func aProgramThatWaitsNeedsYouUntilItGoesOn() {
        var tracker = ActivityTracker()
        #expect(tracker.take(report(.working, percent: 40)) == nil)
        #expect(tracker.activity == .working && tracker.percent == 40)
        #expect(tracker.take(report(.blocked, message: "Apply?")) == .init(activity: .needsYou, message: "Apply?"))
        tracker.see()
        #expect(tracker.activity == .needsYou)
        // Saying it again is no news.
        #expect(tracker.take(report(.blocked, message: "Apply?")) == nil)
        _ = tracker.take(report(.working))
        #expect(tracker.activity == .working)
    }

    @Test func aResultStaysUntilItIsSeen() {
        var tracker = ActivityTracker()
        #expect(tracker.take(report(.done))?.activity == .done)
        _ = tracker.take(.promptStarted)
        #expect(tracker.activity == .done)
        tracker.see()
        #expect(tracker.activity == nil)
    }

    @Test func clearingAPartClearsWhatIsBeneathIt() {
        var tracker = ActivityTracker()
        _ = tracker.take(report(.working, id: "build/test"))
        _ = tracker.take(report(.working, id: "builder"))
        _ = tracker.take(report(.clear, id: "build"))
        #expect(tracker.activity == .working)
        _ = tracker.take(report(.clear, id: "builder"))
        #expect(tracker.activity == nil)
    }

    @Test func aPromptEndsWhatWasGoingOn() {
        var tracker = ActivityTracker()
        _ = tracker.take(report(.working))
        _ = tracker.take(.progress(.percent(10)))
        _ = tracker.take(.promptStarted)
        #expect(tracker.activity == nil && tracker.percent == nil)
    }

    @Test func onlyLongCommandsAreWorthTelling() {
        var tracker = ActivityTracker()
        tracker.longCommand = 30
        let start = Date.now
        _ = tracker.take(.commandStarted, now: start)
        #expect(tracker.take(.commandEnded(exitCode: 0), now: start + 5) == nil)
        _ = tracker.take(.commandStarted, now: start)
        #expect(tracker.take(.commandEnded(exitCode: 0), now: start + 95) == .init(activity: .done, message: "After 1 min, 35 sec"))
        _ = tracker.take(.commandStarted, now: start)
        #expect(tracker.take(.commandEnded(exitCode: 2), now: start + 40)?.activity == .failed)
        _ = tracker.take(.commandStarted, now: start)
        #expect(tracker.take(.commandEnded(exitCode: 130), now: start + 40) == nil)
        // A prompt that is only redrawn ends nothing.
        #expect(tracker.take(.commandEnded(exitCode: 0), now: start + 99) == nil)
    }

    @Test func textFromAProgramCannotPretend() {
        #expect(ActivityTracker.plain("ok\u{202E}gnp.exe\nnow\u{7}") == "okgnp.exe now")
        #expect(ActivityTracker.plain("اكتمل البناء") == "اكتمل البناء")
    }
}

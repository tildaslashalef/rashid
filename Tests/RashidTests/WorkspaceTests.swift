import AppKit
import RashidCore
import Testing
@testable import Rashid

/// Panes that run cat, without a window.
@Suite struct WorkspaceTests {
    init() { _ = NSApplication.shared }

    private func workspace(tabs: Int = 1, undoTime: TimeInterval = 30) throws -> Workspace {
        let workspace = Workspace()
        workspace.launch = { _ in .init(program: "/bin/cat", arguments: ["cat"], environment: ["TERM": "xterm-256color"], directory: "/private/tmp") }
        workspace.undoTime = undoTime
        for _ in 0..<tabs { _ = try #require(workspace.newTab()) }
        return workspace
    }

    private func wait(_ what: Comment, until done: () -> Bool) async throws {
        for _ in 0..<200 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record(what)
    }

    /// What was in a window goes on until it can't be brought back.
    @Test func theLastTabCanBeBroughtBack() async throws {
        let workspace = try workspace()
        var timesAway = 0
        workspace.putAway = { timesAway += 1 }
        let tab = try #require(workspace.selected), pane = tab.active
        workspace.close(tab)
        #expect(workspace.tabs.isEmpty && timesAway == 1 && workspace.canUndoClose)
        try await Task.sleep(for: .milliseconds(100))
        #expect(pane.session.isRunning)
        workspace.undoClose()
        #expect(workspace.selected === tab && workspace.active === pane && pane.session.isRunning && !workspace.canUndoClose)
        workspace.closeEverything()
    }

    @Test func whatIsNotWantedBackEnds() async throws {
        let workspace = try workspace(undoTime: 0.1)
        let pane = try #require(workspace.active)
        workspace.close(pane)
        #expect(pane.session.isRunning)
        try await wait("its end") { !pane.session.isRunning }
        #expect(!workspace.canUndoClose)
    }

    /// The end of the last tab doesn't end what was closed before it.
    @Test func whatWasClosedBeforeIsKept() async throws {
        let workspace = try workspace(tabs: 2)
        var timesAway = 0
        workspace.putAway = { timesAway += 1 }
        let first = workspace.tabs[0], second = workspace.tabs[1]
        workspace.close(first)
        second.active.session.terminate()
        try await wait("the last tab to go") { workspace.tabs.isEmpty }
        #expect(timesAway == 1 && first.active.session.isRunning)
        workspace.undoClose()
        #expect(workspace.tabs.count == 1 && workspace.selected === first)
        workspace.closeEverything()
    }

    @Test func aPaneComesBackToItsPlace() throws {
        let workspace = try workspace()
        workspace.split(.row)
        let tab = try #require(workspace.selected), tree = tab.tree, second = tab.active
        workspace.close(second)
        #expect(tab.panes.count == 1 && tab.active !== second)
        workspace.undoClose()
        #expect(tab.tree == tree && tab.active === second)
        // The newest first.
        let other = try #require(workspace.newTab())
        workspace.close(second)
        workspace.close(other)
        workspace.undoClose()
        #expect(workspace.tabs.contains { $0 === other } && tab.panes.count == 1)
        workspace.undoClose()
        #expect(tab.panes.count == 2)
        workspace.closeEverything()
    }

    @Test func aPaneMovesWithItsProgram() throws {
        let here = try workspace(), there = try workspace()
        here.split(.column)
        let pane = try #require(here.active), target = try #require(there.selected)
        here.move(pane, to: target, in: there)
        #expect(here.selected?.panes.count == 1 && target.active === pane && pane.workspace === there && pane.session.isRunning)
        there.moveToNewTab(pane)
        #expect(there.tabs.count == 2 && there.selected?.active === pane && target.panes.count == 1)
        for workspace in [here, there] { workspace.closeEverything() }
    }

    /// Nothing is drawn for a pane out of sight, and its activity still shows.
    @Test func aHiddenPaneIsFollowed() async throws {
        let workspace = Workspace()
        workspace.launch = { _ in
            .init(program: "/bin/sh", arguments: ["sh", "-c", "read a; echo first; read a; echo second; printf '\\033]9;4;3\\007'; read a"], environment: ["TERM": "xterm-256color"], directory: "/private/tmp")
        }
        let pane = try #require(workspace.newTab()).active
        #expect(!pane.view.isShown)
        for word in ["first", "second"] {
            pane.session.type("\r")
            try await wait("the output") { pane.session.allText.contains(word) }
        }
        try await wait("its activity") { pane.activity == .working }
        #expect(pane.view.screen.rows.isEmpty)
        pane.view.refresh()
        #expect(!pane.view.screen.rows.isEmpty)
        workspace.closeEverything()
    }
}

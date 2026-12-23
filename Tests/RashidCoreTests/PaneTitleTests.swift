import Testing
@testable import RashidCore

@Suite struct PaneTitleTests {
    @Test func aFolderAtTheEndOfATitleGoes() {
        #expect(PaneTitle.without(folder: "~", in: "sleep 100 ~") == "sleep 100")
        #expect(PaneTitle.without(folder: "~/Code/rashid", in: "make check ~/C/rashid") == "make check")
        #expect(PaneTitle.without(folder: "~/Code/rashid", in: "make ~/Code/rashid") == "make")
        #expect(PaneTitle.without(folder: "/private/tmp/متجر", in: "vim a.txt /p/t/متجر") == "vim a.txt")
    }

    @Test func anythingElseStays() {
        #expect(PaneTitle.without(folder: "~/Code/rashid", in: "ls ~/Code") == "ls ~/Code")
        #expect(PaneTitle.without(folder: "~/Code/rashid", in: "ls ~/x/rashid") == "ls ~/x/rashid")
        #expect(PaneTitle.without(folder: "~", in: "~") == "~")
        #expect(PaneTitle.without(folder: "", in: "vim notes") == "vim notes")
    }
}

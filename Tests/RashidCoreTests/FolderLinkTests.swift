import Foundation
import Testing
@testable import RashidCore

@Suite struct FolderLinkTests {
    private func path(_ text: String) -> String? { URL(string: text).flatMap { FolderLink($0, home: "/Users/me")?.path } }

    @Test func aLinkNamesAFolder() {
        #expect(path("rashid://open?path=/Users/me/my%20project") == "/Users/me/my project")
        #expect(path("rashid://open?path=~/%D9%85%D8%B4%D8%B1%D9%88%D8%B9") == "/Users/me/مشروع")
        #expect(path("rashid://open?path=/tmp/a/../../etc") == "/etc")
        #expect(FolderLink.url(to: "/tmp/a & b").flatMap { FolderLink($0)?.path } == "/tmp/a & b")
    }

    @Test(arguments: ["rashid://run?path=/tmp", "rashid://open?path=/tmp&command=ls", "rashid://open?command=ls", "rashid://open/tmp", "rashid://open", "https://open?path=/tmp",
                      "rashid://open?path=tmp", "rashid://open?path=/tmp%0Als", "rashid://open?path=/tmp/%E2%80%AEgpj", "rashid://open?path=~other/x"])
    func anythingElseIsRefused(text: String) { #expect(path(text) == nil) }
}

import Foundation
import Testing
@testable import RashidCore

@Suite struct SettingsTextTests {
    @Test func whatRashidDoesNotKnowStays() throws {
        var text = try #require(SettingsText(Data(#"{"later.setting": [1, 2], "arabic.scale": 1.3}"#.utf8)))
        text.set(1.22, for: "arabic.scale")
        text.set(true, for: "general.reopensWindows")
        text.set("Kawkab Mono", for: "arabic.fontFamily")
        text.set(10_000, for: "terminal.scrollback")
        #expect(String(decoding: text.data, as: UTF8.self) == """
        {
          "arabic.fontFamily" : "Kawkab Mono",
          "arabic.scale" : 1.22,
          "general.reopensWindows" : true,
          "later.setting" : [
            1,
            2
          ],
          "terminal.scrollback" : 10000
        }

        """)
        let again = try #require(SettingsText(text.data))
        #expect(again.values["arabic.scale"] as? Double == 1.22)
        #expect(again.values["terminal.scrollback"] as? Int == 10_000)
    }

    @Test func aBrokenFileIsNotTaken() {
        #expect(SettingsText(Data("{\"a\": 1,".utf8)) == nil)
        #expect(SettingsText(Data("[1]".utf8)) == nil)
        #expect(SettingsText(Data(" \n".utf8))?.values.isEmpty == true)
    }
}

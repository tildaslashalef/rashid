import Foundation
import Testing
@testable import RashidCore

@Suite struct LinkSafetyTests {
    /// Programs write this Mac's name as they like.
    @Test func aFileLinkOfThisMacIsKnown() {
        for host in ["", "localhost", "Studio", "studio", "STUDIO.local", "studio.local"] {
            #expect(LinkSafety.isThisMac(host, name: "Studio.local"), "\(host)")
            #expect(LinkSafety.isThisMac(host, name: "studio"), "\(host)")
        }
        #expect(LinkSafety.isThisMac(LinkSafety.hostName) && LinkSafety.isThisMac(LinkSafety.hostName.lowercased()))
    }

    @Test func anotherMachineIsNot() {
        for host in ["studio2", "other.local", "studio.example.com", ".local"] { #expect(!LinkSafety.isThisMac(host, name: "Studio.local"), "\(host)") }
        #expect(!LinkSafety.isThisMac("studio", name: ""))
        #expect(!LinkSafety.isThisMac(".local", name: ""))
    }
}

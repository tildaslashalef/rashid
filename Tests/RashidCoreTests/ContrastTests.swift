import Testing
@testable import RashidCore

@Suite struct ContrastTests {
    let paper = RGB(250, 252, 253), ink = RGB(25, 30, 34)

    @Test func paleTextOnALightBackgroundIsDarkened() {
        let pale = RGB(235, 219, 178)
        let result = Contrast(minimum: 3, towards: ink).readable(pale, on: paper)
        #expect(Contrast.ratio(pale, paper) < 1.5)
        #expect(Contrast.ratio(result, paper) >= 3)
        // It is still yellowish.
        #expect(result.r > result.b)
    }

    @Test func readableAndHiddenTextIsLeftAlone() {
        let contrast = Contrast(minimum: 3, towards: ink)
        #expect(contrast.readable(RGB(160, 30, 30), on: paper) == RGB(160, 30, 30))
        #expect(contrast.readable(paper, on: paper) == paper)
        #expect(Contrast(minimum: 1, towards: ink).readable(RGB(235, 219, 178), on: paper) == RGB(235, 219, 178))
    }
}

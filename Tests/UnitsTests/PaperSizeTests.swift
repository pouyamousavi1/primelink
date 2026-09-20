import Testing
import Foundation
@testable import Units

@Suite("Paper sizes")
struct PaperSizeTests {

    @Test("dimensions come from the millimetre truth, not rounded points")
    func exactDimensions() {
        // A4 is 210 x 297 mm, which is 595.2756 x 841.8898 pt — not 595 x 842.
        let a4 = PaperSize.a4.portraitPoints
        #expect(abs(a4.width.value - 595.2756) < 0.001)
        #expect(abs(a4.height.value - 841.8898) < 0.001)
    }

    @Test("the several spellings of A4 in the wild all classify")
    func classifiesRealWorldA4() {
        // Word writes 595.276 x 841.89; other tools write 595 x 842.
        #expect(PaperSize.classify(PointSize(width: 595.276, height: 841.89)) == .a4)
        #expect(PaperSize.classify(PointSize(width: 595, height: 842)) == .a4)
        #expect(PaperSize.classify(PointSize(width: 595.2756, height: 841.8898)) == .a4)
    }

    @Test("orientation does not affect classification")
    func orientationAgnostic() {
        #expect(PaperSize.classify(PointSize(width: 842, height: 595)) == .a4)
        #expect(PaperSize.classify(PointSize(width: 1191, height: 842)) == .a3)
    }

    @Test("A5 and A6 do not collide despite the generous tolerance")
    func smallSizesStayDistinct() {
        #expect(PaperSize.classify(PaperSize.a5.portraitPoints) == .a5)
        #expect(PaperSize.classify(PaperSize.a6.portraitPoints) == .a6)
    }

    @Test("an unrecognised size returns nil rather than a guess")
    func refusesToGuess() {
        #expect(PaperSize.classify(PointSize(width: 500, height: 700)) == nil)
        #expect(PaperSize.classify(PointSize(width: 0, height: 0)) == nil)
    }

    @Test("booklet sheets are looked up by keyword, not display name")
    func bookletSheetLookup() {
        #expect(PaperSize.a4.doubledForBooklet == .a3)
        #expect(PaperSize.a5.doubledForBooklet == .a4)
        #expect(PaperSize.a6.doubledForBooklet == .a5)
        #expect(PaperSize.b5.doubledForBooklet == .b4)
        #expect(PaperSize.letter.doubledForBooklet == .ledger)

        // No stock sheet is twice these.
        #expect(PaperSize.a3.doubledForBooklet == nil)
        #expect(PaperSize.ledger.doubledForBooklet == nil)
        #expect(PaperSize.legal.doubledForBooklet == nil)
        #expect(PaperSize.sra3.doubledForBooklet == nil)
    }

    @Test("renaming a size for readability must not break the lookup")
    func lookupSurvivesRenaming() {
        // The previous implementation switched on the display name, so this
        // would have returned nil.
        let renamed = PaperSize(
            name: "A4 (210 x 297 mm)",
            ippKeyword: PaperSize.a4.ippKeyword,
            ippSize: PaperSize.a4.ippSize)
        #expect(renamed.doubledForBooklet == .a3)
    }

    @Test("the picker offers only sizes that have a sheet")
    func finishedSizesAllHaveSheets() {
        let offered = PaperSize.bookletFinishedSizes
        #expect(offered.allSatisfy { $0.doubledForBooklet != nil })
        #expect(offered.contains { $0 == .a4 })
        #expect(offered.contains { $0 == .a5 })
        #expect(!offered.contains { $0 == .a3 })
    }

    @Test("A4 doubles to A3 exactly; A5 on A4 carries the ISO surplus")
    func doublingExactness() {
        let a4 = PaperSize.a4.portraitPoints
        let a3 = PaperSize.a3.portraitPoints
        #expect(abs(2 * a4.width.value - a3.height.value) < 0.01, "A4 doubled is exactly A3")

        let a5 = PaperSize.a5.portraitPoints
        let surplus = a4.height.value - 2 * a5.width.value
        #expect(surplus > 2 && surplus < 4, "expected ~2.8 pt (1 mm) of surplus, got \(surplus)")
    }
}

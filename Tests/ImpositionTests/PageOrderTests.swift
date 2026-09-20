import Testing
import Units
@testable import Imposition

@Suite("Saddle-stitch page order")
struct PageOrderTests {

    @Test("the worked 8-page case matches the physical fold")
    func eightPages() {
        // Outermost sheet first. Reading the folded result must give 1..8 with
        // 4|5 as the centre spread.
        #expect(Imposer.pageOrder(paddedPageCount: 8, sheetIndex: 0, side: .front) == (left: 8, right: 1))
        #expect(Imposer.pageOrder(paddedPageCount: 8, sheetIndex: 0, side: .back)  == (left: 2, right: 7))
        #expect(Imposer.pageOrder(paddedPageCount: 8, sheetIndex: 1, side: .front) == (left: 6, right: 3))
        #expect(Imposer.pageOrder(paddedPageCount: 8, sheetIndex: 1, side: .back)  == (left: 4, right: 5))
    }

    @Test("the worked 12-page case")
    func twelvePages() {
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 0, side: .front) == (left: 12, right: 1))
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 0, side: .back)  == (left: 2, right: 11))
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 1, side: .front) == (left: 10, right: 3))
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 1, side: .back)  == (left: 4, right: 9))
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 2, side: .front) == (left: 8, right: 5))
        #expect(Imposer.pageOrder(paddedPageCount: 12, sheetIndex: 2, side: .back)  == (left: 6, right: 7))
    }

    @Test("every cell pair sums to N'+1 — catches nearly every off-by-one")
    func pairsSumToNPlusOne() {
        for n in stride(from: 4, through: 400, by: 4) {
            for i in 0 ..< (n / 4) {
                for side in [SheetSide.front, .back] {
                    for binding in [BindingDirection.leftToRight, .rightToLeft] {
                        let p = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side, binding: binding)
                        #expect(p.left + p.right == n + 1,
                                "N'=\(n) sheet=\(i) \(side) \(binding): \(p.left)+\(p.right)")
                    }
                }
            }
        }
    }

    @Test("odd pages sit on the right for left-to-right binding, left for right-to-left")
    func oddPageSide() {
        for n in stride(from: 4, through: 200, by: 4) {
            for i in 0 ..< (n / 4) {
                for side in [SheetSide.front, .back] {
                    let ltr = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side, binding: .leftToRight)
                    #expect(ltr.right % 2 == 1, "N'=\(n) sheet=\(i) \(side): right page \(ltr.right) should be odd")
                    #expect(ltr.left % 2 == 0, "N'=\(n) sheet=\(i) \(side): left page \(ltr.left) should be even")

                    let rtl = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side, binding: .rightToLeft)
                    #expect(rtl.left % 2 == 1)
                    #expect(rtl.right % 2 == 0)
                }
            }
        }
    }

    @Test("right-to-left is the horizontal mirror of left-to-right")
    func rtlMirrorsLtr() {
        for n in stride(from: 4, through: 100, by: 4) {
            for i in 0 ..< (n / 4) {
                for side in [SheetSide.front, .back] {
                    let a = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side, binding: .leftToRight)
                    let b = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side, binding: .rightToLeft)
                    #expect(a.left == b.right && a.right == b.left)
                }
            }
        }
    }

    @Test("each page appears exactly once across a whole signature")
    func everyPageExactlyOnce() {
        for n in stride(from: 4, through: 200, by: 4) {
            var seen: [Int: Int] = [:]
            for i in 0 ..< (n / 4) {
                for side in [SheetSide.front, .back] {
                    let p = Imposer.pageOrder(paddedPageCount: n, sheetIndex: i, side: side)
                    seen[p.left, default: 0] += 1
                    seen[p.right, default: 0] += 1
                }
            }
            #expect(seen.count == n, "N'=\(n): covered \(seen.count) distinct pages")
            #expect(seen.values.allSatisfy { $0 == 1 }, "N'=\(n): some page placed more than once")
            #expect(seen.keys.min() == 1 && seen.keys.max() == n)
        }
    }

    @Test("the innermost sheet always carries the centre spread")
    func innermostIsCentreSpread() {
        for n in stride(from: 4, through: 200, by: 4) {
            let innermost = n / 4 - 1
            let back = Imposer.pageOrder(paddedPageCount: n, sheetIndex: innermost, side: .back)
            #expect(back.left == n / 2, "N'=\(n): centre spread left should be \(n / 2), got \(back.left)")
            #expect(back.right == n / 2 + 1)
        }
    }
}

@Suite("Signature splitting")
struct SignatureSplittingTests {

    @Test("a document inside the limit is one booklet")
    func singleSignature() {
        let s = Imposer.splitSignatures(pageCount: 40, maxSheetsPerSignature: 15)
        #expect(s.count == 1)
        #expect(s[0].sheetCount == 10)
        #expect(s[0].firstPage == 1 && s[0].lastPage == 40)
        #expect(s[0].blankCount == 0)
    }

    @Test("17 sheets split evenly as 9 + 8, not 15 + 2")
    func balancedSplit() {
        // 17 sheets = 68 pages.
        let s = Imposer.splitSignatures(pageCount: 68, maxSheetsPerSignature: 15)
        #expect(s.count == 2)
        #expect(s.map(\.sheetCount) == [9, 8])
        #expect(s.reduce(0) { $0 + $1.sheetCount } == 17)
    }

    @Test("sheets are distributed as evenly as the limit allows")
    func evenDistribution() {
        for pages in stride(from: 4, through: 600, by: 4) {
            for limit in [5, 10, 15, 25, 30] {
                let s = Imposer.splitSignatures(pageCount: pages, maxSheetsPerSignature: limit)
                let counts = s.map(\.sheetCount)
                #expect(counts.allSatisfy { $0 <= limit },
                        "pages=\(pages) limit=\(limit) produced \(counts)")
                #expect((counts.max()! - counts.min()!) <= 1,
                        "pages=\(pages) limit=\(limit) unbalanced: \(counts)")
                #expect(counts.reduce(0, +) == (pages + 3) / 4)
            }
        }
    }

    @Test("padding never exceeds three blanks and always lands at the tail")
    func paddingIsMinimalAndTrailing() {
        for pages in 1 ... 300 {
            let s = Imposer.splitSignatures(pageCount: pages, maxSheetsPerSignature: 15)
            let total = s.reduce(0) { $0 + $1.blankCount }
            #expect(total <= 3, "pages=\(pages) needed \(total) blanks")
            #expect(s.last!.lastPage - total == pages)
            // Only the final signature may contain blanks.
            #expect(s.dropLast().allSatisfy { $0.blankCount == 0 },
                    "pages=\(pages): a non-final signature contains blanks")
        }
    }

    @Test("signature page ranges are contiguous and gapless")
    func contiguousRanges() {
        let s = Imposer.splitSignatures(pageCount: 250, maxSheetsPerSignature: 15)
        #expect(s.first!.firstPage == 1)
        for (a, b) in zip(s, s.dropFirst()) {
            #expect(b.firstPage == a.lastPage + 1)
        }
    }

    @Test("an empty document yields no signatures")
    func emptyDocument() {
        #expect(Imposer.splitSignatures(pageCount: 0, maxSheetsPerSignature: 15).isEmpty)
    }

    @Test("a one-page document still becomes one sheet of four")
    func onePage() {
        let s = Imposer.splitSignatures(pageCount: 1, maxSheetsPerSignature: 15)
        #expect(s.count == 1)
        #expect(s[0].sheetCount == 1)
        #expect(s[0].blankCount == 3)
    }
}

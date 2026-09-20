import Testing
import Foundation
import Units
@testable import Imposition

private let a4 = PaperSize.a4.portraitPoints

@Suite("Several pages on one sheet")
struct NUpTests {

    @Test("the counts the printer's manual lists are all supported")
    func supportedCounts() {
        #expect(NUpImposer.supportedCounts == [1, 2, 4, 6, 9, 16])
        for count in NUpImposer.supportedCounts {
            let grid = NUpImposer.grid(for: count)
            #expect(grid.columns * grid.rows >= count,
                    "\(count)-up needs at least \(count) cells, got \(grid)")
        }
    }

    @Test("every source page is placed exactly once, in order")
    func everyPagePlacedOnce() {
        for perSheet in NUpImposer.supportedCounts {
            let pages = Array(repeating: a4, count: 17)
            let plan = NUpImposer.plan(
                sourcePages: pages, sheetBox: a4,
                options: .init(perSheet: perSheet))

            let placed = plan.pages.flatMap(\.placements).compactMap(\.sourcePage)
            #expect(placed == Array(1 ... 17),
                    "\(perSheet)-up placed \(placed.count) pages in the wrong order or count")
            #expect(plan.pages.count == Int(ceil(17.0 / Double(perSheet))))
        }
    }

    @Test("two portrait pages turn the sheet landscape, so neither is squeezed")
    func twoUpTurnsTheSheet() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 4),
            sheetBox: a4, options: .init(perSheet: 2))

        #expect(plan.pageBox.isLandscape,
                "two portrait pages side by side need a landscape sheet")
        // Each page should keep close to half the sheet, not a quarter.
        let scale = plan.pages[0].placements[0].pageScale
        #expect(scale > 0.65 && scale < 0.75, "expected roughly 0.7, got \(scale)")
    }

    @Test("four-up keeps the sheet portrait and halves in both directions")
    func fourUpStaysPortrait() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 4),
            sheetBox: a4, options: .init(perSheet: 4))
        #expect(plan.grid == (columns: 2, rows: 2))
        let scale = plan.pages[0].placements[0].pageScale
        #expect(scale > 0.45 && scale < 0.52, "expected roughly 0.49, got \(scale)")
    }

    @Test("nothing is placed outside the sheet")
    func staysOnTheSheet() {
        for perSheet in NUpImposer.supportedCounts {
            let pages = Array(repeating: a4, count: perSheet)
            let plan = NUpImposer.plan(
                sourcePages: pages, sheetBox: a4, options: .init(perSheet: perSheet))
            let w = plan.pageBox.width.value, h = plan.pageBox.height.value

            for placement in plan.pages.flatMap(\.placements) {
                let pw = a4.width.value, ph = a4.height.value
                for (x, y) in [(0.0, 0.0), (pw, 0.0), (0.0, ph), (pw, ph)] {
                    let p = placement.transform.apply(x: x, y: y)
                    #expect(p.x >= -0.01 && p.x <= w + 0.01, "\(perSheet)-up: x \(p.x)")
                    #expect(p.y >= -0.01 && p.y <= h + 0.01, "\(perSheet)-up: y \(p.y)")
                }
            }
        }
    }

    @Test("reading order puts page 1 at the top left")
    func readingOrder() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 4),
            sheetBox: a4, options: .init(perSheet: 4, order: .acrossThenDown))

        let cells = plan.pages[0].placements
        let first = cells.first { $0.sourcePage == 1 }!
        let second = cells.first { $0.sourcePage == 2 }!
        let third = cells.first { $0.sourcePage == 3 }!

        #expect(second.cell.x > first.cell.x, "page 2 sits to the right of page 1")
        #expect(abs(second.cell.y - first.cell.y) < 0.01, "and on the same row")
        #expect(third.cell.y < first.cell.y, "page 3 starts the next row down")
    }

    @Test("down-then-across fills columns first")
    func columnOrder() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 4),
            sheetBox: a4, options: .init(perSheet: 4, order: .downThenAcross))
        let cells = plan.pages[0].placements
        let first = cells.first { $0.sourcePage == 1 }!
        let second = cells.first { $0.sourcePage == 2 }!
        #expect(second.cell.y < first.cell.y, "page 2 sits below page 1")
        #expect(abs(second.cell.x - first.cell.x) < 0.01, "in the same column")
    }

    @Test("a short final sheet is not padded with phantom pages")
    func partialLastSheet() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 5),
            sheetBox: a4, options: .init(perSheet: 4))
        #expect(plan.pages.count == 2)
        #expect(plan.pages[0].placements.count == 4)
        #expect(plan.pages[1].placements.count == 1, "the last sheet holds only what is left")
    }

    @Test("one-up is a pass-through that still fits the page")
    func oneUp() {
        let plan = NUpImposer.plan(
            sourcePages: Array(repeating: a4, count: 3),
            sheetBox: a4, options: .init(perSheet: 1, spacing: .zero))
        #expect(plan.pages.count == 3)
        #expect(plan.pages[0].placements.count == 1)
        #expect(abs(plan.pages[0].placements[0].pageScale - 1.0) < 0.001)
    }

    @Test("mixed page sizes each get their own scale here too")
    func mixedSizes() {
        let pages = [a4, PaperSize.a5.portraitPoints, PaperSize.letter.portraitPoints, a4]
        let plan = NUpImposer.plan(
            sourcePages: pages, sheetBox: a4, options: .init(perSheet: 4))
        let scales = plan.pages[0].placements.map(\.pageScale)
        #expect(Set(scales).count > 1, "different sizes must not share one factor")
    }
}

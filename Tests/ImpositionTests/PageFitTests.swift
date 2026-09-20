import Testing
import Foundation
import Units
@testable import Imposition

private let a3 = PaperSize.a3.portraitPoints
private let a4 = PaperSize.a4.portraitPoints
private let a5 = PaperSize.a5.portraitPoints
private let letter = PaperSize.letter.portraitPoints

/// Distance between two mapped points, for measuring a placed page on the sheet.
private func edge(_ t: Transform, _ from: (Double, Double), _ to: (Double, Double)) -> Double {
    let a = t.apply(x: from.0, y: from.1)
    let b = t.apply(x: to.0, y: to.1)
    return ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
}

@Suite("Fitting each page to a chosen finished size")
struct PageFitTests {

    @Test("a Letter document becomes an A4 booklet, scaled down to fit")
    func letterFitsA4() {
        // The case the app refuses outright today.
        let plan = Imposer.plan(
            sourcePages: Array(repeating: letter, count: 8),
            finishedPageBox: a4, sheetBox: a3)

        let scales = Set(plan.sides.flatMap(\.placements).compactMap {
            $0.sourcePage == nil ? nil : $0.pageScale
        })
        #expect(scales.count == 1, "a uniform document should get one scale")
        let scale = scales.first!
        // min(595.276/612, 841.89/792) — limited by width.
        #expect(abs(scale - 0.97267) < 0.0005, "expected ~0.9727, got \(scale)")
        #expect(scale < 1.0, "Letter is wider than A4, so it must shrink")
        #expect(plan.pageBox.width.value == a3.width.value)
    }

    @Test("an A5 document scaled up into an A4 booklet")
    func a5GrowsToA4() {
        let plan = Imposer.plan(
            sourcePages: Array(repeating: a5, count: 4),
            finishedPageBox: a4, sheetBox: a3)
        let scale = plan.sides[0].placements[0].pageScale
        // A5 to A4 is a factor of sqrt(2), limited by height.
        #expect(abs(scale - 1.41429) < 0.001, "expected ~1.414, got \(scale)")
        #expect(scale > 1.0, "upscaling is the point — no 1.0 clamp on this step")
    }

    @Test("a page that already matches is left alone")
    func matchingPageIsUntouched() {
        let plan = Imposer.plan(
            sourcePages: Array(repeating: a4, count: 4),
            finishedPageBox: a4, sheetBox: a3)
        #expect(plan.sides[0].placements.allSatisfy { $0.pageScale == 1.0 })
        #expect(plan.contentScale == 1.0)
    }

    @Test("nothing is ever cropped — the whole page always lands on the sheet")
    func neverCrops() {
        // Every mixture of shapes, including ones far from the target aspect.
        let pages = [letter, a4, a5, a3, PointSize(width: 400, height: 400)]
        let plan = Imposer.plan(
            sourcePages: pages, finishedPageBox: a4, sheetBox: a3)

        let w = plan.pageBox.width.value
        let h = plan.pageBox.height.value
        for side in plan.sides {
            for placement in side.placements {
                guard let number = placement.sourcePage else { continue }
                let box = pages[number - 1]
                let pw = box.width.value, ph = box.height.value
                for (x, y) in [(0.0, 0.0), (pw, 0.0), (0.0, ph), (pw, ph)] {
                    let p = placement.transform.apply(x: x, y: y)
                    #expect(p.x >= -0.01 && p.x <= w + 0.01,
                            "page \(number) corner x \(p.x) left the sheet")
                    #expect(p.y >= -0.01 && p.y <= h + 0.01,
                            "page \(number) corner y \(p.y) left the sheet")
                }
            }
        }
    }

    @Test("aspect ratio is preserved — pages are fitted, never stretched")
    func neverStretches() {
        let pages = [letter, a5, PointSize(width: 300, height: 900)]
        let plan = Imposer.plan(
            sourcePages: pages, finishedPageBox: a4, sheetBox: a3)

        for side in plan.sides {
            for placement in side.placements {
                guard let number = placement.sourcePage else { continue }
                let box = pages[number - 1]
                let pw = box.width.value, ph = box.height.value

                let placedWidth = edge(placement.transform, (0, 0), (pw, 0))
                let placedHeight = edge(placement.transform, (0, 0), (0, ph))
                let sourceRatio = ph / pw
                let placedRatio = placedHeight / placedWidth
                #expect(abs(placedRatio - sourceRatio) < 0.001,
                        "page \(number): ratio \(placedRatio) vs source \(sourceRatio)")
            }
        }
    }

    @Test("a mixed-size document gives each page its own scale")
    func mixedSizesEachGetTheirOwn() {
        // The bug this replaces: one transform was applied to every page, so an
        // off-modal page was scaled by the modal page's factor and pinned to
        // the corner.
        let pages = [a4, a4, a5, a4]
        let plan = Imposer.plan(
            sourcePages: pages, finishedPageBox: a4, sheetBox: a3)

        var byPage: [Int: Double] = [:]
        for placement in plan.sides.flatMap(\.placements) {
            if let n = placement.sourcePage { byPage[n] = placement.pageScale }
        }
        #expect(byPage[1] == 1.0)
        #expect(byPage[2] == 1.0)
        #expect(byPage[4] == 1.0)
        let a5Scale = try! #require(byPage[3])
        #expect(a5Scale > 1.4, "the A5 page must be scaled up on its own terms, got \(a5Scale)")
    }

    @Test("a shape mismatch becomes an even margin, not a crop")
    func mismatchBecomesMargin() {
        let plan = Imposer.plan(
            sourcePages: Array(repeating: letter, count: 4),
            finishedPageBox: a4, sheetBox: a3)
        let placement = plan.sides[0].placements.first { $0.sourcePage != nil }!

        let pw = letter.width.value, ph = letter.height.value
        let placedHeight = edge(placement.transform, (0, 0), (0, ph))
        let cellHeight = a4.height.value          // the finished page is A4 tall

        // Letter is squarer than A4, so fitting by width leaves height spare.
        let slack = cellHeight - placedHeight
        #expect(slack > 60 && slack < 80,
                "expected roughly 71 pt of combined vertical margin, got \(slack)")
        #expect(edge(placement.transform, (0, 0), (pw, 0)) <= a4.width.value + 0.01,
                "the width must not exceed the finished page")
    }

    @Test("the plan records what it fitted to")
    func planRecordsFinishedSize() {
        let plan = Imposer.plan(
            sourcePages: Array(repeating: letter, count: 4),
            finishedPageBox: a4, sheetBox: a3)
        #expect(plan.finishedPageBox == a4)
        #expect(plan.sourcePageBox == letter, "the modal source size is reported too")
    }

    @Test("blank padding pages carry no scale surprise")
    func blanksAreInert() {
        let plan = Imposer.plan(
            sourcePages: Array(repeating: letter, count: 5),
            finishedPageBox: a4, sheetBox: a3)
        let blanks = plan.sides.flatMap(\.placements).filter(\.isBlank)
        #expect(blanks.count == 3)
        #expect(blanks.allSatisfy { $0.pageScale == 1.0 })
    }
}

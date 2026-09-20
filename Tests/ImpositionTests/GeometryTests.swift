import Testing
import Foundation
import Units
@testable import Imposition

private let a4 = PaperSize.a4.portraitPoints
private let a3 = PaperSize.a3.portraitPoints

@Suite("Imposed sheet geometry")
struct GeometryTests {

    @Test("two A4 pages make exactly one A3 sheet, with no scaling at all")
    func a4DoublesToA3Exactly() {
        let plan = Imposer.plan(pageCount: 8, sourcePageBox: a4, sheetBox: a3)

        // The emitted page box is portrait A3, matching the IPP media size so
        // the device never has to rotate or scale.
        #expect(abs(plan.pageBox.width.value - a3.width.value) < 0.01,
                "page box width \(plan.pageBox.width.value) vs A3 \(a3.width.value)")
        #expect(abs(plan.pageBox.height.value - a3.height.value) < 0.01)

        // ISO halving means this is exact. Any deviation is a bug, which is why
        // a measured scale in a test print is a signal rather than noise.
        #expect(plan.contentScale == 1.0)
    }

    @Test("A5 on A4 keeps the page box at exactly A4, absorbing the 1 mm ISO surplus")
    func a5OnA4() {
        let plan = Imposer.plan(pageCount: 4, sourcePageBox: PaperSize.a5.portraitPoints, sheetBox: a4)

        // The page box must equal the media, not twice the page. Two A5 widths
        // are 296 mm against A4's 297, and that millimetre becomes an even
        // margin rather than a page box that disagrees with the paper.
        #expect(abs(plan.pageBox.width.value - a4.width.value) < 0.01)
        #expect(abs(plan.pageBox.height.value - a4.height.value) < 0.01)

        // Never enlarged to close the gap.
        #expect(plan.contentScale == 1.0)

        // The surplus is shared, so each cell holds its A5 page centred.
        let side = plan.sides[0]
        let left = side.placements.first { $0.position == .left }!
        let a5w = PaperSize.a5.portraitPoints.width.value
        let slack = left.cell.width - a5w
        #expect(slack > 0 && slack < 3.0, "expected a small even margin, got \(slack) pt")
    }

    @Test("one PDF page is emitted per sheet side")
    func sideCount() {
        for pages in stride(from: 4, through: 240, by: 4) {
            let plan = Imposer.plan(pageCount: pages, sourcePageBox: a4, sheetBox: a3)
            let sheets = plan.signatures.reduce(0) { $0 + $1.sheetCount }
            #expect(plan.sides.count == sheets * 2, "pages=\(pages)")
            #expect(plan.sides.allSatisfy { $0.placements.count == 2 })
        }
    }

    @Test("every placement lands inside the page box")
    func placementsStayOnTheSheet() {
        let plan = Imposer.plan(pageCount: 16, sourcePageBox: a4, sheetBox: a3)
        let w = plan.pageBox.width.value
        let h = plan.pageBox.height.value
        let pw = a4.width.value
        let ph = a4.height.value
        let tolerance = 0.01

        for side in plan.sides {
            for placement in side.placements {
                for (x, y) in [(0.0, 0.0), (pw, 0.0), (0.0, ph), (pw, ph)] {
                    let p = placement.transform.apply(x: x, y: y)
                    #expect(p.x >= -tolerance && p.x <= w + tolerance,
                            "x \(p.x) outside 0...\(w) on \(side.side) sheet \(side.sheetIndex)")
                    #expect(p.y >= -tolerance && p.y <= h + tolerance,
                            "y \(p.y) outside 0...\(h) on \(side.side) sheet \(side.sheetIndex)")
                }
            }
        }
    }

    @Test("the two halves of a sheet are mirror-symmetric about the fold")
    func cellsAreSymmetricAboutTheFold() {
        let plan = Imposer.plan(pageCount: 4, sourcePageBox: a4, sheetBox: a3)
        let side = plan.sides[0]
        let left = side.placements.first { $0.position == .left }!
        let right = side.placements.first { $0.position == .right }!

        // With no gutter and no creep, the cells abut at the fold line.
        #expect(abs(left.cell.maxX - right.cell.x) < 0.01,
                "cells should meet at the fold: \(left.cell.maxX) vs \(right.cell.x)")
        #expect(abs(left.cell.width - right.cell.width) < 0.01)
        // The fold is the centre of the sheet, which for A4-on-A3 coincides
        // with exactly one A4 width.
        #expect(abs(left.cell.maxX - plan.pageBox.height.value / 2) < 0.01,
                "fold should sit at the sheet centre")
        #expect(abs(left.cell.maxX - a4.width.value) < 0.01,
                "and for A4-on-A3 that is exactly one A4 width")
    }

    @Test("blanks pad the tail, and only the tail")
    func blanksAreTrailing() {
        // 5 pages pads to 8: pages 6, 7, 8 are blank.
        let plan = Imposer.plan(pageCount: 5, sourcePageBox: a4, sheetBox: a3)
        #expect(plan.totalBlanks == 3)

        let placed = plan.sides
            .flatMap(\.placements)
            .compactMap(\.sourcePage)
            .sorted()
        #expect(placed == [1, 2, 3, 4, 5], "only real pages should be placed, got \(placed)")

        let blankCount = plan.sides.flatMap(\.placements).filter(\.isBlank).count
        #expect(blankCount == 3)
    }

    @Test("a shrink-to-safe-area plan scales by the expected 0.972")
    func safeAreaScale() {
        var options = BookletOptions()
        options.safeAreaMargin = BookletOptions.deviceMargin   // 4.1 mm
        let plan = Imposer.plan(pageCount: 4, sourcePageBox: a4, sheetBox: a3, options: options)

        // Limited by the short dimension: (841.89 - 2*11.62) / 841.89
        #expect(abs(plan.contentScale - 0.9724) < 0.001,
                "expected ~0.9724, got \(plan.contentScale)")
        #expect(plan.contentScale < 1.0)
    }

    @Test("4.1 mm is the margin the device actually reports")
    func deviceMarginMatchesThePrinter() {
        // IPP reports media-*-margin-supported = 410, i.e. hundredths of a mm.
        #expect(abs(IPPLength(410).millimetres.value - 4.1) < 0.0001)
        #expect(abs(BookletOptions.deviceMargin.value - 11.6220) < 0.001)
    }
}

@Suite("Creep compensation")
struct CreepTests {

    // The counter-clockwise sheet rotation maps landscape x onto final y, so a
    // shift toward the spine shows up as a change in y after rotation.
    private func spineShift(_ placement: Placement) -> Double {
        placement.transform.apply(x: 0, y: 0).y
    }

    @Test("the outermost sheet is never shifted")
    func outermostHasNoCreep() {
        var options = BookletOptions()
        options.creepEnabled = true
        let plan = Imposer.plan(pageCount: 80, sourcePageBox: a4, sheetBox: a3, options: options)
        let noCreep = Imposer.plan(pageCount: 80, sourcePageBox: a4, sheetBox: a3)   // creep off

        let outerWith = plan.sides.first { $0.sheetIndex == 0 && $0.side == .front }!
        let outerWithout = noCreep.sides.first { $0.sheetIndex == 0 && $0.side == .front }!
        for (a, b) in zip(outerWith.placements, outerWithout.placements) {
            #expect(abs(spineShift(a) - spineShift(b)) < 1e-9,
                    "the outermost sheet should be identical with and without creep")
        }
    }

    @Test("inner sheets shift toward the spine, increasing with depth")
    func innerSheetsShiftTowardSpine() {
        var options = BookletOptions()
        options.creepEnabled = true
        options.maxSheetsPerSignature = 15
        let plan = Imposer.plan(pageCount: 60, sourcePageBox: a4, sheetBox: a3, options: options)

        let fronts = plan.sides
            .filter { $0.side == .front && $0.signatureIndex == 0 }
            .sorted { $0.sheetIndex < $1.sheetIndex }
        #expect(fronts.count == 15)

        // Left cell: the spine is on its right, so it moves in +x (landscape),
        // which the rotation turns into increasing y.
        let leftShifts = fronts.map { spineShift($0.placements.first { $0.position == .left }!) }
        for (a, b) in zip(leftShifts, leftShifts.dropFirst()) {
            #expect(b > a, "left cell should move further toward the spine on each inner sheet")
        }

        // Right cell: the spine is on its left, so it moves the opposite way.
        let rightShifts = fronts.map { spineShift($0.placements.first { $0.position == .right }!) }
        for (a, b) in zip(rightShifts, rightShifts.dropFirst()) {
            #expect(b < a, "right cell should move toward the spine in the opposite direction")
        }
    }

    @Test("total creep across a 15-sheet signature is about 1.4 mm")
    func creepMagnitude() {
        var options = BookletOptions()
        options.creepEnabled = true
        let plan = Imposer.plan(pageCount: 60, sourcePageBox: a4, sheetBox: a3, options: options)
        let fronts = plan.sides
            .filter { $0.side == .front && $0.signatureIndex == 0 }
            .sorted { $0.sheetIndex < $1.sheetIndex }

        let first = spineShift(fronts.first!.placements.first { $0.position == .left }!)
        let last = spineShift(fronts.last!.placements.first { $0.position == .left }!)
        let spreadMM = Points(last - first).millimetres.value

        // 14 sheets of nesting depth at 0.1 mm each.
        #expect(abs(spreadMM - 1.4) < 0.01, "expected ~1.4 mm of creep, got \(spreadMM)")
    }

    @Test("creep stays off for short booklets and switches on past the threshold")
    func autoThreshold() {
        let options = BookletOptions()   // creepEnabled nil => automatic
        #expect(options.creepApplies(sheetCount: 4) == false)
        #expect(options.creepApplies(sheetCount: 8) == false)
        #expect(options.creepApplies(sheetCount: 9) == true)
        #expect(options.creepApplies(sheetCount: 15) == true)
    }
}

@Suite("Passthrough mode, for if the device imposes")
struct PassthroughTests {

    @Test("passthrough reports signatures but emits no imposed sides")
    func passthroughShape() {
        // State the limit rather than relying on the default, so this keeps
        // testing the balanced split and not whatever the default happens to be.
        var options = BookletOptions()
        options.maxSheetsPerSignature = 15
        let plan = Imposer.passthroughPlan(
            pageCount: 68, sourcePageBox: a4, options: options)
        #expect(plan.mode == .passthrough)
        #expect(plan.sides.isEmpty, "passthrough must not impose anything itself")
        #expect(plan.signatures.map(\.sheetCount) == [9, 8])
        #expect(plan.pageBox == a4, "the document is sent unchanged, so the box stays A4")
        #expect(plan.contentScale == 1.0)
    }
}

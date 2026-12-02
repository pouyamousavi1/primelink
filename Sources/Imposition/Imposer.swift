import Foundation
import Units

/// Saddle-stitch imposition. Pure: same inputs, same plan, every time, with no
/// graphics context, file system or network anywhere near it.
public enum Imposer {

    // MARK: - Page order

    /// Which source pages occupy the two halves of one sheet side.
    ///
    /// For `N'` padded pages and sheet `i` counting outward-in from 0, with the
    /// back side expressed in the back's own viewing frame:
    ///
    ///     front:  left = N' - 2i      right = 2i + 1
    ///     back:   left = 2i + 2       right = N' - 2i - 1
    ///
    /// The back row is not the front row continued because turning a sheet over
    /// about its vertical axis puts the physical right half on the left.
    ///
    /// Two invariants worth asserting anywhere this is used: every returned pair
    /// sums to `N' + 1`, and for left-to-right binding the odd page is always on
    /// the right.
    public static func pageOrder(
        paddedPageCount n: Int,
        sheetIndex i: Int,
        side: SheetSide,
        binding: BindingDirection = .leftToRight
    ) -> (left: Int, right: Int) {
        let pair: (left: Int, right: Int)
        switch side {
        case .front: pair = (left: n - 2 * i,     right: 2 * i + 1)
        case .back:  pair = (left: 2 * i + 2,     right: n - 2 * i - 1)
        }
        switch binding {
        case .leftToRight: return pair
        case .rightToLeft: return (left: pair.right, right: pair.left)
        }
    }

    // MARK: - Signature splitting

    /// Divides a document into booklets that each fit the stitcher.
    ///
    /// Sheets are distributed as evenly as the limit allows — 17 sheets at a
    /// limit of 15 becomes 9 + 8, never 15 + 2, because a two-sheet booklet
    /// trailing a full one looks like a mistake. Because whole sheets are
    /// distributed, every signature is automatically a multiple of four pages
    /// and total padding never exceeds three blanks.
    public static func splitSignatures(
        pageCount: Int,
        maxSheetsPerSignature limit: Int
    ) -> [Signature] {
        precondition(limit >= 1, "a signature must hold at least one sheet")
        guard pageCount > 0 else { return [] }

        let totalSheets = (pageCount + 3) / 4
        let count = (totalSheets - 1) / limit + 1   // no overflow at limit == .max
        let base = totalSheets / count
        let remainder = totalSheets % count

        var signatures: [Signature] = []
        var cursor = 1
        for k in 0 ..< count {
            let sheets = base + (k < remainder ? 1 : 0)
            let pages = sheets * 4
            let last = cursor + pages - 1
            let blanks = max(0, min(pages, last - pageCount))
            signatures.append(Signature(
                index: k, sheetCount: sheets,
                firstPage: cursor, lastPage: last, blankCount: blanks
            ))
            cursor = last + 1
        }
        return signatures
    }

    // MARK: - Plans

    /// The plan to use when the device does its own booklet compilation: send
    /// the document untouched and let firmware arrange it. Signatures are still
    /// reported so the interface can say how many booklets to expect.
    public static func passthroughPlan(
        pageCount: Int,
        sourcePageBox: PointSize,
        options: BookletOptions = BookletOptions()
    ) -> ImpositionPlan {
        let signatures = splitSignatures(
            pageCount: pageCount,
            maxSheetsPerSignature: options.maxSheetsPerSignature
        )
        return ImpositionPlan(
            mode: .passthrough,
            pageBox: sourcePageBox,
            sourcePageBox: sourcePageBox,
            finishedPageBox: sourcePageBox,
            signatures: signatures,
            sides: [],
            contentScale: 1.0,
            totalBlanks: signatures.reduce(0) { $0 + $1.blankCount }
        )
    }

    /// The full imposition.
    ///
    /// `sheetBox` is the *media* size in portrait, and it is deliberately a
    /// parameter rather than `2 x finishedPageBox`. Doubling only lands exactly
    /// on a stock size for A4 to A3; A5 is 148 x 210 mm while A4 is 210 x 297 mm,
    /// so two A5 widths make 296 mm, not 297. Deriving the sheet by doubling
    /// would emit a page box 1 mm narrower than the paper, which is exactly the
    /// page-box-versus-media-size mismatch that lets a device silently rescale
    /// the job. The page box must equal the media.
    ///
    /// `sourcePages` carries one box per page rather than a single size, because
    /// each page is fitted to the finished page on its own terms. That is what
    /// makes a mixed-size document come out right, and it is the same operation
    /// as scaling a Letter document to an A4 booklet.
    public static func plan(
        sourcePages: [PointSize],
        finishedPageBox: PointSize,
        sheetBox: PointSize,
        options: BookletOptions = BookletOptions()
    ) -> ImpositionPlan {
        let finished = finishedPageBox.portrait
        let fw = finished.width.value
        let fh = finished.height.value

        // The sheet is used landscape, folded down its vertical centre.
        let sheet = sheetBox.portrait
        let sheetW = sheet.height.value      // landscape width
        let sheetH = sheet.width.value       // landscape height
        let pageBox = sheet

        let pageCount = sourcePages.count
        let signatures = splitSignatures(
            pageCount: pageCount,
            maxSheetsPerSignature: options.maxSheetsPerSignature
        )

        // Each half of the sheet, less the gutter taken from its spine edge.
        let halfGutter = options.gutter.value / 2
        let cellContentWidth = sheetW / 2 - halfGutter
        // Fit the *finished page* into the cell, but never enlarge: where the
        // sheet is slightly more than twice the page (A5 on A4), the surplus
        // becomes a small even margin rather than a stretch.
        let cellScale = min(cellContentWidth / fw, sheetH / fh, 1.0)
        let placedW = fw * cellScale
        let placedH = fh * cellScale

        let safeScale: Double
        if let margin = options.safeAreaMargin?.value, margin > 0 {
            safeScale = min((sheetW - 2 * margin) / sheetW, (sheetH - 2 * margin) / sheetH)
        } else {
            safeScale = 1.0
        }

        let rotate: Transform = {
            switch options.rotation {
            case .counterClockwise:
                return Transform.rotation(quarterTurns: 1)
                    .then(.translation(x: sheetH, y: 0))
            case .clockwise:
                return Transform.rotation(quarterTurns: 3)
                    .then(.translation(x: 0, y: sheetW))
            }
        }()

        let flipBack: Transform = Transform
            .translation(x: -sheetH / 2, y: -sheetW / 2)
            .then(.rotation(quarterTurns: 2))
            .then(.translation(x: sheetH / 2, y: sheetW / 2))

        var sides: [ImposedSide] = []

        for signature in signatures {
            let n = signature.pageCount
            let creepOn = options.creepApplies(sheetCount: signature.sheetCount)
            let caliper = creepOn ? options.creepCaliper.points.value : 0

            let order: [Int] = {
                let outward = Array(0 ..< signature.sheetCount)
                return options.emissionOrder == .outermostFirst ? outward : outward.reversed()
            }()

            for sheetIndex in order {
                for side in [SheetSide.front, SheetSide.back] {
                    let pair = pageOrder(
                        paddedPageCount: n, sheetIndex: sheetIndex,
                        side: side, binding: options.binding
                    )

                    // Inner sheets protrude at the fore edge once folded, so
                    // their content shifts toward the spine in proportion to
                    // nesting depth. The outermost sheet moves not at all.
                    let creep = Double(sheetIndex) * caliper

                    var placements: [Placement] = []
                    for position in [CellPosition.left, CellPosition.right] {
                        let localPage = position == .left ? pair.left : pair.right
                        let absolutePage = signature.firstPage + localPage - 1
                        let sourcePage = absolutePage <= (signature.lastPage - signature.blankCount)
                            ? absolutePage : nil

                        let cellX = position == .left ? 0.0 : sheetW / 2 + halfGutter
                        let cell = Rect(x: cellX, y: 0, width: cellContentWidth, height: sheetH)

                        // Toward the spine: rightwards for the left cell,
                        // leftwards for the right cell.
                        let creepDX = position == .left ? creep : -creep

                        // Fit this page into the finished page. No upper clamp:
                        // an A5 page in an A4 booklet is supposed to grow. Fit
                        // rather than fill, so nothing is ever cropped — a
                        // shape mismatch becomes an even margin instead.
                        let box = sourcePage.map { sourcePages[$0 - 1].portrait } ?? finished
                        let pw = box.width.value
                        let ph = box.height.value
                        let pageScale = (pw > 0 && ph > 0) ? min(fw / pw, fh / ph) : 1.0
                        let insetX = (fw - pw * pageScale) / 2
                        let insetY = (fh - ph * pageScale) / 2

                        let transform = Transform
                            // source page -> finished page, centred
                            .scale(x: pageScale, y: pageScale)
                            .then(.translation(x: insetX, y: insetY))
                            // finished page -> its cell on the landscape sheet
                            .then(.scale(x: cellScale, y: cellScale))
                            .then(.translation(
                                x: cell.x + (cell.width - placedW) / 2 + creepDX,
                                y: cell.y + (cell.height - placedH) / 2
                            ))
                            // optional global shrink about the sheet centre
                            .then(.translation(x: -sheetW / 2, y: -sheetH / 2))
                            .then(.scale(x: safeScale, y: safeScale))
                            .then(.translation(x: sheetW / 2, y: sheetH / 2))
                            .then(rotate)

                        placements.append(Placement(
                            sourcePage: sourcePage,
                            position: position,
                            pageScale: pageScale,
                            cell: cell,
                            transform: side == .back && options.backSideRotate180
                                ? transform.then(flipBack)
                                : transform
                        ))
                    }

                    sides.append(ImposedSide(
                        signatureIndex: signature.index,
                        sheetIndex: sheetIndex,
                        side: side,
                        placements: placements
                    ))
                }
            }
        }

        // The modal source size, for reporting.
        var counts: [PointSize: Int] = [:]
        for box in sourcePages { counts[box.portrait, default: 0] += 1 }
        let modal = counts.max { $0.value < $1.value }?.key ?? finished

        return ImpositionPlan(
            mode: .imposed,
            pageBox: pageBox,
            sourcePageBox: modal,
            finishedPageBox: finished,
            signatures: signatures,
            sides: sides,
            contentScale: cellScale * safeScale,
            totalBlanks: signatures.reduce(0) { $0 + $1.blankCount }
        )
    }

    /// Convenience for a document whose pages are all one size.
    public static func plan(
        pageCount: Int,
        sourcePageBox: PointSize,
        sheetBox: PointSize,
        options: BookletOptions = BookletOptions()
    ) -> ImpositionPlan {
        plan(
            sourcePages: Array(repeating: sourcePageBox, count: max(0, pageCount)),
            finishedPageBox: sourcePageBox,
            sheetBox: sheetBox,
            options: options
        )
    }
}

extension Imposer {
    /// Convenience: classify the source page, look up the sheet it needs, and
    /// plan. Returns nil when the page size is unrecognised or no stock sheet is
    /// twice its size — both cases the caller must surface rather than guess at.
    public static func plan(
        pageCount: Int,
        sourcePageBox: PointSize,
        options: BookletOptions = BookletOptions()
    ) -> ImpositionPlan? {
        guard let source = PaperSize.classify(sourcePageBox),
              let sheet = source.doubledForBooklet
        else { return nil }
        return plan(
            pageCount: pageCount,
            sourcePageBox: source.portraitPoints,
            sheetBox: sheet.portraitPoints,
            options: options
        )
    }
}

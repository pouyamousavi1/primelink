import Foundation
import CoreGraphics
import Imposition
import Units

/// Generates the Milestone 0 test pages.
///
/// Every mark on these pages exists to answer one specific question with a
/// ruler and a glance, because several device behaviours cannot be read out of
/// any manual or attribute list:
///
///   · Words "TOP"/"BOTTOM" rather than relying on the numeral, since 1, 6, 8
///     and 9 all read plausibly upside down.
///   · A solid square top-left and an open circle top-right, which differ under
///     mirroring — a rotation-only check cannot catch a flip.
///   · Registration crosses inset exactly 10 mm, so a ruler decides whether
///     anything scaled instead of it being a judgement call.
///   · A label naming where the page is expected to land, so page order is
///     verified without having to hold the imposition in mind.
public enum CalibrationSheets {

    /// Millimetres to points. A function, not a stored closure, so it is
    /// concurrency-safe as a static member under Swift 6.
    private static func mm(_ v: Double) -> Double { Millimetres(v).points.value }

    public static func numberedPages(
        count: Int,
        pageSize: PointSize,
        labels: [Int: String] = [:],
        note: String = "",
        to outputURL: URL
    ) throws -> URL {
        var mediaBox = pageSize.cgRect
        guard let ctx = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFWriteError.cannotCreateOutput(outputURL)
        }

        for page in 1 ... count {
            ctx.beginPDFPage(nil)
            draw(page: page, of: count, size: pageSize,
                 label: labels[page], note: note, in: ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return outputURL
    }

    private static func draw(
        page: Int, of total: Int,
        size: PointSize,
        label: String?,
        note: String,
        in ctx: CGContext
    ) {
        let w = size.width.value
        let h = size.height.value
        let inset = mm(10)

        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // The 10 mm frame. If the printer clips its unprintable 4.1 mm border,
        // this line survives; if something scaled, its measured inset will not
        // be 10 mm.
        let frame = CGRect(x: inset, y: inset, width: w - 2 * inset, height: h - 2 * inset)
        Draw.stroke(frame, in: ctx, width: 0.75)

        // Registration crosses at the frame corners, 5 mm arms.
        for p in [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                  CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY)] {
            Draw.cross(at: p, arm: mm(5), in: ctx, width: 0.75)
        }

        // Ruler along the bottom and left, ticked every 10 mm and labelled every
        // 50 mm, so scaling can be measured rather than estimated.
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0.35, alpha: 1))
        ctx.setLineWidth(0.4)
        var d = 0.0
        while mm(d) <= w - inset {
            let x = inset + mm(d)
            let long = d.truncatingRemainder(dividingBy: 50) == 0
            ctx.move(to: CGPoint(x: x, y: inset))
            ctx.addLine(to: CGPoint(x: x, y: inset + mm(long ? 6 : 3)))
            if long && d > 0 {
                Draw.text("\(Int(d))", size: 6, at: CGPoint(x: x, y: inset + mm(7)),
                          in: ctx, align: .center, gray: 0.35)
            }
            d += 10
        }
        d = 0
        while mm(d) <= h - inset {
            let y = inset + mm(d)
            let long = d.truncatingRemainder(dividingBy: 50) == 0
            ctx.move(to: CGPoint(x: inset, y: y))
            ctx.addLine(to: CGPoint(x: inset + mm(long ? 6 : 3), y: y))
            d += 10
        }
        ctx.strokePath()
        ctx.restoreGState()

        // Orientation marks: solid square top-left, open circle top-right. These
        // two differ under a mirror, which a rotation check alone would miss.
        let markSize = mm(9)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: frame.minX + mm(4), y: frame.maxY - mm(4) - markSize,
                        width: markSize, height: markSize))
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: frame.maxX - mm(4) - markSize,
                                     y: frame.maxY - mm(4) - markSize,
                                     width: markSize, height: markSize))
        ctx.restoreGState()
        Draw.text("square = TOP LEFT", size: 7,
                  at: CGPoint(x: frame.minX + mm(4), y: frame.maxY - mm(6) - markSize - mm(4)),
                  in: ctx, gray: 0.4)
        Draw.text("circle = TOP RIGHT", size: 7,
                  at: CGPoint(x: frame.maxX - mm(4), y: frame.maxY - mm(6) - markSize - mm(4)),
                  in: ctx, align: .right, gray: 0.4)

        // Words, not just the numeral.
        Draw.text("TOP", size: 26, at: CGPoint(x: w / 2, y: h - mm(22)),
                  in: ctx, align: .center, bold: true)
        Draw.text("BOTTOM", size: 26, at: CGPoint(x: w / 2, y: mm(18)),
                  in: ctx, align: .center, bold: true)

        // The page number, large enough to read across a desk.
        Draw.text("\(page)", size: min(w, h) * 0.42,
                  at: CGPoint(x: w / 2, y: h / 2 - min(w, h) * 0.15),
                  in: ctx, align: .center, bold: true)

        Draw.text("page \(page) of \(total)", size: 13,
                  at: CGPoint(x: w / 2, y: h * 0.70), in: ctx, align: .center)
        if let label {
            Draw.text(label, size: 12, at: CGPoint(x: w / 2, y: h * 0.66),
                      in: ctx, align: .center, gray: 0.15)
        }
        Draw.text("frame is inset exactly 10 mm · ticks every 10 mm", size: 8,
                  at: CGPoint(x: w / 2, y: h * 0.33), in: ctx, align: .center, gray: 0.4)
        if !note.isEmpty {
            Draw.text(note, size: 8, at: CGPoint(x: w / 2, y: h * 0.30),
                      in: ctx, align: .center, gray: 0.4)
        }
    }

    /// Where each page is expected to land, derived from the imposer rather than
    /// written by hand, so the labels cannot drift from the real page order.
    public static func expectedLabels(
        pageCount: Int,
        options: BookletOptions = BookletOptions()
    ) -> [Int: String] {
        let plan = Imposer.splitSignatures(
            pageCount: pageCount, maxSheetsPerSignature: options.maxSheetsPerSignature)
        var labels: [Int: String] = [:]
        for signature in plan {
            for sheet in 0 ..< signature.sheetCount {
                for side in [SheetSide.front, .back] {
                    let pair = Imposer.pageOrder(
                        paddedPageCount: signature.pageCount,
                        sheetIndex: sheet, side: side, binding: options.binding)
                    for (position, local) in [(CellPosition.left, pair.left), (.right, pair.right)] {
                        let absolute = signature.firstPage + local - 1
                        guard absolute <= pageCount else { continue }
                        let booklet = plan.count > 1 ? "booklet \(signature.index + 1), " : ""
                        labels[absolute] = "expect: \(booklet)sheet \(sheet + 1) "
                            + "\(side.rawValue.uppercased()) \(position.rawValue.uppercased())"
                    }
                }
            }
        }
        return labels
    }
}

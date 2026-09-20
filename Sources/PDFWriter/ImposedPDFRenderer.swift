import Foundation
import CoreGraphics
import PDFKit
import Imposition
import Units

public enum PDFWriteError: Error, CustomStringConvertible {
    case cannotOpenSource(URL)
    case cannotCreateOutput(URL)
    case missingPage(Int)
    case passthroughHasNothingToRender

    public var description: String {
        switch self {
        case .cannotOpenSource(let u):   return "cannot open source PDF at \(u.path)"
        case .cannotCreateOutput(let u): return "cannot create output PDF at \(u.path)"
        case .missingPage(let n):        return "source PDF has no page \(n)"
        case .passthroughHasNothingToRender:
            return "this plan is passthrough — send the source document unchanged"
        }
    }
}

/// Applies an `ImpositionPlan` to a source PDF.
///
/// An actor because `PDFDocument`, `PDFPage` and `CGContext` are not `Sendable`;
/// callers hand in URLs and get back a URL, and the non-sendable machinery never
/// crosses a concurrency boundary.
public actor ImposedPDFRenderer {
    public init() {}

    /// Renders a booklet plan sheet-by-sheet straight into a file.
    @discardableResult
    public func render(
        plan: ImpositionPlan,
        source sourceURL: URL,
        to outputURL: URL
    ) throws -> URL {
        guard plan.mode == .imposed else { throw PDFWriteError.passthroughHasNothingToRender }
        return try render(
            pages: plan.sides.map(\.placements),
            pageBox: plan.pageBox,
            source: sourceURL,
            to: outputURL)
    }

    /// Renders an N-up plan.
    @discardableResult
    public func render(
        nUp plan: NUpImposer.Plan,
        source sourceURL: URL,
        to outputURL: URL,
        drawBorders: Bool = false
    ) throws -> URL {
        try render(
            pages: plan.pages.map(\.placements),
            pageBox: plan.pageBox,
            source: sourceURL,
            to: outputURL,
            drawBorders: drawBorders)
    }

    /// The common core: one output page per group of placements.
    ///
    /// Written page-by-page straight to the file rather than accumulated, so a
    /// 125-sheet A3 booklet does not become a multi-gigabyte `Data`.
    @discardableResult
    public func render(
        pages: [[Placement]],
        pageBox: PointSize,
        source sourceURL: URL,
        to outputURL: URL,
        drawBorders: Bool = false
    ) throws -> URL {
        guard let document = PDFDocument(url: sourceURL) else {
            throw PDFWriteError.cannotOpenSource(sourceURL)
        }

        var mediaBox = pageBox.cgRect
        guard let ctx = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFWriteError.cannotCreateOutput(outputURL)
        }

        for placements in pages {
            ctx.beginPage(mediaBox: &mediaBox)
            for placement in placements {
                guard let number = placement.sourcePage else { continue }   // padding blank
                guard let page = document.page(at: number - 1) else {
                    throw PDFWriteError.missingPage(number)
                }
                ctx.saveGState()
                ctx.concatenate(placement.transform.cgTransform)
                // PDFPage.draw renders annotations; CGContextDrawPDFPage does
                // not, which would silently blank a filled form.
                page.draw(with: .cropBox, to: ctx)
                ctx.restoreGState()

                if drawBorders {
                    Draw.stroke(placement.cell.cgRect, in: ctx, width: 0.4, gray: 0.6)
                }
            }
            ctx.endPage()
        }

        ctx.closePDF()
        return outputURL
    }
}

extension CGContext {
    fileprivate func beginPage(mediaBox: inout CGRect) {
        let info = [kCGPDFContextMediaBox as String: CFDataCreate(
            nil,
            withUnsafeBytes(of: mediaBox) { Array($0) },
            MemoryLayout<CGRect>.size
        )!] as CFDictionary
        beginPDFPage(info)
    }
}

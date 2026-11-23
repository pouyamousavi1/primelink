import Foundation
import CoreGraphics
import CoreText
import PDFKit
import Imposition
import Units

extension Imposition.Transform {
    /// The CoreGraphics equivalent. Conversion happens only here, so the
    /// imposition maths itself stays free of any graphics framework.
    public var cgTransform: CGAffineTransform {
        CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
    }
}

extension Imposition.Rect {
    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension PointSize {
    public var cgSize: CGSize { CGSize(width: width.value, height: height.value) }
    public var cgRect: CGRect { CGRect(origin: .zero, size: cgSize) }
}

enum Draw {
    /// Draws a line of text. CoreText directly, so this module needs no AppKit.
    static func text(
        _ string: String,
        size: CGFloat,
        at point: CGPoint,
        in ctx: CGContext,
        align: Align = .left,
        bold: Bool = false,
        gray: CGFloat = 0
    ) {
        let font = CTFontCreateWithName(
            (bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: CGColor(gray: gray, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: string, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        let x: CGFloat
        switch align {
        case .left:   x = point.x
        case .center: x = point.x - bounds.width / 2
        case .right:  x = point.x - bounds.width
        }

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: x, y: point.y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    enum Align { case left, center, right }

    static func stroke(_ rect: CGRect, in ctx: CGContext, width: CGFloat = 0.5, gray: CGFloat = 0) {
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: gray, alpha: 1))
        ctx.setLineWidth(width)
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    /// A registration cross with a known arm length, so a ruler can confirm
    /// whether anything scaled.
    static func cross(at p: CGPoint, arm: CGFloat, in ctx: CGContext, width: CGFloat = 0.5) {
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineWidth(width)
        ctx.move(to: CGPoint(x: p.x - arm, y: p.y))
        ctx.addLine(to: CGPoint(x: p.x + arm, y: p.y))
        ctx.move(to: CGPoint(x: p.x, y: p.y - arm))
        ctx.addLine(to: CGPoint(x: p.x, y: p.y + arm))
        ctx.strokePath()
        ctx.restoreGState()
    }
}

extension Draw {
    /// Preserve every page box when rebuilding a source PDF.
    static func pageInfo(_ page: CGPDFPage) -> CFDictionary {
        let boxes: [(CFString, CGPDFBox)] = [
            (kCGPDFContextMediaBox, .mediaBox), (kCGPDFContextCropBox, .cropBox),
            (kCGPDFContextBleedBox, .bleedBox), (kCGPDFContextTrimBox, .trimBox),
            (kCGPDFContextArtBox, .artBox),
        ]
        var info: [String: Any] = [:]
        for (key, kind) in boxes {
            var box = page.getBoxRect(kind)
            info[key as String] = withUnsafeBytes(of: &box) { Data($0) }
        }
        return info as CFDictionary
    }
}

extension Draw {
    /// PDFKit restores rotation because CoreGraphics page dictionaries omit it.
    static func restoringRotations(_ data: Data, from source: CGPDFDocument) throws -> Data {
        let rotated = (1 ... source.numberOfPages).contains { source.page(at: $0)?.rotationAngle != 0 }
        guard rotated else { return data }
        guard let output = PDFDocument(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        for index in 0 ..< output.pageCount {
            output.page(at: index)?.rotation = Int(source.page(at: index + 1)?.rotationAngle ?? 0)
        }
        guard let result = output.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
        return result
    }
}

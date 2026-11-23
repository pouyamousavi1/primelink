import Foundation
import CoreGraphics
import CoreText

/// Stamps source pages before imposition so the mark follows their content.
public enum Watermark {
    public static func stamp(_ source: URL, text: String, to output: URL) throws {
        guard let document = CGPDFDocument(source as CFURL), document.numberOfPages > 0 else {
            throw PDFWriteError.cannotOpenSource(source)
        }
        guard let context = CGContext(output as CFURL, mediaBox: nil, nil) else {
            throw PDFWriteError.cannotCreateOutput(output)
        }
        for index in 1 ... document.numberOfPages {
            guard let page = document.page(at: index) else { throw PDFWriteError.missingPage(index) }
            let box = page.getBoxRect(.mediaBox)
            context.beginPDFPage(Draw.pageInfo(page))
            context.drawPDFPage(page)
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 100, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: CGColor(gray: 0.5, alpha: 0.15)]))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if bounds.width > 0 {
                let scale = hypot(box.width, box.height) * 0.7 / bounds.width
                context.saveGState()
                context.translateBy(x: box.midX, y: box.midY)
                context.rotate(by: atan2(box.height, box.width))
                context.scaleBy(x: scale, y: scale)
                context.textMatrix = .identity
                context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
                CTLineDraw(line, context)
                context.restoreGState()
            }
            context.endPDFPage()
        }
        context.closePDF()
        if (1 ... document.numberOfPages).contains(where: { document.page(at: $0)?.rotationAngle != 0 }) {
            let data = try Data(contentsOf: output)
            try Draw.restoringRotations(data, from: document).write(to: output)
        }
    }
}

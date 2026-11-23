import Foundation
import CoreGraphics
import CoreText
import Vision

/// Adds an invisible text layer while retaining the scanned page image.
public enum SearchablePDF {
    public static func make(from pdf: Data, languages: [String] = ["en-US"]) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try recognize(pdf, languages: languages)
        }.value
    }

    private static func recognize(_ data: Data, languages: [String]) throws -> Data {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider), document.numberOfPages > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for index in 1 ... document.numberOfPages {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let page = document.page(at: index) else { throw PDFWriteError.missingPage(index) }
                let box = page.getBoxRect(.mediaBox)
                guard box.width > 0, box.height > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let scale: CGFloat = 300 / 72
                let width = Int(ceil(box.width * scale))
                let height = Int(ceil(box.height * scale))
                guard let bitmap = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                    throw CocoaError(.fileReadTooLarge)
                }
                bitmap.setFillColor(gray: 1, alpha: 1)
                bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
                bitmap.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
                bitmap.translateBy(x: -box.minX, y: -box.minY)
                bitmap.drawPDFPage(page)
                guard let image = bitmap.makeImage() else { throw CocoaError(.fileReadCorruptFile) }

                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = languages
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

                context.beginPDFPage(Draw.pageInfo(page))
                context.draw(image, in: box)
                for observation in request.results ?? [] {
                    guard let text = observation.topCandidates(1).first?.string else { continue }
                    let bounds = observation.boundingBox
                    let rect = CGRect(x: box.minX + bounds.minX * box.width,
                                      y: box.minY + bounds.minY * box.height,
                                      width: bounds.width * box.width, height: bounds.height * box.height)
                    drawInvisible(text, in: rect, context: context)
                }
                context.endPDFPage()
            }
        }
        context.closePDF()
        return try Draw.restoringRotations(output as Data, from: document)
    }

    private static func drawInvisible(_ text: String, in rect: CGRect, context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, rect.height, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text, attributes: [.font: font]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / bounds.width, y: rect.height / bounds.height)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -bounds.minX, y: -bounds.minY)
        context.setTextDrawingMode(.invisible)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

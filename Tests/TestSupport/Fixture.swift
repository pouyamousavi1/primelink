import Foundation
import IPPCore
import Capabilities
import CoreGraphics
import CoreText
import AppKit // NSAttributedString.Key.font/.foregroundColor live here, not in Foundation

/// The recorded responses every test builds on, in one place.
///
/// They live once at the package root and are found by walking up from
/// `#filePath` rather than being copied in as SwiftPM resources, so the 195 KB
/// printer recording exists once in the repository instead of being duplicated
/// into each test bundle. This type replaces four near-identical copies of the
/// same helper that had begun to diverge.
public enum Fixture {
    public static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // TestSupport
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
            .appendingPathComponent("Fixtures")
    }

    public static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    // MARK: - Named recordings

    /// A live Get-Printer-Attributes reply from the PrimeLink C9065.
    public static let printerAttributesResponse = "get-printer-attributes.response.bin"
    /// The request that produced it, for testing the encoder.
    public static let printerAttributesRequest = "get-printer-attributes.request.bin"
    /// The scanner's own capability document, over eSCL.
    public static let scannerCapabilities = "scanner-capabilities.xml"
    /// A reply that does not follow RFC 8010, captured when the printer refused
    /// a multi-value `overrides`.
    public static let degenerateUnsupportedReply = "degenerate-unsupported-reply.bin"

    // MARK: - Parsed conveniences

    public static func printerMessage() throws -> IPPMessage {
        try IPPDecoder.decode(try data(printerAttributesResponse))
    }

    /// Capabilities exactly as the real machine reported them.
    public static func liveCapabilities() throws -> PrinterCapabilities {
        try CapabilitiesParser.parse(try printerMessage())
    }
}

// Synthetic PDFs stay offline and make image-only OCR input reproducible.

extension Fixture {
    public static func pdf(pages: [String], imageOnly: Bool = false, boxes: [CGRect]? = nil) throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for (index, text) in pages.enumerated() {
            var box = boxes?[index] ?? CGRect(x: 0, y: 0, width: 612, height: 792)
            let info = [kCGPDFContextMediaBox as String: withUnsafeBytes(of: &box) { Data($0) }] as CFDictionary
            context.beginPDFPage(info)
            if imageOnly {
                let bitmap = try textBitmap(text)
                context.draw(bitmap, in: box)
            } else {
                drawTestText(text, in: context, box: box)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    public static func textBitmap(_ text: String) throws -> CGImage {
        let box = CGRect(x: 0, y: 0, width: 1224, height: 1584)
        guard let bitmap = CGContext(
            data: nil, width: 1224, height: 1584, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CocoaError(.fileWriteUnknown)
        }
        bitmap.setFillColor(gray: 1, alpha: 1)
        bitmap.fill(box)
        drawTestText(text, in: bitmap, box: box)
        guard let image = bitmap.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return image
    }

    private static func drawTestText(_ text: String, in context: CGContext, box: CGRect) {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, box.width / 24, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: CGColor(gray: 0, alpha: 1),
        ]))
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: box.minX + box.width / 10, y: box.midY)
        CTLineDraw(line, context)
    }
}

import Testing
import TestSupport
import Foundation
import CoreGraphics
import PDFKit
import Vision
@testable import PDFWriter

@Suite("Searchable scans and watermarks")
struct PDFTextLayerTests {
    @Test("a watermark remains text and preserves page count and boxes")
    func watermark() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.pdf")
        let output = directory.appendingPathComponent("stamped.pdf")
        let data = try Fixture.pdf(pages: ["First page", "Second page"], boxes: [
            CGRect(x: 0, y: 0, width: 612, height: 792),
            CGRect(x: 12, y: 20, width: 420, height: 595),
        ])
        let original = try #require(PDFDocument(data: data))
        // Exercise crop boxes and rotation as well as different media boxes.
        original.page(at: 1)?.setBounds(CGRect(x: 25, y: 35, width: 390, height: 550), for: .cropBox)
        original.page(at: 1)?.rotation = 90
        try #require(original.dataRepresentation()).write(to: source)
        try Watermark.stamp(source, text: "DRAFT", to: output)
        let stamped = try #require(PDFDocument(url: output))
        // Compare file to file: in memory PDFKit reports unset bleed/trim/art as
        // the media box, but read from disk they default to the crop box.
        let reread = try #require(PDFDocument(url: source))
        #expect(stamped.pageCount == 2)
        for index in 0 ..< 2 {
            let before = try #require(reread.page(at: index))
            let after = try #require(stamped.page(at: index))
            for box in [PDFDisplayBox.mediaBox, .cropBox, .bleedBox, .trimBox, .artBox] {
                #expect(before.bounds(for: box) == after.bounds(for: box))
            }
            #expect(after.rotation == before.rotation)
            #expect(after.string?.contains("DRAFT") == true)
        }
        #expect(stamped.string?.contains("First page") == true)
        #expect(stamped.string?.contains("Second page") == true)
    }

    @Test("OCR makes an image-only scan searchable", .enabled(
        if: try visionAvailable(), "Vision OCR unavailable in this environment; see the printed Vision error."))
    func searchableScan() async throws {
        let data = try Fixture.pdf(pages: ["PRIMELINK 9065"], imageOnly: true)
        let original = try #require(PDFDocument(data: data))
        #expect(original.string?.contains("PRIMELINK") != true)
        let result = try await SearchablePDF.make(from: data)
        let searchable = try #require(PDFDocument(data: result))
        #expect(searchable.pageCount == original.pageCount)
        #expect(searchable.page(at: 0)?.bounds(for: .mediaBox) == original.page(at: 0)?.bounds(for: .mediaBox))
        #expect(searchable.string?.uppercased().contains("PRIMELINK") == true)
    }

    @Test("corrupt scan input throws so the caller can retain the original")
    func invalidScan() async {
        await #expect(throws: (any Error).self) {
            try await SearchablePDF.make(from: Data("not a PDF".utf8))
        }
    }
}

/// Probe Vision directly so rendering or text-layer defects cannot cause a skip.
private func visionAvailable() throws -> Bool {
    let image = try Fixture.textBitmap("PRIMELINK 9065")
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    do {
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return true
    } catch {
        let failure = error as NSError
        let unavailable: [VNErrorCode] = [
            .operationFailed, .notImplemented, .internalError, .dataUnavailable,
            .unsupportedComputeDevice, .unsupportedComputeStage, .unsupportedRequest,
        ]
        if failure.domain == VNErrorDomain, unavailable.contains(where: { $0.rawValue == failure.code }) {
            print("Skipping OCR test: Vision is unavailable: \(failure)")
            return false
        }
        throw error
    }
}

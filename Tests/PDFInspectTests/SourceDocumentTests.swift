import Testing
import Foundation
import CoreGraphics
import Units
@testable import PDFInspect

/// Builds a PDF with given page sizes, so what the inspector should find is
/// known rather than assumed.
private func makePDF(pages: [PointSize]) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("inspect-\(UUID().uuidString).pdf")
    guard let first = pages.first else { throw CocoaError(.fileWriteUnknown) }
    var box = CGRect(origin: .zero,
                     size: CGSize(width: first.width.value, height: first.height.value))
    guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    for size in pages {
        var pageBox = CGRect(origin: .zero,
                             size: CGSize(width: size.width.value, height: size.height.value))
        let info = [kCGPDFContextMediaBox as String: CFDataCreate(
            nil, withUnsafeBytes(of: pageBox) { Array($0) }, MemoryLayout<CGRect>.size)!]
        ctx.beginPDFPage(info as CFDictionary)
        ctx.setFillColor(CGColor(gray: 0.2, alpha: 1))
        ctx.fill(pageBox.insetBy(dx: 40, dy: 40))
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return url
}

@Suite("What a source PDF actually contains")
struct SourceDocumentTests {

    @Test("a plain A4 document is read correctly")
    func plainA4() throws {
        let a4 = PaperSize.a4.portraitPoints
        let url = try makePDF(pages: Array(repeating: a4, count: 3))
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = PDFInspector.inspect(url)
        #expect(doc.isUsable)
        #expect(doc.pageCount == 3)
        #expect(doc.paper == .a4)
        #expect(doc.pageBoxes.count == 3, "every page's box is kept, not just the modal one")
        #expect(!doc.hasMixedSizes)
        #expect(doc.landscapePages.isEmpty)
    }

    @Test("mixed page sizes are reported, and every box is preserved")
    func mixedSizes() throws {
        let a4 = PaperSize.a4.portraitPoints
        let a5 = PaperSize.a5.portraitPoints
        let url = try makePDF(pages: [a4, a4, a5, a4])
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = PDFInspector.inspect(url)
        #expect(doc.hasMixedSizes)
        // Classify rather than compare exactly: a page box survives the PDF
        // round-trip as 595.2756, not A4's exact 595.2755905511812, so float
        // equality would fail on a document that is perfectly fine.
        #expect(PaperSize.classify(doc.modalPageBox) == .a4, "the majority size wins")
        #expect(doc.pageBoxes.count == 4)
        #expect(PaperSize.classify(doc.pageBoxes[2]) == .a5,
                "the odd page keeps its own size rather than being snapped to the modal one")

        // The issue must name which pages differ, so they can be checked.
        let mixed = doc.issues.first { if case .mixedPageSizes = $0 { return true }; return false }
        let issue = try #require(mixed)
        if case .mixedPageSizes(let distinct, _, let odd) = issue {
            #expect(distinct == 2)
            #expect(odd == [3], "page 3 is the one that differs")
        }
        #expect(!issue.isBlocking, "a mixed document is printable, just worth mentioning")
    }

    @Test("a landscape page is recognised as landscape")
    func landscapeDetected() throws {
        let a4 = PaperSize.a4.portraitPoints
        let url = try makePDF(pages: [a4, a4.landscape])
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = PDFInspector.inspect(url)
        #expect(doc.landscapePages == [2])
        #expect(doc.issues.contains { if case .landscapePages = $0 { return true }; return false })
    }

    @Test("a file that is not a PDF is refused rather than half-read")
    func notAPDF() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("not-a-pdf-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = PDFInspector.inspect(url)
        #expect(!doc.isUsable)
        #expect(doc.issues.contains(.cannotOpen))
        #expect(doc.issues.first?.isBlocking == true)
    }

    @Test("a missing file does not crash the inspector")
    func missingFile() {
        let doc = PDFInspector.inspect(URL(fileURLWithPath: "/nonexistent/nothing.pdf"))
        #expect(!doc.isUsable)
        #expect(doc.pageCount == 0)
    }

    @Test("an unrecognised page size is noted but does not block")
    func unrecognisedSize() throws {
        let url = try makePDF(pages: [PointSize(width: 500, height: 700)])
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = PDFInspector.inspect(url)
        #expect(doc.paper == nil)
        #expect(doc.isUsable, "an odd size can still be scaled to a chosen finished size")
        #expect(doc.issues.contains { if case .unrecognisedPageSize = $0 { return true }; return false })
    }

    @Test("every issue explains itself in a sentence")
    func issuesAreLegible() {
        // These strings go straight to the user, so none may be empty or terse.
        let issues: [DocumentIssue] = [
            .cannotOpen, .noPages, .encryptedAndPrintingDisallowed,
            .encryptedNeedsPassword, .landscapePages([1, 2]),
            .hasAnnotations(pageCount: 3), .rotatedPages([4]),
            .unrecognisedPageSize(PointSize(width: 100, height: 200)),
            .mixedPageSizes(distinct: 2, modal: PaperSize.a4.portraitPoints, oddPages: [3]),
        ]
        for issue in issues {
            #expect(!issue.message.isEmpty, "\(issue) has no message")
            #expect(issue.message.count > 15, "\(issue) message is too terse to help")
        }
    }
}

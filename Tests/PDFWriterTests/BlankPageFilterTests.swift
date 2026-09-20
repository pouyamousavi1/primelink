import Testing
import Foundation
import CoreGraphics
import Units
import Imposition
@testable import PDFWriter

/// Builds a PDF whose pages are either empty or carry a given amount of text,
/// so blankness is a known property rather than something inferred.
private func makePDF(pages: [String?], size: PointSize = PaperSize.a4.portraitPoints) throws -> Data {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("blank-test-\(UUID().uuidString).pdf")
    var box = CGRect(origin: .zero, size: CGSize(width: size.width.value, height: size.height.value))
    guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    for content in pages {
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(box)
        if let content {
            Draw.text(content, size: 28, at: CGPoint(x: 80, y: box.height / 2), in: ctx)
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
    defer { try? FileManager.default.removeItem(at: url) }
    return try Data(contentsOf: url)
}

@Suite("Dropping blank sides from a scan")
struct BlankPageFilterTests {

    @Test("a duplex scan of single-sided originals loses its empty backs")
    func removesAlternatingBlanks() throws {
        // What a one-sided stack looks like after a duplex pass.
        let pdf = try makePDF(pages: [
            "Page one of the report", nil,
            "Page two of the report", nil,
            "Page three of the report", nil,
        ])
        let result = BlankPageFilter.removingBlankPages(fromPDF: pdf)
        #expect(result.removedPages == [2, 4, 6])
        #expect(result.keptPages == 3)
    }

    @Test("pages with content are never dropped")
    func keepsContent() throws {
        let pdf = try makePDF(pages: ["One", "Two", "Three"])
        let result = BlankPageFilter.removingBlankPages(fromPDF: pdf)
        #expect(result.removedPages.isEmpty)
        #expect(result.keptPages == 3)
    }

    @Test("even a single short word keeps the page")
    func keepsSparseContent() throws {
        let pdf = try makePDF(pages: ["Hi", nil])
        let result = BlankPageFilter.removingBlankPages(fromPDF: pdf)
        #expect(result.removedPages == [2], "the blank back should go")
        #expect(result.keptPages == 1, "but a page with one word must be kept")
    }

    @Test("an entirely blank document is returned untouched")
    func refusesToEmptyTheDocument() throws {
        // Returning nothing at all would be worse than returning blanks: the
        // user would think the scan failed.
        let pdf = try makePDF(pages: [nil, nil])
        let result = BlankPageFilter.removingBlankPages(fromPDF: pdf)
        #expect(result.removedPages.isEmpty)
        #expect(result.keptPages == 2)
    }

    @Test("the rebuilt PDF really contains only the kept pages")
    func rebuiltDocumentIsValid() throws {
        let pdf = try makePDF(pages: ["Alpha", nil, "Beta", nil])
        let result = BlankPageFilter.removingBlankPages(fromPDF: pdf)
        let reparsed = BlankPageFilter.removingBlankPages(fromPDF: result.data)
        #expect(reparsed.keptPages == 2, "a second pass should find nothing more to drop")
        #expect(reparsed.removedPages.isEmpty)
    }

    @Test("a real imposed booklet sheet is never mistaken for blank")
    func realImposedSheetIsNotBlank() async throws {
        // Guards against the filter being too eager on genuine output.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("src.pdf")
        _ = try CalibrationSheets.numberedPages(
            count: 4, pageSize: PaperSize.a4.portraitPoints, to: source)

        let plan = Imposer.plan(
            pageCount: 4,
            sourcePageBox: PaperSize.a4.portraitPoints,
            sheetBox: PaperSize.a3.portraitPoints)
        let imposed = dir.appendingPathComponent("imposed.pdf")
        _ = try await ImposedPDFRenderer().render(plan: plan, source: source, to: imposed)

        let result = BlankPageFilter.removingBlankPages(fromPDF: try Data(contentsOf: imposed))
        #expect(result.removedPages.isEmpty, "imposed sheets carry content and must be kept")
        #expect(result.keptPages == 2)
    }
}

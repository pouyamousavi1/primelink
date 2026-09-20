import Foundation
import Imposition
import PDFInspect
import PDFWriter
import Units

/// Lay several pages on each sheet. The printer refuses `number-up` above 1, so
/// this is done here and the result sent as ordinary pages.
func cmdNUp(args: Args) async throws {
    guard let path = args.arg(0) else {
        Term.fail("usage: bookletctl nup <file.pdf> --per-sheet 4 [--out out.pdf]")
    }
    let sourceURL = URL(fileURLWithPath: path)
    let doc = PDFInspector.inspect(sourceURL)
    guard doc.isUsable else { Term.fail("cannot read that PDF") }

    let perSheet = args.int("per-sheet") ?? 2
    guard NUpImposer.supportedCounts.contains(perSheet) else {
        Term.fail("pages per sheet must be one of "
            + NUpImposer.supportedCounts.map(String.init).joined(separator: ", "))
    }

    let sheet = args.string("sheet").flatMap { name in
        PaperSize.known.first { $0.name.lowercased() == name.lowercased() }
    } ?? doc.paper ?? .a4

    let plan = NUpImposer.plan(
        sourcePages: doc.pageBoxes,
        sheetBox: sheet.portraitPoints,
        options: .init(perSheet: perSheet, drawBorders: args.has("borders")))

    let output = URL(fileURLWithPath: args.string("out", default: "nup.pdf"))
    _ = try await ImposedPDFRenderer().render(
        nUp: plan, source: sourceURL, to: output, drawBorders: args.has("borders"))

    Term.heading("Pages per sheet")
    Term.out("source      \(doc.pageCount) pages")
    Term.out("sheet       \(sheet.name) \(plan.pageBox.isLandscape ? "landscape" : "portrait")")
    Term.out("grid        \(plan.grid.columns) x \(plan.grid.rows)")
    Term.out("output      \(plan.pages.count) sheets")
    Term.out("scale       \(String(format: "%.3f", plan.pages[0].placements[0].pageScale))")
    Term.out("\n\(output.path)")
}

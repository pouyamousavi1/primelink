import Foundation
import PDFWriter

/// Diagnostic: how much ink each page of a PDF carries. Used to set the
/// blank-page threshold from measurements rather than intuition.
func cmdInkCoverage(args: Args) throws {
    guard let path = args.arg(0) else {
        Term.fail("usage: bookletctl ink <file.pdf>")
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    let coverage = BlankPageFilter.pageInkCoverage(fromPDF: data)
    guard !coverage.isEmpty else { Term.fail("no pages found") }

    Term.heading("Ink coverage")
    for (index, value) in coverage.enumerated() {
        let percent = value * 100
        let bar = String(repeating: "#", count: min(40, Int(percent * 4)))
        Term.out(String(format: "page %3d  %7.4f%%  %@", index + 1, percent, bar))
    }
    let sorted = coverage.sorted()
    Term.out("\nlowest \(String(format: "%.5f%%", sorted.first! * 100))"
        + "  highest \(String(format: "%.4f%%", sorted.last! * 100))")
}

import Foundation
import ESCL
import Units

func cmdScanCaps(host: String) async throws {
    let scanner = ESCLClient(host: host)
    let caps = try await scanner.capabilities()

    Term.heading("Scanner")
    Term.out("model        \(caps.makeAndModel)")
    Term.out("eSCL         \(caps.version)")
    if let serial = caps.serialNumber { Term.out("serial       \(serial)") }
    let state = (try? await scanner.status()) ?? "unknown"
    Term.out("state        \(state)")

    for source in caps.availableSources {
        guard let s = caps.capabilities(for: source) else { continue }
        Term.heading(source.label)
        Term.out("max size     \(s.maxPaperDescription)")
        Term.out("resolutions  \(s.resolutions.map(String.init).joined(separator: ", ")) dpi")
        Term.out("colour       \(s.colourModes.map(\.label).joined(separator: ", "))")
        Term.out("formats      \(s.formats.joined(separator: ", "))")
        Term.out("intents      \(s.intents.map(\.label).joined(separator: ", "))")
        if source == .feeder {
            Term.out("duplex       \(caps.feederSupportsDuplex ? "yes — both sides in one pass" : "no")")
            if let capacity = caps.feederCapacity { Term.out("capacity     \(capacity) sheets") }
        }
    }
}

func cmdScan(host: String, args: Args) async throws {
    let scanner = ESCLClient(host: host)
    let caps = try await scanner.capabilities()

    let source: ScanSource = args.string("source", default: "feeder").lowercased() == "platen"
        ? .platen : .feeder
    guard let sourceCaps = caps.capabilities(for: source) else {
        Term.fail("this scanner has no \(source.label.lowercased())")
    }

    let colour: ScanColourMode = {
        switch args.string("colour", default: "colour").lowercased() {
        case "mono", "bw", "blackandwhite": return .blackAndWhite
        case "grey", "gray", "greyscale":   return .greyscale
        default:                            return .colour
        }
    }()
    let resolution = args.int("dpi") ?? 300
    guard sourceCaps.resolutions.contains(resolution) else {
        Term.fail("\(resolution) dpi is not supported; choose from "
            + sourceCaps.resolutions.map(String.init).joined(separator: ", "))
    }

    var settings = ScanSettings(
        source: source,
        colourMode: colour,
        resolution: resolution,
        intent: .document,
        duplex: args.has("duplex") && caps.feederSupportsDuplex,
        format: args.has("jpeg") ? "image/jpeg" : "application/pdf"
    )
    // Constrain the region to a named size when asked, otherwise scan the full
    // area the source allows.
    if let sizeName = args.string("size"),
       let paper = PaperSize.known.first(where: { $0.name.lowercased() == sizeName.lowercased() }) {
        settings.region = (
            width: ScanUnits.from(paper.ippSize.xDimension.millimetres),
            height: ScanUnits.from(paper.ippSize.yDimension.millimetres)
        )
    }

    Term.heading("Scanning")
    Term.out("source       \(source.label)")
    Term.out("colour       \(colour.label)")
    Term.out("resolution   \(resolution) dpi")
    if source == .feeder { Term.out("duplex       \(settings.duplex ? "yes" : "no")") }
    Term.out("format       \(settings.format)")
    if source == .feeder {
        Term.out("\nMake sure the pages are in the document feeder.")
    } else {
        Term.out("\nMake sure the page is on the glass.")
    }

    let documents = try await scanner.scan(settings) { page in
        Term.out("  page \(page)…")
    }

    let stem = args.string("out", default: "scan-\(Self_timestamp())")
    let ext = settings.format == "image/jpeg" ? "jpg" : "pdf"
    var written: [String] = []
    if documents.count == 1 {
        let url = URL(fileURLWithPath: "\(stem).\(ext)")
        try documents[0].data.write(to: url)
        written.append(url.path)
    } else {
        for doc in documents {
            let url = URL(fileURLWithPath: String(format: "%@-%03d.%@", stem, doc.index + 1, ext))
            try doc.data.write(to: url)
            written.append(url.path)
        }
    }

    Term.out("\n\(documents.count) page\(documents.count == 1 ? "" : "s") scanned:")
    for path in written { Term.out("  \(path)") }
}

private func Self_timestamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}

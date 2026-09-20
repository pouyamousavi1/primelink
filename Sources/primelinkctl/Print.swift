import Foundation
import IPPCore
import IPPClient
import Capabilities
import Imposition
import PDFInspect
import PDFWriter
import JobBuilder
import DeviceCalibration
import Units

func cmdInspect(args: Args) throws {
    guard let path = args.arg(0) else { Term.fail("usage: bookletctl inspect <file.pdf>") }
    let doc = PDFInspector.inspect(URL(fileURLWithPath: path), password: args.string("password"))
    printDocument(doc)
}

private func printDocument(_ doc: SourceDocument) {
    Term.heading("Document")
    Term.out("file        \(doc.url.lastPathComponent)")
    Term.out("pages       \(doc.pageCount)")
    let w = doc.modalPageBox.width.millimetres.value
    let h = doc.modalPageBox.height.millimetres.value
    Term.out("page size   \(doc.paper?.name ?? "unrecognised") "
        + "(\(String(format: "%.0f x %.0f", w, h)) mm)")
    if doc.hasMixedSizes { Term.out("sizes       \(doc.sizeCounts.count) distinct") }
    if doc.isEncrypted { Term.out("encrypted   yes, printing \(doc.allowsPrinting ? "allowed" : "DISALLOWED")") }
    if doc.annotatedPageCount > 0 { Term.out("annotations \(doc.annotatedPageCount) pages") }

    if !doc.issues.isEmpty {
        Term.heading("Notes")
        for issue in doc.issues {
            Term.out("\(issue.isBlocking ? "BLOCKING" : "note")  \(issue.message)")
            if let remedy = issue.remedy { Term.out("          \(remedy)") }
        }
    }
}

func cmdPrint(client: IPPClient, args: Args) async throws {
    guard let path = args.arg(0) else {
        Term.fail("usage: bookletctl print <file.pdf> [--copies n] [--colour] [--dry-run]")
    }
    let sourceURL = URL(fileURLWithPath: path)

    // 1. What is actually in the file?
    let doc = PDFInspector.inspect(sourceURL, password: args.string("password"))
    printDocument(doc)
    guard doc.isUsable else {
        Term.fail("cannot print this document")
    }

    // 2. Capabilities, read now rather than cached — someone may have changed a
    //    tray's paper since the app started.
    let (message, _) = try await client.getPrinterAttributes()
    let capabilities = try CapabilitiesParser.parse(message)
    let calibration = CalibrationStore().loadOrDefault()

    // 3. Build.
    var options = BookletOptions()
    // Start from what the calibration prefers, as the app does, so the two
    // agree on how many booklets a document becomes.
    options.maxSheetsPerSignature = calibration.maxSheetsPerSignature
    if let limit = args.int("max-sheets") { options.maxSheetsPerSignature = limit }
    if args.has("creep") { options.creepEnabled = true }
    if args.has("safe-area") { options.safeAreaMargin = BookletOptions.deviceMargin }
    if let g = args.int("gutter") { options.gutter = Points(Double(g)) }

    // Default to A4 finished pages, matching the app, so any source size works.
    let finished: PaperSize? = {
        guard let name = args.string("finished") else { return .a4 }
        if name.lowercased() == "match" { return nil }
        return PaperSize.known.first { $0.name.lowercased() == name.lowercased() }
    }()

    let request = BookletRequest(
        documentName: sourceURL.deletingPathExtension().lastPathComponent,
        pageCount: doc.pageCount,
        sourcePageBox: doc.modalPageBox,
        pageBoxes: doc.pageBoxes,
        finishedSize: finished,
        copies: args.int("copies") ?? 1,
        colour: args.has("colour") || args.has("color") ? .colour : .monochrome,
        binding: args.has("rtl") ? .rightToLeft : .leftToRight,
        trayOverride: args.string("tray"),
        options: options
    )

    let job: BookletJob
    switch BookletJobBuilder.build(request, capabilities: capabilities, calibration: calibration) {
    case .success(let built):
        job = built
    case .failure(let refusal):
        Term.heading("Cannot make this booklet")
        for finding in refusal.blocking {
            Term.out(finding.message)
            if let remedy = finding.remedy { Term.out("\n\(remedy)") }
        }
        exit(1)
    }

    // 4. Pre-flight.
    Term.heading("Booklet")
    Term.out(job.summary)
    Term.out("page        \(job.finishedPaper.name)"
        + (job.sourcePaper == job.finishedPaper ? "" : "  (scaled from \(job.sourcePaper.name))"))
    Term.out("tray        \(job.tray.source) — \(job.tray.describesPaper), \(job.tray.feed.rawValue)")
    Term.out("sides       \(calibration.sides)")
    Term.out("finishing   \(calibration.bookletFinishings.map(String.init).joined(separator: ",")) (booklet-maker)")
    Term.out("colour      \(request.colour.rawValue)")
    if job.plan.contentScale < 1.0 {
        Term.out("scale       \(String(format: "%.1f%%", job.plan.contentScale * 100))")
    }

    if !job.findings.isEmpty {
        Term.heading("Before you print")
        for finding in job.findings {
            let tag = finding.severity == .warning ? "!" : "·"
            Term.out("\(tag) \(finding.message)")
            if let remedy = finding.remedy { Term.out("  \(remedy)") }
        }
    }

    // 5. Render, one file per booklet so each can be sent as its own job.
    let outDir = URL(fileURLWithPath: args.string("out", default: NSTemporaryDirectory()))
        .appendingPathComponent("booklet-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    let renderer = ImposedPDFRenderer()
    var rendered: [(SignatureJob, URL)] = []
    for signatureJob in job.jobs {
        var slice = job.plan
        slice.sides = Array(job.plan.sides[signatureJob.sideRange])
        let url = outDir.appendingPathComponent(
            "booklet-\(signatureJob.signature.index + 1).pdf")
        _ = try await renderer.render(plan: slice, source: sourceURL, to: url)
        rendered.append((signatureJob, url))
    }
    Term.out("\nimposed → \(outDir.path)")

    if args.has("dry-run") {
        Term.out("\n--dry-run, so nothing was sent. Open the PDFs above to check them.")
        return
    }

    // 6. Send, one job per booklet, serialised on completion so another user's
    //    job cannot interleave between our signatures.
    Term.heading("Printing")
    for (signatureJob, url) in rendered {
        let validated = try await client.validateJob(
            jobName: signatureJob.jobName, jobAttributes: signatureJob.attributes)
        if !validated.status.isSuccess {
            Term.err("validation refused '\(signatureJob.jobName)': \(validated.status)")
            for u in validated.unsupportedAttributes { Term.err("  !! \(u.line)") }
            Term.fail("stopped before printing")
        }
        if args.has("validate-only") {
            Term.out("\(signatureJob.jobName): validated OK (not printed)")
            continue
        }

        let document = try Data(contentsOf: url)
        let reply = try await client.printJob(
            jobName: signatureJob.jobName,
            jobAttributes: signatureJob.attributes,
            document: document)

        // Submission is not success: a 0x0001/0x0002 status means the device
        // quietly changed the job, and this printer refuses fidelity=true, so
        // inspecting the reply is the only way to notice.
        if reply.status.isSuccessWithChanges || !reply.unsupportedAttributes.isEmpty {
            Term.out("! \(signatureJob.jobName): the printer altered this job — \(reply.status)")
            for u in reply.unsupportedAttributes { Term.out("    dropped: \(u.line)") }
        }
        guard reply.status.isSuccess else {
            Term.fail("\(signatureJob.jobName) was rejected: \(reply.status)")
        }

        let id = reply.jobAttributes?["job-id"]?.asInt
        Term.out("\(signatureJob.jobName): submitted as job \(id.map(String.init) ?? "?")")
        if let id { await pollJob(client: client, jobID: id) }

        // Check the finisher between booklets: the stitcher reports no capacity,
        // so an empty stapler only shows up as a state reason.
        if rendered.count > 1, let last = rendered.last, last.1 != url {
            let (fresh, _) = try await client.getPrinterAttributes(
                requested: ["printer-state-reasons"])
            let reasons = fresh.printerAttributes?["printer-state-reasons"]?.asStrings ?? []
            let blocking = reasons.filter { $0.contains("staple") || $0.contains("jam") || $0.contains("full") }
            if !blocking.isEmpty {
                Term.fail("stopping between booklets — printer reports \(blocking.joined(separator: ", "))")
            }
        }
    }
    Term.out("\nDone.")
}

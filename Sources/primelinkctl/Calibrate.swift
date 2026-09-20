import Foundation
import IPPCore
import IPPClient
import Imposition
import PDFWriter
import Units

// Milestone 0.4 / 0.5. Generates the test pages, imposes them through the real
// pipeline (not a special case, so the probe exercises the shipping code), and
// optionally submits the job.

func cmdCalibrate(client: IPPClient, args: Args) async throws {
    let pageCount = args.int("pages") ?? 4
    let outDir = URL(fileURLWithPath: args.string("out", default: "./Bundle/calibration"))
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    var options = BookletOptions()
    if let limit = args.int("max-sheets") { options.maxSheetsPerSignature = limit }
    if args.has("clockwise") { options.rotation = .clockwise }
    if args.has("flip-back") { options.backSideRotate180 = true }
    if args.has("innermost-first") { options.emissionOrder = .innermostFirst }
    if args.has("safe-area") { options.safeAreaMargin = BookletOptions.deviceMargin }
    if args.has("creep") { options.creepEnabled = true }
    if let g = args.int("gutter") { options.gutter = Points(Double(g)) }

    let sourceSize = PaperSize.a4
    guard let sheet = sourceSize.doubledForBooklet else {
        Term.fail("no sheet size is twice \(sourceSize.name)")
    }

    // 1. Source pages, labelled with where the imposer says each should land.
    let labels = CalibrationSheets.expectedLabels(pageCount: pageCount, options: options)
    let sourceURL = outDir.appendingPathComponent("cal-source.pdf")
    _ = try CalibrationSheets.numberedPages(
        count: pageCount,
        pageSize: sourceSize.portraitPoints,
        labels: labels,
        note: "\(sourceSize.name) source for a \(sheet.name) booklet",
        to: sourceURL
    )

    // 2. Impose.
    var plan = Imposer.plan(
        pageCount: pageCount,
        sourcePageBox: sourceSize.portraitPoints,
        sheetBox: sheet.portraitPoints,
        options: options
    )
    if let maxSides = args.int("max-sides"), maxSides < plan.sides.count {
        plan.sides = Array(plan.sides.prefix(maxSides))
    }

    let imposedURL = outDir.appendingPathComponent("cal-imposed.pdf")
    let renderer = ImposedPDFRenderer()
    _ = try await renderer.render(plan: plan, source: sourceURL, to: imposedURL)

    // 3. Report.
    Term.heading("Calibration job")
    Term.out("source pages   \(pageCount) x \(sourceSize.name)")
    Term.out("sheet          \(sheet.name) "
        + "(page box \(fmt(plan.pageBox.width.value)) x \(fmt(plan.pageBox.height.value)) pt, portrait)")
    Term.out("sheets         \(plan.signatures.reduce(0) { $0 + $1.sheetCount })"
        + " in \(plan.signatures.count) booklet(s)")
    Term.out("sides emitted  \(plan.sides.count)")
    Term.out("content scale  \(plan.contentScale == 1.0 ? "1.0 (exact, no scaling)" : fmt(plan.contentScale))")
    Term.out("padding blanks \(plan.totalBlanks)")
    Term.out("rotation       \(options.rotation.rawValue)"
        + (options.backSideRotate180 ? ", back sides flipped 180" : ""))
    Term.out("emission       \(options.emissionOrder.rawValue)")
    Term.out("\nsource   \(sourceURL.path)")
    Term.out("imposed  \(imposedURL.path)")

    Term.heading("Expected layout")
    for side in plan.sides {
        let cells = side.placements
            .map { "\($0.position.rawValue)=\($0.sourcePage.map(String.init) ?? "blank")" }
            .joined(separator: "  ")
        Term.out("booklet \(side.signatureIndex + 1) sheet \(side.sheetIndex + 1) "
            + side.side.rawValue.padding(toLength: 5, withPad: " ", startingAt: 0) + "  \(cells)")
    }

    guard args.has("submit") else {
        Term.out("\nNot submitted. Add --submit to send it, or open the imposed PDF to check it first.")
        return
    }

    // 4. Submit.
    let oneSided = args.has("one-sided")
    let finishings = args.int("finishings") ?? (oneSided ? 3 : 13)
    var jobAttributes: [IPPAttribute] = [
        mediaCol(size: sheet, source: args.string("tray", default: "tray-1")),
        IPPAttribute(name: "sides", value: .keyword(
            oneSided ? "one-sided" : args.string("sides", default: "two-sided-short-edge"))),
        IPPAttribute(name: "finishings", value: .enumValue(finishings)),
        IPPAttribute(name: "print-scaling", value: .keyword("none")),
        IPPAttribute(name: "print-color-mode", value: .keyword("monochrome")),
        IPPAttribute(name: "copies", value: .integer(1)),
        IPPAttribute(name: "sheet-collate", value: .keyword("collated")),
        IPPAttribute(name: "multiple-document-handling",
                     value: .keyword("separate-documents-collated-copies")),
    ]
    if let pagesPerSet = args.int("job-pages-per-set") {
        jobAttributes.append(IPPAttribute(name: "job-pages-per-set", value: .integer(pagesPerSet)))
    }

    Term.heading("Submitting")
    for a in jobAttributes { Term.out("  \(a.line)") }

    let jobName = "Booklet calibration \(pageCount)pp"
    let validated = try await client.validateJob(jobName: jobName, jobAttributes: jobAttributes)
    Term.out("\nValidate-Job: \(validated.status)")
    for u in validated.unsupportedAttributes { Term.out("  !! \(u.line)") }
    if !validated.status.isSuccess {
        Term.fail("validation refused the job; nothing was printed")
    }
    if args.has("validate-only") {
        Term.out("\n--validate-only, so stopping here. No paper used.")
        return
    }

    let document = try Data(contentsOf: imposedURL)
    let reply = try await client.printJob(
        jobName: jobName, jobAttributes: jobAttributes, document: document)
    Term.out("\nPrint-Job: \(reply.status)")
    for u in reply.unsupportedAttributes { Term.out("  !! \(u.line)") }
    if let job = reply.jobAttributes {
        let id = job["job-id"]?.asInt
        Term.out("job-id \(id.map(String.init) ?? "?")  state \(jobStateName(job["job-state"]?.asInt))")
        if let id { await pollJob(client: client, jobID: id) }
    }

    Term.heading("How to read the printed sheet")
    Term.out("""
    Measure the printed frame's inset from the paper edge, then check each box:

      frame inset 10 mm on the fore edge, ~6 mm at head/foot
                          -> 1:1 as intended; the 4.1 mm unprintable border
                             trimmed the frame slightly at head and foot only
      every cell 210 mm wide
                          -> the device did NOT re-impose. Keep app-side
                             imposition.
      cells ~148 mm wide, four tiny pages per side
                          -> the device DID re-impose. Switch the plan to
                             passthrough and send the source unchanged.
      page numbers read 1,2,3,4 when folded, all upright
                          -> sides and rotation are both correct; record them.
      pagination right but TOP printed at the bottom on the back side
                          -> the duplex flip is inverted. Re-run with --flip-back.
      square and circle swapped left-to-right
                          -> content is mirrored; re-run with --clockwise.
      frame inset measures ~9.7 mm rather than 10
                          -> something scaled by ~0.972, so print-scaling was
                             not honoured.
    """)
}

func pollJob(client: IPPClient, jobID: Int, timeout: TimeInterval = 90) async {
    // Submission is not success. Poll to a terminal state, and never report a
    // clean finish from the Print-Job response alone. Note this device sits in
    // printer-state=processing persistently, so job state is what matters.
    let deadline = Date().addingTimeInterval(timeout)
    var lastState = -1
    while Date() < deadline {
        do {
            let reply = try await client.getJobAttributes(jobID: jobID)
            guard let job = reply.jobAttributes else { return }
            let state = job["job-state"]?.asInt ?? -1
            let reasons = job["job-state-reasons"]?.asStrings.joined(separator: ",") ?? ""
            let sheets = job["job-media-sheets"]?.asInt
            if state != lastState {
                Term.out("  job \(jobID): \(jobStateName(state))"
                    + (sheets.map { "  sheets=\($0)" } ?? "")
                    + (reasons.isEmpty ? "" : "  [\(reasons)]"))
                lastState = state
            }
            if state >= 7 {   // canceled, aborted or completed
                if state == 9 { Term.out("  job \(jobID) completed") }
                else { Term.out("  job \(jobID) ended in \(jobStateName(state)) — check the device") }
                return
            }
        } catch {
            Term.out("  (polling stopped: \(error))")
            return
        }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
    }
    Term.out("  job \(jobID): still running after \(Int(timeout))s; stopped watching")
}

func fmt(_ v: Double) -> String { String(format: "%.3f", v) }

import Foundation
import Observation
import IPPCore
import IPPClient
import Capabilities
import Imposition
import PDFInspect
import PDFWriter
import JobBuilder
import DeviceCalibration
import Presets
import DriverBackend
import Units

/// Which part of the printer the window is showing.
enum Section: String, CaseIterable, Hashable, Identifiable {
    case print, scan, jobs, printer, admin
    var id: String { rawValue }

    var label: String {
        switch self {
        case .print:   return "Print"
        case .scan:    return "Scan"
        case .jobs:    return "Jobs"
        case .printer: return "Printer"
        case .admin:   return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .print:   return "printer"
        case .scan:    return "scanner"
        case .jobs:    return "list.bullet.rectangle"
        case .printer: return "gauge.with.dots.needle.bottom.50percent"
        case .admin:   return "gearshape"
        }
    }
}

/// Booklets fold and staple; documents are everything else.
enum PrintMode: String, CaseIterable, Hashable {
    case booklet, document
    var label: String { self == .booklet ? "Booklet" : "Document" }
}

@MainActor
@Observable
final class AppModel {
    // MARK: - Navigation

    var section: Section = .print
    var printMode: PrintMode = .booklet { didSet { rebuild() } }

    // MARK: - Sub-models

    private(set) var scan: ScanModel
    private(set) var jobs: JobsModel
    let presets = PresetsModel()
    let preview = SheetPreviewModel()
    var showPreview = false

    // MARK: - Connection

    var host: String {
        didSet { UserDefaults.standard.set(host, forKey: "printerHost") }
    }
    private(set) var capabilities: PrinterCapabilities?
    private(set) var connectionError: String?
    private(set) var isRefreshing = false

    // MARK: - Document

    private(set) var document: SourceDocument?
    private(set) var job: BookletJob?
    private(set) var refusal: BookletRefusal?

    // MARK: - Choices

    var copies: Int = 1 { didSet { rebuild() } }
    /// Deliberately not pre-selected on a fresh document: colour is asked per
    /// job, because the colour drums are exhausted and a wasted A3 booklet is
    /// expensive.
    var colour: ColourChoice = .monochrome { didSet { rebuild() } }
    var binding: BindingDirection = .leftToRight { didSet { rebuild() } }
    /// What the finished booklet pages should be. Defaults to A4 — the common
    /// case — so a document of any size can simply be dropped. Nil means "use
    /// whatever the document already is", which only works for sizes that have
    /// a booklet sheet.
    var finishedSize: PaperSize? = .a4 { didSet { rebuild() } }
    var maxSheets: Int = 15 { didSet { rebuild() } }
    var shrinkToSafeArea = false { didSet { rebuild() } }

    // MARK: - Plain document choices

    var duplex: DuplexOption = .longEdge { didSet { rebuild() } }
    var staple: StapleOption = .none { didSet { rebuild() } }
    var punch: PunchOption = .none { didSet { rebuild() } }
    var quality: PrintQuality = .normal { didSet { rebuild() } }
    var collate = true { didSet { rebuild() } }
    var trayChoice: String? = nil { didSet { rebuild() } }
    var pagesPerSheet: Int = 1 { didSet { rebuild() } }
    var outputBin: String? = nil { didSet { rebuild() } }
    var contentOptimise: String? = nil { didSet { rebuild() } }
    /// Free text like "5-8" or "3". Empty means the whole document.
    var pageRangeText: String = "" { didSet { rebuild() } }

    // Covers — one override, because the device accepts only one.
    var coverFront = false { didSet { rebuild() } }
    var coverBack = false { didSet { rebuild() } }
    var coverTray: String? = nil { didSet { rebuild() } }
    var coverMediaType: String? = nil { didSet { rebuild() } }

    private(set) var plainJob: PlainJob?

    // MARK: - Driver route
    //
    // Some of this printer's features are not expressible over IPP at all: the
    // vendor's PPD options emit no PostScript and are serialised into XCPT by
    // the Xerox filter chain. Reaching them means routing through a correctly
    // bound CUPS queue instead.

    private(set) var driverQueue: DriverQueue?
    private(set) var driverQueueProblem: String?

    var securePrint = false { didSet { rebuild() } }
    var securePasscode = "" { didSet { rebuild() } }
    var sampleSet = false { didSet { rebuild() } }
    var driverFold: DriverFold = .none { didSet { rebuild() } }
    var separatorsAfterSet = false { didSet { rebuild() } }
    var separatorTray: String? = nil { didSet { rebuild() } }
    var bindingShift: Double = 0 { didSet { rebuild() } }
    var accountingUserID = "" { didSet { rebuild() } }
    var accountingAccountID = "" { didSet { rebuild() } }

    /// The driver-route job these settings describe.
    var driverRequest: DriverJobRequest {
        let jobType: DriverJobType
        if securePrint && !securePasscode.isEmpty {
            jobType = .secure(passcode: securePasscode)
        } else if sampleSet {
            jobType = .sampleSet
        } else {
            jobType = .normal
        }
        let accounting: AccountingIdentity? = accountingUserID.isEmpty && accountingAccountID.isEmpty
            ? nil
            : AccountingIdentity(
                system: "XSA",
                userID: accountingUserID.isEmpty ? nil : accountingUserID,
                accountID: accountingAccountID.isEmpty ? nil : accountingAccountID)

        return DriverJobRequest(
            jobName: document?.url.deletingPathExtension().lastPathComponent ?? "Document",
            copies: copies,
            colour: colour == .colour,
            duplex: duplex != .oneSided,
            paper: plainJob?.paper ?? document?.paper,
            tray: trayChoice,
            jobType: jobType,
            fold: driverFold,
            frontCoverTray: coverFront ? coverTray : nil,
            backCoverTray: coverBack ? coverTray : nil,
            separatorsAfterEachSet: separatorsAfterSet,
            separatorTray: separatorTray,
            imageShift: bindingShift == 0 ? nil
                : (side1: Points(bindingShift), side2: Points(bindingShift)),
            accounting: accounting)
    }

    /// Whether this job must go through the Xerox driver rather than IPP.
    var usesDriverRoute: Bool { driverRequest.needsDriver }

    /// Driver-only options this queue does not actually offer, so a mismatch
    /// shows before sending rather than being dropped silently by CUPS.
    var driverMismatches: [String] {
        guard let driverQueue, usesDriverRoute else { return [] }
        return DriverJobRunner().unsupportedOptions(
            DriverOptionBuilder.options(for: driverRequest), on: driverQueue)
    }

    var availableFolds: [DriverFold] {
        guard let driverQueue else { return [.none] }
        return DriverFold.allCases.filter { fold in
            guard fold != .none else { return true }
            if fold.needsTriFoldModule { return driverQueue.supportsTriFold }
            return driverQueue.supportsFolding
        }
    }

    func refreshDriverQueue() {
        do {
            driverQueue = try DriverQueueFinder().queue(forHost: host)
            driverQueueProblem = nil
        } catch {
            driverQueue = nil
            driverQueueProblem = "\(error)"
        }
    }

    /// Parses the page-range field, ignoring anything that is not a range.
    var parsedPageRange: ClosedRange<Int>? {
        let text = pageRangeText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: "-", maxSplits: 1).map {
            Int($0.trimmingCharacters(in: .whitespaces))
        }
        if parts.count == 2, let low = parts[0], let high = parts[1], low <= high {
            return low ... high
        }
        if parts.count == 1, let only = parts[0] { return only ... only }
        return nil
    }

    // MARK: - Progress

    enum Phase: Equatable {
        case idle
        case imposing
        case printing(booklet: Int, of: Int)
        case finished(String)
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .imposing, .printing: return true
            default: return false
            }
        }
    }
    private(set) var phase: Phase = .idle

    private(set) var calibration: DeviceCalibration
    private var client: IPPClient

    init() {
        let saved = UserDefaults.standard.string(forKey: "printerHost") ?? "192.168.22.24"
        self.host = saved
        self.calibration = CalibrationStore().loadOrDefault()
        let ippClient = IPPClient(endpoint: IPPEndpoint(host: saved))
        self.client = ippClient
        self.scan = ScanModel(host: saved)
        self.jobs = JobsModel(client: ippClient)
        self.maxSheets = calibration.maxSheetsPerSignature
    }

    /// Points every client at a new address and re-reads everything.
    func changeHost(to newHost: String) async {
        host = newHost
        client = IPPClient(endpoint: IPPEndpoint(host: newHost))
        scan.reconnect(host: newHost)
        jobs.reconnect(client: client)
        await refreshAll()
    }

    func refreshAll() async {
        refreshDriverQueue()
        async let printer: Void = refresh()
        async let scanner: Void = scan.refresh()
        async let queue: Void = jobs.refresh()
        _ = await (printer, scanner, queue)
    }

    // MARK: - Printer

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        client = IPPClient(endpoint: IPPEndpoint(host: host))
        do {
            let (message, _) = try await client.getPrinterAttributes()
            capabilities = try CapabilitiesParser.parse(message)
            connectionError = nil
            rebuild()
        } catch {
            capabilities = nil
            connectionError = "\(error)"
        }
    }

    func identify() async {
        _ = try? await client.identifyPrinter()
    }

    // MARK: - Document

    func open(_ url: URL) {
        phase = .idle
        document = PDFInspector.inspect(url)
        rebuild()
    }

    func clearDocument() {
        document = nil
        job = nil
        refusal = nil
        phase = .idle
    }

    /// Re-derives the job whenever anything it depends on changes, so the
    /// pre-flight on screen is always the job that would actually be sent.
    func rebuild() {
        guard let document, document.isUsable, let capabilities else {
            job = nil; plainJob = nil; refusal = nil; return
        }

        if printMode == .document {
            job = nil
            let request = PlainJobRequest(
                documentName: document.url.deletingPathExtension().lastPathComponent,
                pageCount: document.pageCount,
                sourcePageBox: document.modalPageBox,
                copies: copies,
                colour: colour,
                duplex: duplex,
                staple: staple,
                punch: punch,
                quality: quality,
                collate: collate,
                tray: trayChoice,
                outputBin: outputBin,
                pageRange: parsedPageRange,
                pagesPerSheet: pagesPerSheet,
                mediaOverride: MediaOverride.covers(
                    front: coverFront, back: coverBack, pageCount: document.pageCount,
                    tray: coverTray, mediaType: coverMediaType),
                contentOptimise: contentOptimise
            )
            switch PlainJobBuilder.build(request, capabilities: capabilities) {
            case .success(let built): plainJob = built; refusal = nil
            case .failure(let why):   plainJob = nil;   refusal = why
            }
            return
        }
        plainJob = nil
        var options = BookletOptions()
        options.maxSheetsPerSignature = maxSheets
        if shrinkToSafeArea { options.safeAreaMargin = BookletOptions.deviceMargin }

        let request = BookletRequest(
            documentName: document.url.deletingPathExtension().lastPathComponent,
            pageCount: document.pageCount,
            sourcePageBox: document.modalPageBox,
            pageBoxes: document.pageBoxes,
            finishedSize: finishedSize,
            copies: copies,
            colour: colour,
            binding: binding,
            options: options
        )
        switch BookletJobBuilder.build(request, capabilities: capabilities, calibration: calibration) {
        case .success(let built): job = built; refusal = nil
        case .failure(let why):   job = nil;   refusal = why
        }
    }

    /// Regenerates the preview for the job as currently configured.
    func refreshPreview() async {
        guard showPreview, let job, let document else { preview.clear(); return }
        await preview.render(job: job, source: document.url)
    }

    // MARK: - Presets

    /// Captures the current choices for whichever mode is showing.
    func currentConfiguration() -> Preset.Configuration {
        switch printMode {
        case .booklet:
            return .booklet(BookletPreset(
                copies: copies, colour: colour, binding: binding,
                maxSheets: maxSheets, shrinkToSafeArea: shrinkToSafeArea))
        case .document:
            return .document(DocumentPreset(
                copies: copies, colour: colour, duplex: duplex, staple: staple,
                punch: punch, quality: quality, collate: collate, tray: trayChoice))
        }
    }

    func currentScanConfiguration() -> Preset.Configuration {
        .scan(ScanPreset(
            source: scan.source, colour: scan.colour, resolution: scan.resolution,
            duplex: scan.duplex, paperName: scan.regionPaper?.name,
            asJPEG: scan.asJPEG, removeBlankPages: scan.removeBlankPages))
    }

    /// Applies a preset, switching mode or section if needed so the effect is
    /// visible rather than silently applied somewhere the user is not looking.
    func apply(_ preset: Preset) {
        switch preset.configuration {
        case .booklet(let p):
            printMode = .booklet
            copies = p.copies
            colour = p.colour
            binding = p.binding
            maxSheets = p.maxSheets
            shrinkToSafeArea = p.shrinkToSafeArea
        case .document(let p):
            printMode = .document
            copies = p.copies
            colour = p.colour
            duplex = p.duplex
            staple = p.staple
            punch = p.punch
            quality = p.quality
            collate = p.collate
            trayChoice = p.tray
        case .scan(let p):
            scan.source = p.source
            scan.colour = p.colour
            scan.resolution = p.resolution
            scan.duplex = p.duplex
            scan.asJPEG = p.asJPEG
            scan.removeBlankPages = p.removeBlankPages
            scan.regionPaper = p.paperName.flatMap { name in
                PaperSize.known.first { $0.name == name }
            }
        }
        rebuild()
    }

    // MARK: - Section summaries
    //
    // Shown when a section is folded away, so a collapsed card never conceals a
    // setting that is actually doing something.

    var finishingSummary: String {
        var parts: [String] = []
        if staple != .none { parts.append(staple.label.lowercased()) }
        if punch != .none { parts.append(punch.label.lowercased()) }
        if quality != .normal { parts.append("high quality") }
        if let bin = outputBin { parts.append("to \(bin)") }
        return parts.isEmpty ? "No staple or punch" : parts.joined(separator: " · ")
    }
    var finishingIsActive: Bool {
        staple != .none || punch != .none || quality != .normal || outputBin != nil
    }

    var coversSummary: String {
        guard coverFront || coverBack else { return "None" }
        var which = [coverFront ? "front" : nil, coverBack ? "back" : nil].compactMap { $0 }
        if which.count == 2 { which = ["front and back"] }
        var parts = [which.joined()]
        if let coverMediaType { parts.append(coverMediaType.replacingOccurrences(of: "-", with: " ")) }
        if let coverTray { parts.append("from \(coverTray)") }
        return parts.joined(separator: " · ").capitalizedFirst
    }
    var coversAreActive: Bool { coverFront || coverBack }

    var handlingSummary: String {
        var parts: [String] = []
        if securePrint { parts.append("held for a passcode") }
        if sampleSet { parts.append("sample set") }
        if driverFold != .none { parts.append(driverFold.label.lowercased()) }
        if separatorsAfterSet { parts.append("separators") }
        if bindingShift > 0 {
            parts.append(String(format: "%.0f mm binding margin", bindingShift / 72 * 25.4))
        }
        if !accountingUserID.isEmpty { parts.append("account \(accountingUserID)") }
        return parts.isEmpty ? "Print straight away" : parts.joined(separator: " · ").capitalizedFirst
    }
    var handlingIsActive: Bool {
        securePrint || sampleSet || driverFold != .none || separatorsAfterSet
            || bindingShift > 0 || !accountingUserID.isEmpty
    }

    // MARK: - What this machine can offer

    /// Only the finishing positions the printer actually advertises, so the
    /// menus never offer something that would be refused.
    var availableStaples: [StapleOption] {
        guard let capabilities else { return [.none] }
        return StapleOption.allCases.filter { option in
            guard let e = option.ippEnum else { return true }
            return capabilities.finishings.contains(e)
        }
    }

    var availablePunches: [PunchOption] {
        guard let capabilities else { return [.none] }
        return PunchOption.allCases.filter { option in
            guard let e = option.ippEnum else { return true }
            return capabilities.finishings.contains(e)
        }
    }

    /// Finished sizes this printer can actually make a booklet from — the sheet
    /// must be a size it supports.
    /// The most sheets the stitcher will take, so the control cannot offer a
    /// value that would then be quietly reduced.
    var hardwareSheetLimit: Int { calibration.hardwareSheetLimit }

    var availableFinishedSizes: [PaperSize] {
        guard let capabilities else { return PaperSize.bookletFinishedSizes }
        return PaperSize.bookletFinishedSizes.filter { size in
            guard let sheet = size.doubledForBooklet else { return false }
            return capabilities.supportedMedia.contains(sheet.ippKeyword)
        }
    }

    /// Stock types worth offering for covers, in a sensible order.
    var coverMediaTypes: [String] {
        let preferred = ["stationery-heavyweight", "cardstock", "stationery-coated",
                         "stationery-heavyweight-coated", "stationery"]
        guard let capabilities else { return preferred }
        return preferred.filter { capabilities.mediaTypes.contains($0) }
    }

    var availableOutputBins: [String] {
        capabilities.map { Array($0.outputBins).sorted() } ?? []
    }

    var selectableTrays: [Tray] {
        capabilities?.trays.filter { $0.source != "auto" && !$0.isUnavailable } ?? []
    }

    // MARK: - Printing

    /// Sends an ordinary document: no imposition, the file as it is.
    func printDocument() async {
        guard let plainJob, let document else { return }

        if usesDriverRoute {
            await printViaDriver()
            return
        }
        phase = .printing(booklet: 1, of: 1)
        do {
            let name = document.url.deletingPathExtension().lastPathComponent

            // The printer refuses number-up above 1, so pages-per-sheet has to
            // be laid out here and sent as ordinary pages.
            var documentURL = document.url
            var temporary: URL?
            if pagesPerSheet > 1 {
                phase = .imposing
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("nup-\(UUID().uuidString.prefix(8))")
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
                let output = directory.appendingPathComponent("\(name).pdf")
                let plan = NUpImposer.plan(
                    sourcePages: document.pageBoxes,
                    sheetBox: (plainJob.paper ?? .a4).portraitPoints,
                    options: .init(perSheet: pagesPerSheet))
                _ = try await ImposedPDFRenderer().render(
                    nUp: plan, source: document.url, to: output)
                documentURL = output
                temporary = directory
                phase = .printing(booklet: 1, of: 1)
            }
            defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
            let validated = try await client.validateJob(
                jobName: name, jobAttributes: plainJob.attributes)
            guard validated.status.isSuccess else {
                phase = .failed("The printer refused the job: \(validated.status)")
                return
            }
            let reply = try await client.printJob(
                jobName: name,
                jobAttributes: plainJob.attributes,
                document: try Data(contentsOf: documentURL))
            guard reply.status.isSuccess else {
                phase = .failed("The printer rejected the job: \(reply.status)")
                return
            }
            if !reply.unsupportedAttributes.isEmpty {
                let dropped = reply.unsupportedAttributes.map(\.name).joined(separator: ", ")
                phase = .failed("The printer ignored: \(dropped). Output may be wrong.")
                return
            }
            phase = .finished("Sent to the printer.")
            await jobs.refresh()
        } catch {
            phase = .failed("\(error)")
        }
    }

    /// Sends through the Xerox filter chain, for the features IPP cannot carry.
    private func printViaDriver() async {
        guard let document else { return }
        guard let queue = driverQueue else {
            phase = .failed(driverQueueProblem
                ?? "No print queue on this Mac is set up for this printer.")
            return
        }
        phase = .printing(booklet: 1, of: 1)

        let request = driverRequest
        let options = DriverOptionBuilder.options(for: request)
        let runner = DriverJobRunner()

        let mismatches = runner.unsupportedOptions(options, on: queue)
        guard mismatches.isEmpty else {
            phase = .failed("This queue does not offer: \(mismatches.joined(separator: ", "))")
            return
        }

        do {
            let submission = try runner.submit(
                file: document.url, to: queue,
                options: options, jobName: request.jobName)
            if case .secure = request.jobType {
                phase = .finished("Held at the printer. Enter the passcode at the panel "
                    + "to release it — it cannot be released from here.")
            } else if case .sampleSet = request.jobType {
                phase = .finished("One set printed. Release or delete the rest at the panel.")
            } else {
                phase = .finished("Sent through the Xerox driver as job "
                    + "\(submission.jobID.map(String.init) ?? "?").")
            }
            await jobs.refresh()
        } catch {
            phase = .failed("\(error)")
        }
    }

    func printBooklet() async {
        guard let job, let document else { return }
        phase = .imposing
        do {
            let outDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("Booklet-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: outDir) }

            let renderer = ImposedPDFRenderer()
            var rendered: [(SignatureJob, URL)] = []
            for signatureJob in job.jobs {
                var slice = job.plan
                slice.sides = Array(job.plan.sides[signatureJob.sideRange])
                let url = outDir.appendingPathComponent("b\(signatureJob.signature.index + 1).pdf")
                _ = try await renderer.render(plan: slice, source: document.url, to: url)
                rendered.append((signatureJob, url))
            }

            for (index, entry) in rendered.enumerated() {
                phase = .printing(booklet: index + 1, of: rendered.count)
                let (signatureJob, url) = entry

                let validated = try await client.validateJob(
                    jobName: signatureJob.jobName, jobAttributes: signatureJob.attributes)
                guard validated.status.isSuccess else {
                    phase = .failed("The printer refused the job: \(validated.status)")
                    return
                }

                let reply = try await client.printJob(
                    jobName: signatureJob.jobName,
                    jobAttributes: signatureJob.attributes,
                    document: try Data(contentsOf: url))
                guard reply.status.isSuccess else {
                    phase = .failed("The printer rejected booklet \(index + 1): \(reply.status)")
                    return
                }
                // A success code can still mean the job was quietly altered, and
                // this printer refuses ipp-attribute-fidelity, so the reply is
                // the only place that shows up.
                if !reply.unsupportedAttributes.isEmpty {
                    let dropped = reply.unsupportedAttributes.map(\.name).joined(separator: ", ")
                    phase = .failed("The printer ignored: \(dropped). Output may be wrong.")
                    return
                }
            }

            let n = rendered.count
            phase = .finished(n == 1
                ? "Booklet sent. Collect it from the booklet tray."
                : "\(n) booklets sent. Collect them from the booklet tray.")
            await jobs.refresh()
        } catch {
            phase = .failed("\(error)")
        }
    }
}

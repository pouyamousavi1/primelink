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

enum PaperChoice: Hashable {
    case matchDocument, envelope(PaperSize), custom
}

enum WatermarkChoice: String, CaseIterable, Hashable {
    case none, draft, confidential, copy, custom

    var label: String {
        switch self {
        case .none: return "None"
        case .draft: return "DRAFT"
        case .confidential: return "CONFIDENTIAL"
        case .copy: return "COPY"
        case .custom: return "Custom…"
        }
    }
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

    var paperChoice: PaperChoice = .matchDocument { didSet { rebuild() } }
    var customWidthMM: Double = 210 { didSet { rebuild() } }
    var customHeightMM: Double = 660 { didSet { rebuild() } }
    var watermark: WatermarkChoice = .none { didSet { rebuild() } }
    var customWatermark = "" { didSet { rebuild() } }

    var paperOverride: PaperSize? {
        switch paperChoice {
        case .matchDocument: return nil
        case .envelope(let size): return size
        case .custom: return .custom(widthMM: customWidthMM, heightMM: customHeightMM)
        }
    }

    var watermarkText: String? {
        switch watermark {
        case .none: return nil
        case .custom:
            let text = customWatermark.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        default: return watermark.label
        }
    }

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
    private(set) var hardwareMatchError: String?
    private(set) var isMatchingHardware = false

    var securePrint = false { didSet { rebuild() } }
    var securePasscode = "" { didSet { rebuild() } }
    var sampleSet = false { didSet { rebuild() } }
    var driverFold: DriverFold = .none { didSet { rebuild() } }
    var squareFold: SquareFold = .off { didSet { rebuild() } }
    var trimBooklet = false { didSet { rebuild() } }
    var delayPrint = false { didSet { rebuild() } }
    var delayUntil: Date = Date().addingTimeInterval(3600) { didSet { rebuild() } }
    var storeInMailbox = false { didSet { rebuild() } }
    var mailboxNumber: Int = 1 { didSet { rebuild() } }
    var driverPunch: DriverPunch = .none { didSet { rebuild() } }
    var enhancedGloss = false { didSet { rebuild() } }
    var skipBlankPages = false { didSet { rebuild() } }
    var mirror = false { didSet { rebuild() } }
    var bannerSheet = false { didSet { rebuild() } }
    var blankCovers = false { didSet { rebuild() } }
    var separatorsAfterSet = false { didSet { rebuild() } }
    var separatorTray: String? = nil { didSet { rebuild() } }
    var bindingShift: Double = 0 { didSet { rebuild() } }
    var accountingUserID = "" { didSet { rebuild() } }
    var accountingAccountID = "" { didSet { rebuild() } }

    /// The driver-route job these settings describe.
    var driverRequest: DriverJobRequest {
        let jobType: DriverJobType
        if securePrint {
            jobType = .secure(passcode: securePasscode)
        } else if sampleSet {
            jobType = .sampleSet
        } else if storeInMailbox {
            jobType = .store(mailbox: mailboxNumber)
        } else if delayPrint {
            jobType = .delayed(at: delayUntil)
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
            paper: paperOverride ?? plainJob?.paper ?? document?.paper,
            tray: paperOverride == nil ? trayChoice : "manual",
            jobType: jobType,
            fold: driverFold,
            squareFold: canSquareFold ? squareFold : .off,
            trimBooklet: canSquareFold && trimBooklet,
            frontCoverTray: coverFront ? coverTray : nil,
            backCoverTray: coverBack ? coverTray : nil,
            separatorsAfterEachSet: separatorsAfterSet,
            separatorTray: separatorTray,
            imageShift: bindingShift == 0 ? nil
                : (side1: Points(bindingShift), side2: Points(bindingShift)),
            accounting: accounting,
            punch: driverPunch,
            enhancedGloss: enhancedGloss,
            skipBlankPages: skipBlankPages,
            mirror: mirror,
            bannerSheet: bannerSheet,
            blankCovers: blankCovers)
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

    var canSquareFold: Bool {
        (driverFold == .bookletFold || driverFold == .bookletFoldAndStaple)
            && driverQueue?.supportsSquareFold == true
    }

    var availableDriverPunches: [DriverPunch] {
        guard let driverQueue else { return [.none] }
        return DriverPunch.allCases.filter {
            switch $0 {
            case .none: return true
            case .swedish: return driverQueue.supports("XRPunchOption", "SwedishPunch")
            case .coil: return driverQueue.supportsCoilPunch
            }
        }
    }

    /// Keep the administrator prompt and its process wait off the main actor.
    func matchQueueToHardware() async {
        guard let queue = driverQueue, !isMatchingHardware else { return }
        isMatchingHardware = true
        hardwareMatchError = nil
        defer { isMatchingHardware = false }
        do {
            try await Task.detached {
                try DriverQueueFinder().applyInstallables(FittedHardware.installables, to: queue)
            }.value
            refreshDriverQueue()
            hardwareMatchError = driverQueueProblem
        } catch {
            hardwareMatchError = "\(error)"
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
                // These trays are declared by the driver and absent from IPP.
                tray: paperOverride == nil && (trayChoice == "tray-6" || trayChoice == "tray-7") ? nil : trayChoice,
                outputBin: outputBin,
                pageRange: parsedPageRange,
                pagesPerSheet: pagesPerSheet,
                mediaOverride: MediaOverride.covers(
                    front: coverFront, back: coverBack, pageCount: document.pageCount,
                    tray: coverTray, mediaType: coverMediaType),
                contentOptimise: contentOptimise,
                paperOverride: paperOverride
            )
            switch PlainJobBuilder.build(request, capabilities: capabilities) {
            case .success(var built):
                if paperOverride?.isExtraLong == true,
                   driverFold != .none || driverPunch != .none {
                    built.findings.append(Finding(.blocking, .extraLongSheet,
                        "Extra-long sheets cannot be folded or punched."))
                    plainJob = nil
                    refusal = BookletRefusal(built.findings)
                } else {
                    plainJob = built
                    refusal = nil
                }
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
            asJPEG: scan.asJPEG, removeBlankPages: scan.removeBlankPages,
            intent: scan.intent, brightness: scan.brightness, contrast: scan.contrast,
            sharpen: scan.sharpen, fileSize: scan.fileSize, makeSearchable: scan.makeSearchable))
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
            scan.intent = p.intent ?? .document
            scan.brightness = p.brightness ?? 0
            scan.contrast = p.contrast ?? 0
            scan.sharpen = p.sharpen ?? 0
            scan.fileSize = p.fileSize ?? .normal
            scan.makeSearchable = p.makeSearchable ?? false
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
        if let watermarkText { parts.append("watermark: \(watermarkText)") }
        if let bin = outputBin { parts.append("to \(bin)") }
        return parts.isEmpty ? "No staple or punch" : parts.joined(separator: " · ")
    }
    var finishingIsActive: Bool {
        staple != .none || punch != .none || quality != .normal || outputBin != nil || watermarkText != nil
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
        switch driverRequest.jobType {
        case .normal: break
        case .secure: parts.append("held for a passcode")
        case .sampleSet: parts.append("sample set")
        case .store(let mailbox): parts.append("saved to mailbox \(mailbox)")
        case .delayed(let date):
            parts.append("delayed to \(date.formatted(date: .omitted, time: .shortened))")
        }
        if canSquareFold && squareFold != .off { parts.append("square fold") }
        if canSquareFold && trimBooklet { parts.append("trimmed") }
        if driverPunch == .swedish { parts.append("swedish 4-hole") }
        if driverPunch == .coil { parts.append("coil punch") }
        if enhancedGloss { parts.append("enhanced gloss") }
        if skipBlankPages { parts.append("skip blanks") }
        if mirror { parts.append("mirrored") }
        if bannerSheet { parts.append("banner sheet") }
        if blankCovers && (coverFront || coverBack) { parts.append("blank covers") }
        if driverFold != .none { parts.append(driverFold.label.lowercased()) }
        if separatorsAfterSet { parts.append("separators") }
        if bindingShift > 0 {
            parts.append(String(format: "%.0f mm binding margin", bindingShift / 72 * 25.4))
        }
        if !accountingUserID.isEmpty { parts.append("account \(accountingUserID)") }
        return parts.isEmpty ? "Print straight away" : parts.joined(separator: " · ").capitalizedFirst
    }
    var handlingIsActive: Bool {
        securePrint || sampleSet || storeInMailbox || delayPrint
            || driverFold != .none || (canSquareFold && (squareFold != .off || trimBooklet))
            || driverPunch != .none || enhancedGloss || skipBlankPages || mirror || bannerSheet
            || (blankCovers && (coverFront || coverBack)) || separatorsAfterSet
            || bindingShift > 0 || !accountingUserID.isEmpty || !accountingAccountID.isEmpty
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

    var extraDriverTrays: [String] {
        (driverQueue?.extraTrays ?? []).filter { source in
            !selectableTrays.contains { $0.source == source }
        }
    }

    // MARK: - Printing

    /// Stamping happens once before any route transforms the document.
    private func watermarkedSource(_ source: URL) throws -> URL? {
        guard let watermarkText else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("watermark-\(UUID().uuidString).pdf")
        do {
            try Watermark.stamp(source, text: watermarkText, to: url)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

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
            let stamped = try watermarkedSource(document.url)
            defer { if let stamped { try? FileManager.default.removeItem(at: stamped) } }
            var documentURL = stamped ?? document.url
            var temporary: URL?
            defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
            if pagesPerSheet > 1 {
                phase = .imposing
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("nup-\(UUID().uuidString.prefix(8))")
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
                temporary = directory
                let output = directory.appendingPathComponent("\(name).pdf")
                let plan = NUpImposer.plan(
                    sourcePages: document.pageBoxes,
                    sheetBox: (plainJob.paper ?? .a4).portraitPoints,
                    options: .init(perSheet: pagesPerSheet))
                _ = try await ImposedPDFRenderer().render(
                    nUp: plan, source: documentURL, to: output)
                documentURL = output
                phase = .printing(booklet: 1, of: 1)
            }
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
        if case .secure(let passcode) = request.jobType, passcode.isEmpty {
            phase = .failed("Enter a passcode before sending a secure job.")
            return
        }
        let options = DriverOptionBuilder.options(for: request)
        let runner = DriverJobRunner()

        let mismatches = runner.unsupportedOptions(options, on: queue)
        guard mismatches.isEmpty else {
            phase = .failed("This queue does not offer: \(mismatches.joined(separator: ", "))")
            return
        }

        do {
            let stamped = try watermarkedSource(document.url)
            defer { if let stamped { try? FileManager.default.removeItem(at: stamped) } }
            let submission = try runner.submit(
                file: stamped ?? document.url, to: queue,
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
            let stamped = try watermarkedSource(document.url)
            defer { if let stamped { try? FileManager.default.removeItem(at: stamped) } }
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
                _ = try await renderer.render(plan: slice, source: stamped ?? document.url, to: url)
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

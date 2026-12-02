import Foundation
import IPPCore
import Capabilities
import Imposition
import DeviceCalibration
import Units

/// One IPP job. A saddle-stitched booklet that exceeds the stitcher's limit
/// becomes several of these, because `multiple-document-jobs-supported` is false
/// on this device and `finishings=13` stitches per job — putting two signatures
/// in one job would try to staple the lot.
public struct SignatureJob: Hashable, Sendable {
    public var signature: Signature
    public var jobName: String
    public var attributes: [IPPAttribute]
    /// Sides of the imposed PDF belonging to this signature, as page indices.
    public var sideRange: Range<Int>
}

public struct BookletJob: Sendable {
    public var plan: ImpositionPlan
    public var sheet: PaperSize
    public var sourcePaper: PaperSize
    public var finishedPaper: PaperSize
    public var tray: Tray
    public var jobs: [SignatureJob]
    public var findings: [Finding]

    public var totalSheets: Int { plan.signatures.reduce(0) { $0 + $1.sheetCount } }
    public var bookletCount: Int { plan.signatures.count }

    /// A plain-language summary for the pre-flight panel.
    public var summary: String {
        let booklets = bookletCount == 1 ? "1 booklet" : "\(bookletCount) booklets"
        let copies = jobs.first?.attributes
            .first { $0.name == "copies" }?.asInt ?? 1
        let copyText = copies > 1 ? " x \(copies) copies" : ""
        return "\(finishedPaper.name) booklet on \(sheet.name) from \(tray.source) — "
            + "\(totalSheets) sheet\(totalSheets == 1 ? "" : "s"), \(booklets)\(copyText)"
    }
}

public enum BookletJobBuilder {

    /// Turns a request plus live capabilities into either a ready job or the
    /// reasons it cannot be made.
    ///
    /// Capabilities must be read immediately beforehand, never cached from
    /// launch: someone can change a tray's paper at the control panel between
    /// two jobs, and the whole correctness argument rests on knowing what is
    /// actually loaded.
    public static func build(
        _ request: BookletRequest,
        capabilities: PrinterCapabilities,
        calibration: DeviceCalibration
    ) -> Result<BookletJob, BookletRefusal> {
        var findings: [Finding] = []

        // 1. What size should the finished pages be?
        //
        // When the user has chosen a finished size, the source size stops being
        // a gate: anything can be scaled to fit. Only when they have not do we
        // fall back to classifying the source and refusing what we cannot name.
        let sourcePaper = PaperSize.classify(request.sourcePageBox)
        let finishedPaper: PaperSize
        if let chosen = request.finishedSize {
            finishedPaper = chosen
            if sourcePaper == nil {
                let w = Int(request.sourcePageBox.width.millimetres.value.rounded())
                let h = Int(request.sourcePageBox.height.millimetres.value.rounded())
                findings.append(Finding(
                    .warning, .unrecognisedPageSize,
                    "The pages are \(w) x \(h) mm, which is not a standard size.",
                    remedy: "They will be scaled to fit \(chosen.name)."))
            }
        } else if let sourcePaper {
            finishedPaper = sourcePaper
        } else {
            let w = Int(request.sourcePageBox.width.millimetres.value.rounded())
            let h = Int(request.sourcePageBox.height.millimetres.value.rounded())
            return .failure(BookletRefusal([Finding(
                .blocking, .unrecognisedPageSize,
                "The pages are \(w) x \(h) mm, which is not a size I recognise.",
                remedy: "Choose a finished booklet size and I will scale them to fit."
            )]))
        }

        // 2. What sheet does a booklet of that size need?
        guard let sheet = finishedPaper.doubledForBooklet else {
            return .failure(BookletRefusal([Finding(
                .blocking, .noSheetSizeForPage,
                "A \(finishedPaper.name) booklet needs sheets twice that size, "
                    + "which this printer does not take.",
                remedy: "Choose a smaller finished size — A4 pages make an A3 booklet."
            )]))
        }
        guard capabilities.supportedMedia.contains(sheet.ippKeyword) else {
            return .failure(BookletRefusal([Finding(
                .blocking, .noSheetSizeForPage,
                "This printer does not support \(sheet.name) paper, which a "
                    + "\(finishedPaper.name) booklet requires."
            )]))
        }

        // 3. Which tray can actually feed it? Feed direction is a correctness
        //    constraint, not a preference — IPP will happily accept a job from a
        //    long-edge-fed tray and produce something the folder cannot use.
        let tray: Tray
        if let forced = request.trayOverride {
            guard let found = capabilities.trays.first(where: { $0.source == forced }) else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .noShortEdgeTray,
                    "There is no tray called \(forced) on this printer."
                )]))
            }
            if !found.feed.canFold {
                findings.append(Finding(
                    .warning, .trayCannotFold,
                    "\(forced) feeds \(found.feed.rawValue). The folder needs "
                        + "short-edge-first, so this job will probably not fold.",
                    remedy: "Let the app choose the tray, or load this one short-edge-first."
                ))
            }
            tray = found
        } else {
            guard let chosen = capabilities.traysThatCanFold(sheet).first else {
                return .failure(BookletRefusal([.noShortEdgeTray(sheet: sheet, capabilities: capabilities)]))
            }
            tray = chosen
        }

        // 4. Can the machine fold and staple at all?
        if !capabilities.supportsBookletMaker() {
            return .failure(BookletRefusal([Finding(
                .blocking, .bookletMakerUnsupported,
                "This printer does not report a booklet maker, so it cannot fold "
                    + "or staple a booklet."
            )]))
        }

        // 5. Impose — or stand aside, if this device turns out to do it itself.
        var options = calibration.apply(to: request.options)
        options.binding = request.binding

        let plan: ImpositionPlan
        if calibration.deviceImposes {
            plan = Imposer.passthroughPlan(
                pageCount: request.pageCount,
                sourcePageBox: request.sourcePageBox,
                options: options
            )
        } else {
            // Real page boxes, not the classified size: snapping to the nearest
            // stock size would discard up to the classifier's tolerance before
            // the geometry is computed.
            plan = Imposer.plan(
                sourcePages: request.resolvedPageBoxes,
                finishedPageBox: finishedPaper.portraitPoints,
                sheetBox: sheet.portraitPoints,
                options: options
            )
        }
        guard !plan.signatures.isEmpty else {
            return .failure(BookletRefusal([Finding(
                .blocking, .unrecognisedPageSize,
                "The document has no pages to print."
            )]))
        }

        findings.append(contentsOf: advisories(
            request: request, plan: plan, sheet: sheet, finished: finishedPaper,
            sourcePaper: sourcePaper, tray: tray,
            capabilities: capabilities, calibration: calibration
        ))

        // 6. One job per signature.
        var jobs: [SignatureJob] = []
        var sideCursor = 0
        for signature in plan.signatures {
            let sideCount = plan.mode == .imposed ? signature.sheetCount * 2 : 0
            let name = plan.signatures.count > 1
                ? "\(request.documentName) — booklet \(signature.index + 1) of \(plan.signatures.count)"
                : request.documentName
            jobs.append(SignatureJob(
                signature: signature,
                jobName: name,
                attributes: attributes(
                    request: request, sheet: sheet, tray: tray,
                    capabilities: capabilities, calibration: calibration
                ),
                sideRange: sideCursor ..< (sideCursor + sideCount)
            ))
            sideCursor += sideCount
        }

        let job = BookletJob(
            plan: plan, sheet: sheet, sourcePaper: sourcePaper ?? finishedPaper,
            finishedPaper: finishedPaper,
            tray: tray, jobs: jobs, findings: findings
        )
        return findings.hasBlocker ? .failure(BookletRefusal(findings)) : .success(job)
    }

    // MARK: - Attributes

    /// Builds the job attributes, filtered against what the device says it
    /// accepts.
    ///
    /// Notable omissions, each measured rather than assumed:
    ///   · `media` — conflicts with `media-col`, and `media-col` is required to
    ///     name the tray.
    ///   · `media-type` — read from the tray at build time if at all; pinning it
    ///     only creates a way to fail when someone changes the paper.
    ///   · `output-bin` — no advertised bin is identifiably the booklet tray, so
    ///     the finisher routes it.
    ///   · `ipp-attribute-fidelity` — advertised as supported, rejected in
    ///     practice. Sending it achieves nothing but a warning on every job.
    ///   · `orientation-requested`, `number-up` — the page box already says
    ///     everything, and this device refuses number-up above 1 anyway.
    static func attributes(
        request: BookletRequest,
        sheet: PaperSize,
        tray: Tray,
        capabilities: PrinterCapabilities,
        calibration: DeviceCalibration
    ) -> [IPPAttribute] {
        var mediaColMembers: [IPPAttribute] = [
            IPPAttribute(name: "media-size", value: .collection([
                IPPAttribute(name: "x-dimension", value: .integer(sheet.ippSize.xDimension.value)),
                IPPAttribute(name: "y-dimension", value: .integer(sheet.ippSize.yDimension.value)),
            ])),
            IPPAttribute(name: "media-source", value: .keyword(tray.source)),
        ]
        // Only pin the media type when the tray itself reported one we can name.
        if let type = tray.mediaType, capabilities.mediaTypes.contains(type) {
            mediaColMembers.append(IPPAttribute(name: "media-type", value: .keyword(type)))
        }

        let candidates: [IPPAttribute] = [
            IPPAttribute(name: "media-col", value: .collection(mediaColMembers)),
            IPPAttribute(name: "sides", value: .keyword(calibration.sides)),
            IPPAttribute(name: "finishings",
                         values: calibration.bookletFinishings.map { .enumValue($0) }),
            IPPAttribute(name: "print-scaling", value: .keyword("none")),
            IPPAttribute(name: "print-color-mode", value: .keyword(request.colour.ippValue)),
            IPPAttribute(name: "copies", value: .integer(max(1, min(request.copies, capabilities.maxCopies)))),
            IPPAttribute(name: "sheet-collate", value: .keyword("collated")),
            IPPAttribute(name: "multiple-document-handling",
                         value: .keyword("separate-documents-collated-copies")),
        ]

        return candidates.filter { capabilities.jobCreationAttributes.contains($0.name) }
    }

    // MARK: - Advisories

    /// Why this could not be one booklet. Whether the limit is the machine's or
    /// a setting matters, because they call for different responses — one is a
    /// fact to accept, the other a number to change.
    static func splitReason(
        plan: ImpositionPlan, request: BookletRequest, calibration: DeviceCalibration
    ) -> String {
        let total = plan.signatures.reduce(0) { $0 + $1.sheetCount }
        if total > calibration.hardwareSheetLimit {
            return "\(total) sheets is more than the stitcher can staple at once "
                + "(\(calibration.hardwareSheetLimit) on ordinary paper), so this cannot be "
                + "a single booklet."
        }
        return "\(total) sheets is over the \(request.options.maxSheetsPerSignature)-sheet "
            + "limit currently set — raising it to \(total) would make this one booklet."
    }

    static func advisories(
        request: BookletRequest,
        plan: ImpositionPlan,
        sheet: PaperSize,
        finished: PaperSize,
        sourcePaper: PaperSize?,
        tray: Tray,
        capabilities: PrinterCapabilities,
        calibration: DeviceCalibration
    ) -> [Finding] {
        var findings: [Finding] = []

        if !capabilities.isAcceptingJobs {
            findings.append(Finding(
                .blocking, .notAcceptingJobs,
                "The printer is not accepting jobs at the moment."
            ))
        }

        if !capabilities.errorReasons.isEmpty {
            findings.append(Finding(
                .warning, .printerError,
                "The printer reports: \(capabilities.errorReasons.joined(separator: ", ")).",
                remedy: "The job will still queue, but check the panel if nothing comes out."
            ))
        }

        // A one-sheet booklet folds but does not staple — the stitcher has a
        // minimum. Saying so up front stops it looking like a failure.
        if let minimum = calibration.minimumSheetsForStaple {
            let small = plan.signatures.filter { $0.sheetCount < minimum }
            if !small.isEmpty {
                findings.append(Finding(
                    .warning, .singleSheetWillNotStaple,
                    "\(small.count == plan.signatures.count ? "This booklet" : "\(small.count) of the booklets") "
                        + "\(small.count == 1 ? "is" : "are") only "
                        + "\(small.map { String($0.sheetCount) }.joined(separator: "/")) sheet"
                        + "\(small.first!.sheetCount == 1 ? "" : "s") — the stitcher needs at least "
                        + "\(minimum), so it will be folded but not stapled.",
                    remedy: "That is the machine's minimum, not a fault."
                ))
            }
        }

        if request.colour == .colour && capabilities.colourIsDegraded {
            findings.append(Finding(
                .warning, .colourDegraded,
                "Colour output will be degraded — \(capabilities.exhaustedColourParts.joined(separator: ", "))"
                    + " \(capabilities.exhaustedColourParts.count == 1 ? "is" : "are") exhausted.",
                remedy: "Black and white will print normally."
            ))
        }

        if plan.signatures.count > 1 {
            let sizes = plan.signatures.map { "\($0.sheetCount)" }.joined(separator: " + ")
            findings.append(Finding(
                .info, .bookletSplitIntoSignatures,
                "\(splitReason(plan: plan, request: request, calibration: calibration)) "
                    + "It will print as \(plan.signatures.count) booklets of \(sizes) sheets."
            ))
        }

        // The stitcher's 30-sheet capacity assumes 60-90 g/m2. It falls to 20 at
        // 91-105 and 15 at 106-128 (User Guide p.309), and nothing in IPP
        // reports what weight is actually loaded — so a thick booklet gets one
        // quiet line rather than a guess.
        if let biggest = plan.signatures.map(\.sheetCount).max(),
           biggest > calibration.hardwareSheetLimit {
            findings.append(Finding(
                .warning, .overStapleCapacity,
                "\(biggest) sheets in one booklet is more than the stitcher's "
                    + "\(calibration.hardwareSheetLimit)-sheet capacity on ordinary paper.",
                remedy: "It will still be sent as one booklet; it may staple poorly or jam."))
        } else if let biggest = plan.signatures.map(\.sheetCount).max(), biggest > 20 {
            findings.append(Finding(
                .info, .bookletSplitIntoSignatures,
                "\(biggest) sheets in one booklet. Fine on ordinary paper; if this is "
                    + "heavier than about 90 g/m² the stitcher takes fewer."))
        }

        if plan.totalBlanks > 0 {
            findings.append(Finding(
                .info, .blankPagesAdded,
                "\(plan.totalBlanks) blank page\(plan.totalBlanks == 1 ? "" : "s") added at the end, "
                    + "because a booklet needs a multiple of four."
            ))
        }

        let pageScales = Set(plan.sides.flatMap(\.placements)
            .filter { $0.sourcePage != nil }
            .map { ($0.pageScale * 1000).rounded() / 1000 })
        if let scale = pageScales.first, pageScales.count == 1, abs(scale - 1.0) > 0.002 {
            let from = sourcePaper?.name
                ?? "\(Int(request.sourcePageBox.width.millimetres.value.rounded()))"
                 + " x \(Int(request.sourcePageBox.height.millimetres.value.rounded())) mm"
            findings.append(Finding(
                .info, .pagesResized,
                "\(from) pages will be scaled to \(String(format: "%.0f%%", scale * 100)) "
                    + "to fit \(finished.name), then printed two-up on \(sheet.name)."))
        } else if pageScales.count > 1 {
            findings.append(Finding(
                .info, .pagesResized,
                "This document mixes page sizes; each page is scaled on its own "
                    + "to fit \(finished.name). Nothing is cropped."))
        }

        if plan.contentScale < 1.0 {
            findings.append(Finding(
                .info, .contentScaled,
                "Content scaled to \(String(format: "%.1f%%", plan.contentScale * 100)) "
                    + "so nothing falls in the printer's unprintable border."
            ))
        }

        // The booklet tray holds 20 sets, or 16 once a set reaches 17 sheets.
        let sets = plan.signatures.count * max(1, request.copies)
        let biggest = plan.signatures.map(\.sheetCount).max() ?? 0
        let trayLimit = biggest >= 17 ? 16 : 20
        if sets > trayLimit {
            findings.append(Finding(
                .warning, .bookletTrayOverflow,
                "This run makes \(sets) booklets, but the booklet tray holds about \(trayLimit).",
                remedy: "Empty the booklet tray partway through."
            ))
        }

        // IPP gives a percentage, not a sheet count, so this is a rough guard.
        let sheetsNeeded = plan.signatures.reduce(0) { $0 + $1.sheetCount } * max(1, request.copies)
        if let level = tray.levelPercent, level <= 25 {
            findings.append(Finding(
                .warning, .trayRunningLow,
                "\(tray.source) is about \(level)% full and this job needs \(sheetsNeeded) sheets.",
                remedy: "Top it up to avoid stopping mid-run."
            ))
        }

        return findings
    }
}

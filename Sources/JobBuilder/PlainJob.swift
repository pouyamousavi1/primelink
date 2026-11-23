import Foundation
import IPPCore
import Capabilities
import Units

// Ordinary documents: no imposition, no folding. Everything here is a direct
// IPP attribute, and every finishing combination below was confirmed accepted
// by Validate-Job against the real machine before being offered in the UI.

public enum StapleOption: String, CaseIterable, Hashable, Sendable, Codable {
    case none, topLeft, topRight, bottomLeft, bottomRight
    case dualLeft, dualTop, dualRight, dualBottom

    /// IPP finishing enum, or nil for "no stapling".
    public var ippEnum: Int? {
        switch self {
        case .none:        return nil
        case .topLeft:     return 20
        case .bottomLeft:  return 21
        case .topRight:    return 22
        case .bottomRight: return 23
        case .dualLeft:    return 28
        case .dualTop:     return 29
        case .dualRight:   return 30
        case .dualBottom:  return 31
        }
    }

    public var label: String {
        switch self {
        case .none:        return "No staple"
        case .topLeft:     return "Top left"
        case .topRight:    return "Top right"
        case .bottomLeft:  return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .dualLeft:    return "Two, left edge"
        case .dualTop:     return "Two, top edge"
        case .dualRight:   return "Two, right edge"
        case .dualBottom:  return "Two, bottom edge"
        }
    }
}

public enum PunchOption: String, CaseIterable, Hashable, Sendable, Codable {
    case none
    case dualLeft, dualTop, dualRight, dualBottom
    case quadLeft, quadTop, quadRight, quadBottom

    public var ippEnum: Int? {
        switch self {
        case .none:       return nil
        case .dualLeft:   return 74
        case .dualTop:    return 75
        case .dualRight:  return 76
        case .dualBottom: return 77
        case .quadLeft:   return 82
        case .quadTop:    return 83
        case .quadRight:  return 84
        case .quadBottom: return 85
        }
    }

    public var label: String {
        switch self {
        case .none:       return "No punch"
        case .dualLeft:   return "2 holes, left"
        case .dualTop:    return "2 holes, top"
        case .dualRight:  return "2 holes, right"
        case .dualBottom: return "2 holes, bottom"
        case .quadLeft:   return "4 holes, left"
        case .quadTop:    return "4 holes, top"
        case .quadRight:  return "4 holes, right"
        case .quadBottom: return "4 holes, bottom"
        }
    }
}

public enum DuplexOption: String, CaseIterable, Hashable, Sendable, Codable {
    case oneSided, longEdge, shortEdge

    public var ippValue: String {
        switch self {
        case .oneSided:  return "one-sided"
        case .longEdge:  return "two-sided-long-edge"
        case .shortEdge: return "two-sided-short-edge"
        }
    }

    public var label: String {
        switch self {
        case .oneSided:  return "Single sided"
        case .longEdge:  return "Double sided"
        case .shortEdge: return "Double sided, flip short edge"
        }
    }
}

public enum PrintQuality: String, CaseIterable, Hashable, Sendable, Codable {
    case normal, high
    public var ippEnum: Int { self == .normal ? 4 : 5 }
    public var label: String { self == .normal ? "Normal" : "High" }
}

public struct PlainJobRequest: Hashable, Sendable {
    public var documentName: String
    public var pageCount: Int
    public var sourcePageBox: PointSize
    public var copies: Int
    public var colour: ColourChoice
    public var duplex: DuplexOption
    public var staple: StapleOption
    public var punch: PunchOption
    public var quality: PrintQuality
    public var collate: Bool
    /// nil lets the printer choose a tray holding the right size.
    public var tray: String?
    public var outputBin: String?
    /// 1-based inclusive page range, nil for the whole document.
    public var pageRange: ClosedRange<Int>?
    /// Arrange several source pages on each sheet.
    ///
    /// The printer reports `number-up-supported = 1` and refuses more, so the
    /// caller must impose with `NUpImposer` and send the result as ordinary
    /// pages. This field only tells the builder how many sheets that will take.
    public var pagesPerSheet: Int
    /// Pages that print on different paper — covers, inserts, exceptions.
    /// One override only; see `MediaOverride` for why.
    public var mediaOverride: MediaOverride?
    /// auto / graphics / text / text-and-graphics
    public var contentOptimise: String?
    public var paperOverride: PaperSize?

    public init(
        documentName: String,
        pageCount: Int,
        sourcePageBox: PointSize,
        copies: Int = 1,
        colour: ColourChoice = .monochrome,
        duplex: DuplexOption = .longEdge,
        staple: StapleOption = .none,
        punch: PunchOption = .none,
        quality: PrintQuality = .normal,
        collate: Bool = true,
        tray: String? = nil,
        outputBin: String? = nil,
        pageRange: ClosedRange<Int>? = nil,
        pagesPerSheet: Int = 1,
        mediaOverride: MediaOverride? = nil,
        contentOptimise: String? = nil,
        paperOverride: PaperSize? = nil
    ) {
        self.documentName = documentName
        self.pageCount = pageCount
        self.sourcePageBox = sourcePageBox
        self.copies = copies
        self.colour = colour
        self.duplex = duplex
        self.staple = staple
        self.punch = punch
        self.quality = quality
        self.collate = collate
        self.tray = tray
        self.outputBin = outputBin
        self.pageRange = pageRange
        self.pagesPerSheet = pagesPerSheet
        self.mediaOverride = mediaOverride
        self.contentOptimise = contentOptimise
        self.paperOverride = paperOverride
    }
}

public struct PlainJob: Sendable {
    public var attributes: [IPPAttribute]
    public var paper: PaperSize?
    public var findings: [Finding]
    /// Sheets this job will consume, for the pre-flight arithmetic.
    public var estimatedSheets: Int
}

public enum PlainJobBuilder {

    public static func build(
        _ request: PlainJobRequest,
        capabilities: PrinterCapabilities
    ) -> Result<PlainJob, BookletRefusal> {
        var findings: [Finding] = []

        guard request.pageCount > 0 else {
            return .failure(BookletRefusal([Finding(
                .blocking, .unrecognisedPageSize, "The document has no pages to print.")]))
        }

        let paper = request.paperOverride ?? PaperSize.classify(request.sourcePageBox)
        if let override = request.paperOverride {
            guard override.fitsBypass else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .bypassSizeOutOfRange,
                    "Bypass paper must be 100–330.2 mm wide and 148–660.4 mm long.")]))
            }
            if let tray = request.tray, tray != "manual" {
                findings.append(Finding(.info, .bypassTrayRequired,
                    "\(override.name) uses the bypass tray instead of \(tray)."))
            }
            if override.isEnvelope {
                findings.append(Finding(.info, .envelopeLoading,
                    "Load envelopes in the bypass tray, flap open at the trail edge; 75–90 g/m²."))
            }
            if override.isExtraLong {
                let finding = Finding(
                    request.staple != .none || request.punch != .none ? .blocking : .warning,
                    .extraLongSheet,
                    "Extra-long sheets: at most 5 at a time in the bypass, 220 g/m² or lighter, and they cannot be stapled, punched or folded.")
                if finding.isBlocking { return .failure(BookletRefusal([finding])) }
                findings.append(finding)
            }
        }
        if paper == nil {
            findings.append(Finding(
                .warning, .unrecognisedPageSize,
                "The page size is not one I recognise, so the printer will choose the paper.",
                remedy: "Pick a tray explicitly if this comes out on the wrong stock."))
        }

        // Media. Either name the size and let the printer find it, or name a
        // tray — never both, because sending `media` alongside `media-col` is a
        // conflict whose precedence is implementation-defined.
        var attributes: [IPPAttribute] = []
        if let override = request.paperOverride {
            attributes.append(IPPAttribute(name: "media-col", value: .collection([
                IPPAttribute(name: "media-size", value: .collection([
                    IPPAttribute(name: "x-dimension", value: .integer(override.ippSize.xDimension.value)),
                    IPPAttribute(name: "y-dimension", value: .integer(override.ippSize.yDimension.value)),
                ])),
                IPPAttribute(name: "media-source", value: .keyword("manual")),
            ])))
        } else if let trayName = request.tray {
            guard let tray = capabilities.trays.first(where: { $0.source == trayName }) else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .noShortEdgeTray, "There is no tray called \(trayName).")]))
            }
            var members: [IPPAttribute] = [
                IPPAttribute(name: "media-source", value: .keyword(tray.source)),
            ]
            if let size = tray.size {
                members.insert(IPPAttribute(name: "media-size", value: .collection([
                    IPPAttribute(name: "x-dimension", value: .integer(size.xDimension.value)),
                    IPPAttribute(name: "y-dimension", value: .integer(size.yDimension.value)),
                ])), at: 0)
            }
            attributes.append(IPPAttribute(name: "media-col", value: .collection(members)))
            if tray.isUnavailable {
                findings.append(Finding(
                    .warning, .trayRunningLow,
                    "\(tray.source) reports no paper loaded.",
                    remedy: "Load it, or let the printer choose a tray."))
            }
        } else if let paper {
            guard capabilities.supportedMedia.contains(paper.ippKeyword) else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .noSheetSizeForPage,
                    "This printer does not support \(paper.name) paper.")]))
            }
            attributes.append(IPPAttribute(name: "media", value: .keyword(paper.ippKeyword)))
            if !capabilities.readyMedia.contains(paper.ippKeyword) {
                findings.append(Finding(
                    .warning, .trayRunningLow,
                    "No tray currently holds \(paper.name), so the job will wait for paper.",
                    remedy: "Load \(paper.name), or choose a tray that has something suitable."))
            }
        }

        // Finishing. Staple and punch are separate enums combined into one
        // 1setOf; both together were confirmed accepted by Validate-Job.
        var finishings: [Int] = []
        if let staple = request.staple.ippEnum {
            guard capabilities.finishings.contains(staple) else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .bookletMakerUnsupported,
                    "This printer cannot staple in that position.")]))
            }
            finishings.append(staple)
        }
        if let punch = request.punch.ippEnum {
            guard capabilities.finishings.contains(punch) else {
                return .failure(BookletRefusal([Finding(
                    .blocking, .bookletMakerUnsupported,
                    "This printer cannot punch that hole pattern.")]))
            }
            finishings.append(punch)
        }
        if !finishings.isEmpty {
            attributes.append(IPPAttribute(
                name: "finishings", values: finishings.map { .enumValue($0) }))
        }

        guard capabilities.sides.contains(request.duplex.ippValue) else {
            return .failure(BookletRefusal([Finding(
                .blocking, .bookletMakerUnsupported,
                "This printer does not support \(request.duplex.label.lowercased()).")]))
        }
        attributes.append(IPPAttribute(name: "sides", value: .keyword(request.duplex.ippValue)))

        attributes.append(IPPAttribute(name: "print-color-mode",
                                       value: .keyword(request.colour.ippValue)))
        attributes.append(IPPAttribute(name: "print-quality",
                                       value: .enumValue(request.quality.ippEnum)))
        attributes.append(IPPAttribute(name: "copies",
                                       value: .integer(max(1, min(request.copies, capabilities.maxCopies)))))
        attributes.append(IPPAttribute(name: "sheet-collate",
                                       value: .keyword(request.collate ? "collated" : "uncollated")))
        attributes.append(IPPAttribute(name: "print-scaling", value: .keyword("none")))

        if let bin = request.outputBin, capabilities.outputBins.contains(bin) {
            attributes.append(IPPAttribute(name: "output-bin", value: .keyword(bin)))
        }
        if let override = request.mediaOverride,
           let attribute = override.attribute(capabilities: capabilities) {
            attributes.append(attribute)
            if let tray = override.tray,
               let found = capabilities.trays.first(where: { $0.source == tray }),
               found.isUnavailable {
                findings.append(Finding(
                    .warning, .trayRunningLow,
                    "\(tray), which the cover pages come from, reports no paper.",
                    remedy: "Load it before printing."))
            }
        }
        if let optimise = request.contentOptimise {
            attributes.append(IPPAttribute(
                name: "print-content-optimize", value: .keyword(optimise)))
        }
        if let range = request.pageRange {
            attributes.append(IPPAttribute(name: "page-ranges", value: IPPValue(
                tag: .rangeOfInteger,
                content: .range(lower: Int32(range.lowerBound), upper: Int32(range.upperBound)))))
        }

        if request.colour == .colour && capabilities.colourIsDegraded {
            findings.append(Finding(
                .warning, .colourDegraded,
                "Colour output will be degraded — "
                    + "\(capabilities.exhaustedColourParts.joined(separator: ", ")) exhausted.",
                remedy: "Black and white will print normally."))
        }
        if !capabilities.errorReasons.isEmpty {
            findings.append(Finding(
                .warning, .printerError,
                "The printer reports: \(capabilities.errorReasons.joined(separator: ", ")).",
                remedy: "The job will still queue."))
        }

        let pages = request.pageRange.map { $0.count } ?? request.pageCount
        let imposed = Int(ceil(Double(pages) / Double(max(1, request.pagesPerSheet))))
        let sides = request.duplex == .oneSided ? 1 : 2
        let sheets = Int(ceil(Double(imposed) / Double(sides))) * max(1, request.copies)

        let filtered = attributes.filter { capabilities.jobCreationAttributes.contains($0.name) }
        return .success(PlainJob(
            attributes: filtered, paper: paper,
            findings: findings, estimatedSheets: sheets))
    }
}

import Foundation
import IPPCore
import Units

/// Which edge of the sheet enters the machine first.
///
/// This decides whether a tray can produce a folded booklet at all: the fold bar
/// comes down across the paper path, so the dimension being folded must run
/// along the path, which means the short edge has to lead.
public enum FeedDirection: String, Hashable, Sendable, Codable {
    case shortEdgeFirst = "short-edge-first"
    case longEdgeFirst = "long-edge-first"
    case unknown

    public var canFold: Bool { self == .shortEdgeFirst }
}

public struct Tray: Hashable, Sendable {
    /// The IPP `media-source` keyword, e.g. `tray-1`.
    public var source: String
    public var size: IPPMediaSize?
    /// The recognised stock size, when the dimensions match one.
    public var paper: PaperSize?
    public var mediaType: String?
    public var feed: FeedDirection
    /// Percentage full. IPP gives no absolute sheet count, so a precise
    /// pre-flight needs SNMP.
    public var levelPercent: Int?
    /// True when the tray is empty or otherwise unavailable.
    public var isUnavailable: Bool
    /// True when this tray was absent from `media-col-ready` and came only from
    /// `printer-input-tray` — usually because its media type is reported as
    /// something IPP has no keyword for. Such a tray still feeds, but the ready
    /// list will not corroborate it.
    public var readyListOmitsIt: Bool

    public var describesPaper: String {
        paper?.name ?? size.map { "\($0.xDimension.value / 100)x\($0.yDimension.value / 100)mm" } ?? "unknown"
    }

    /// Whether this tray could supply sheets for a folded booklet of `sheet`.
    public func canSupply(_ sheet: PaperSize) -> Bool {
        guard !isUnavailable, feed.canFold else { return false }
        if let paper { return paper == sheet }
        return size == sheet.ippSize
    }
}

public struct Marker: Hashable, Sendable {
    public var name: String
    public var level: Int
    public var type: String
    public var colour: String?

    public var isExhausted: Bool { level == 0 }
    public var isLow: Bool { level > 0 && level <= 15 }
    /// Drums and toners that have run out stop colour looking acceptable.
    public var affectsColour: Bool {
        let n = name.lowercased()
        return n.contains("cyan") || n.contains("magenta") || n.contains("yellow")
    }
}

public enum PrinterState: Int, Hashable, Sendable {
    case idle = 3, processing = 4, stopped = 5, unknown = 0

    public var label: String {
        switch self {
        case .idle: return "idle"
        case .processing: return "processing"
        case .stopped: return "stopped"
        case .unknown: return "unknown"
        }
    }
}

/// Everything the job builder needs to know about the machine, parsed once from
/// a Get-Printer-Attributes response.
///
/// Deliberately a plain value: it is read immediately before each job rather
/// than cached at launch, because someone can change a tray's paper at the
/// control panel between two jobs.
public struct PrinterCapabilities: Hashable, Sendable {
    public var makeAndModel: String
    public var uuid: String?
    public var firmware: String?
    public var state: PrinterState
    public var stateReasons: [String]
    public var alerts: [String]
    public var isAcceptingJobs: Bool
    public var queuedJobCount: Int

    public var trays: [Tray]
    public var supportedMedia: Set<String>
    public var readyMedia: Set<String>

    public var finishings: Set<Int>
    public var finishingTemplates: Set<String>
    public var sides: Set<String>
    public var colourModes: Set<String>
    public var outputBins: Set<String>
    public var documentFormats: Set<String>
    public var mediaTypes: Set<String>
    /// The attributes the device says it will accept in a job. Treat as
    /// necessary but not sufficient — `ipp-attribute-fidelity` appears here yet
    /// is rejected in practice.
    public var jobCreationAttributes: Set<String>
    public var maxCopies: Int
    public var numberUpSupported: [Int]

    public var markers: [Marker]

    // MARK: - Derived answers the rule engine asks

    /// Error-class reasons only; `media-low-report` and similar are noise here.
    public var errorReasons: [String] {
        stateReasons.filter { $0.hasSuffix("-error") }
    }

    public var colourIsDegraded: Bool {
        markers.contains { $0.affectsColour && $0.isExhausted }
    }

    public var exhaustedColourParts: [String] {
        markers.filter { $0.affectsColour && $0.isExhausted }
            .map { $0.name.split(separator: ";").first.map(String.init) ?? $0.name }
    }

    public func supportsBookletMaker() -> Bool { finishings.contains(13) }

    /// Trays that could feed a folded booklet on `sheet`, best first.
    public func traysThatCanFold(_ sheet: PaperSize) -> [Tray] {
        trays.filter { $0.canSupply(sheet) }
            .sorted { ($0.levelPercent ?? 0) > ($1.levelPercent ?? 0) }
    }

    /// Trays holding the right paper but fed the wrong way — the useful thing to
    /// name when refusing, because it tells the user what to change.
    public func traysWithRightPaperWrongFeed(_ sheet: PaperSize) -> [Tray] {
        trays.filter { tray in
            guard !tray.isUnavailable, !tray.feed.canFold else { return false }
            if let paper = tray.paper { return paper == sheet }
            return tray.size == sheet.ippSize
        }
    }

    /// Trays with nothing loaded — candidates to suggest for the missing stock.
    public var emptyTrays: [Tray] {
        trays.filter { $0.isUnavailable && $0.source != "auto" && $0.source != "manual" }
    }
}

import Foundation
import Capabilities
import Units

/// Something the user needs to know before paper moves.
///
/// Findings carry a remedy wherever one exists, because "cannot make this
/// booklet" is only useful if it also says what to change. A blocking finding
/// stops the job; a warning is surfaced and the job proceeds.
public struct Finding: Hashable, Sendable, Identifiable {
    public enum Severity: String, Hashable, Sendable {
        case blocking, warning, info
    }

    public enum Code: String, Hashable, Sendable {
        case bypassSizeOutOfRange
        case bypassTrayRequired
        case envelopeLoading
        case extraLongSheet
        case unrecognisedPageSize
        case noSheetSizeForPage
        case noShortEdgeTray
        case trayCannotFold
        case printerError
        case notAcceptingJobs
        case colourDegraded
        case singleSheetWillNotStaple
        case bookletSplitIntoSignatures
        case overStapleCapacity
        case blankPagesAdded
        case trayRunningLow
        case bookletTrayOverflow
        case bookletMakerUnsupported
        case mixedPageSizes
        case landscapeSource
        case contentScaled
        case pagesResized
        case inkInUnprintableMargin
    }

    public var id: String { "\(code.rawValue)-\(message)" }
    public var severity: Severity
    public var code: Code
    public var message: String
    public var remedy: String?

    public init(_ severity: Severity, _ code: Code, _ message: String, remedy: String? = nil) {
        self.severity = severity
        self.code = code
        self.message = message
        self.remedy = remedy
    }

    public var isBlocking: Bool { severity == .blocking }
}

extension Array where Element == Finding {
    public var blocking: [Finding] { filter(\.isBlocking) }
    public var warnings: [Finding] { filter { $0.severity == .warning } }
    public var hasBlocker: Bool { contains(where: \.isBlocking) }
}

extension Finding {
    /// The refusal that matters most, and the one the current machine hits for
    /// A5-on-A4. Names what is loaded where, with feed direction, and points at
    /// a tray that could take the right stock.
    static func noShortEdgeTray(
        sheet: PaperSize,
        capabilities: PrinterCapabilities
    ) -> Finding {
        let wrongFeed = capabilities.traysWithRightPaperWrongFeed(sheet)
        let empty = capabilities.emptyTrays

        var remedy = "Load \(sheet.name) into a tray short-edge-first"
        if let candidate = empty.first {
            remedy += ". \(candidate.source) is empty and would do it"
        } else if let wrong = wrongFeed.first {
            remedy += ". \(wrong.source) already holds \(sheet.name), but feeds it "
                + "long-edge-first, which the folder cannot use"
        }
        remedy += "."

        let loaded = capabilities.trays
            .filter { !$0.isUnavailable && $0.size != nil }
            .map { "\($0.source): \($0.describesPaper) \($0.feed.rawValue)" }
            .joined(separator: ", ")

        return Finding(
            .blocking, .noShortEdgeTray,
            "No tray holds \(sheet.name) fed short-edge-first, which folding requires. "
                + "Currently loaded — \(loaded).",
            remedy: remedy
        )
    }
}

/// Why a booklet cannot be made, carrying every reason rather than just the
/// first, so the user can fix them all in one trip to the machine.
public struct BookletRefusal: Error, Hashable, Sendable, CustomStringConvertible {
    public var findings: [Finding]

    public init(_ findings: [Finding]) { self.findings = findings }

    public var blocking: [Finding] { findings.blocking }

    public var description: String {
        blocking.map { finding in
            finding.remedy.map { "\(finding.message) \($0)" } ?? finding.message
        }.joined(separator: "\n")
    }
}

import Foundation
import IPPCore
import Capabilities
import Units

/// Pages that should print on different paper: covers, inserts, exception pages.
///
/// A single override carrying several page ranges — not several overrides —
/// because that is what this device accepts. Measured with Validate-Job: one
/// `overrides` collection whose `pages` lists multiple ranges is accepted
/// cleanly, while two collections come back as
/// `successful-ok-ignored-or-substituted-attributes` with the attribute marked
/// unsupported, regardless of the page numbers involved.
///
/// The consequence is worth stating plainly: front and back covers on the *same*
/// stock are one override and work natively; on *different* stocks they would
/// need two, which only the vendor driver can express.
public struct MediaOverride: Hashable, Sendable {
    public var pageRanges: [ClosedRange<Int>]
    /// Tray to draw these pages from.
    public var tray: String?
    /// Media type for these pages, e.g. `stationery-heavyweight`.
    public var mediaType: String?

    public init(
        pageRanges: [ClosedRange<Int>],
        tray: String? = nil,
        mediaType: String? = nil
    ) {
        self.pageRanges = pageRanges
        self.tray = tray
        self.mediaType = mediaType
    }

    public var isEmpty: Bool { pageRanges.isEmpty || (tray == nil && mediaType == nil) }

    /// Covers on their own stock. Both covers share one override, which is the
    /// only shape this device accepts.
    public static func covers(
        front: Bool,
        back: Bool,
        pageCount: Int,
        tray: String? = nil,
        mediaType: String? = nil
    ) -> MediaOverride? {
        guard pageCount > 0 else { return nil }
        var ranges: [ClosedRange<Int>] = []
        if front { ranges.append(1 ... 1) }
        // A one-page document has no distinct back cover.
        if back, pageCount > 1 { ranges.append(pageCount ... pageCount) }
        guard !ranges.isEmpty else { return nil }
        return MediaOverride(pageRanges: ranges, tray: tray, mediaType: mediaType)
    }

    /// The IPP attribute, or nil when there is nothing to say.
    public func attribute(capabilities: PrinterCapabilities) -> IPPAttribute? {
        guard !isEmpty else { return nil }

        var members: [IPPAttribute] = [
            IPPAttribute(name: "pages", values: pageRanges.map {
                IPPValue(tag: .rangeOfInteger,
                         content: .range(lower: Int32($0.lowerBound), upper: Int32($0.upperBound)))
            })
        ]

        var media: [IPPAttribute] = []
        if let tray { media.append(IPPAttribute(name: "media-source", value: .keyword(tray))) }
        if let mediaType, capabilities.mediaTypes.contains(mediaType) {
            media.append(IPPAttribute(name: "media-type", value: .keyword(mediaType)))
        }
        guard !media.isEmpty else { return nil }
        members.append(IPPAttribute(name: "media-col", value: .collection(media)))

        return IPPAttribute(name: "overrides", value: .collection(members))
    }

    /// Human summary for the pre-flight.
    public var summary: String {
        let pages = pageRanges
            .map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
            .joined(separator: ", ")
        var parts = ["page\(pageRanges.count == 1 && pageRanges[0].count == 1 ? "" : "s") \(pages)"]
        if let mediaType { parts.append(mediaType.replacingOccurrences(of: "-", with: " ")) }
        if let tray { parts.append("from \(tray)") }
        return parts.joined(separator: " · ")
    }
}

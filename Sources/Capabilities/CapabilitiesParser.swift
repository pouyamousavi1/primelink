import Foundation
import IPPCore
import Units

public enum CapabilitiesParseError: Error, CustomStringConvertible {
    case noPrinterAttributes
    public var description: String {
        "the response contains no printer-attributes group"
    }
}

public enum CapabilitiesParser {

    public static func parse(_ message: IPPMessage) throws -> PrinterCapabilities {
        guard let a = message.printerAttributes else {
            throw CapabilitiesParseError.noPrinterAttributes
        }
        return parse(a)
    }

    public static func parse(_ a: IPPAttributeGroup) -> PrinterCapabilities {
        PrinterCapabilities(
            makeAndModel: a["printer-make-and-model"]?.asString ?? "unknown printer",
            uuid: a["printer-uuid"]?.asString?
                .replacingOccurrences(of: "urn:uuid:", with: ""),
            firmware: a["printer-firmware-string-version"]?.asString,
            state: PrinterState(rawValue: a["printer-state"]?.asInt ?? 0) ?? .unknown,
            stateReasons: a["printer-state-reasons"]?.asStrings ?? [],
            alerts: a["printer-alert-description"]?.asStrings ?? [],
            isAcceptingJobs: a["printer-is-accepting-jobs"]?.asBool ?? true,
            queuedJobCount: a["queued-job-count"]?.asInt ?? 0,
            trays: parseTrays(a),
            supportedMedia: Set(a["media-supported"]?.asStrings ?? []),
            readyMedia: Set(a["media-ready"]?.asStrings ?? []),
            finishings: Set(a["finishings-supported"]?.asInts ?? []),
            finishingTemplates: Set(a["finishing-template-supported"]?.asStrings ?? []),
            sides: Set(a["sides-supported"]?.asStrings ?? []),
            colourModes: Set(a["print-color-mode-supported"]?.asStrings ?? []),
            outputBins: Set(a["output-bin-supported"]?.asStrings ?? []),
            documentFormats: Set(a["document-format-supported"]?.asStrings ?? []),
            mediaTypes: Set(a["media-type-supported"]?.asStrings ?? []),
            jobCreationAttributes: Set(a["job-creation-attributes-supported"]?.asStrings ?? []),
            maxCopies: a["copies-supported"]?.first?.rangeValue?.upper ?? 1,
            numberUpSupported: a["number-up-supported"]?.asInts ?? [1],
            markers: parseMarkers(a)
        )
    }

    // MARK: - Trays

    /// Builds the tray list from both sources the device offers.
    ///
    /// `media-col-ready` is authoritative about loaded size and feed direction,
    /// but silently omits any tray whose media type has no IPP keyword — tray 4
    /// on this machine reports type "Other" and vanishes from it. So
    /// `printer-input-tray` is merged in as well, and feed direction is derived
    /// from its dimensions where the ready list had nothing to say.
    static func parseTrays(_ a: IPPAttributeGroup) -> [Tray] {
        var byName: [String: Tray] = [:]

        for entry in a["media-col-ready"]?.asCollections ?? [] {
            let source = entry.first { $0.name == "media-source" }?.asString ?? "?"
            let sizeMembers = entry.first { $0.name == "media-size" }?.first?.collectionValue
            let x = sizeMembers?.first { $0.name == "x-dimension" }?.asInt
            let y = sizeMembers?.first { $0.name == "y-dimension" }?.asInt
            let size = (x != nil && y != nil) ? IPPMediaSize(x: x!, y: y!) : nil
            let props = entry.first { $0.name == "media-source-properties" }?.first?.collectionValue
            let feedRaw = props?.first { $0.name == "media-source-feed-direction" }?.asString

            byName[source] = Tray(
                source: source,
                size: size,
                paper: size.flatMap { PaperSize.classify($0.pointSize) },
                mediaType: entry.first { $0.name == "media-type" }?.asString,
                feed: FeedDirection(rawValue: feedRaw ?? "") ?? .unknown,
                levelPercent: nil,
                isUnavailable: false,
                readyListOmitsIt: false
            )
        }

        for raw in inputTrayStrings(a) {
            let fields = parseFields(raw)
            guard let name = fields["name"], name != "auto" else { continue }

            let feedMicrons = Int(fields["mediafeed"] ?? "")
            let crossMicrons = Int(fields["mediaxfeed"] ?? "")
            let level = Int(fields["level"] ?? "")
            // Negative sentinels mean "unknown" or "no media".
            let unavailable = (feedMicrons ?? -2) < 0 || (level ?? -2) == -2

            if var existing = byName[name] {
                existing.levelPercent = (level ?? -1) >= 0 ? level : nil
                byName[name] = existing
                continue
            }

            // Only in printer-input-tray, so derive what the ready list would
            // have told us. Feed runs along the paper path: when that dimension
            // is the longer one, the short edge is leading.
            var feed = FeedDirection.unknown
            var size: IPPMediaSize?
            if let f = feedMicrons, let c = crossMicrons, f > 0, c > 0 {
                feed = f > c ? .shortEdgeFirst : .longEdgeFirst
                let longer = max(f, c) / 10      // microns to hundredths of a mm
                let shorter = min(f, c) / 10
                size = IPPMediaSize(x: shorter, y: longer)
            }

            byName[name] = Tray(
                source: name,
                size: size,
                paper: size.flatMap { PaperSize.classify($0.pointSize) },
                mediaType: nil,
                feed: feed,
                levelPercent: (level ?? -1) >= 0 ? level : nil,
                isUnavailable: unavailable,
                readyListOmitsIt: true
            )
        }

        return byName.values.sorted { $0.source < $1.source }
    }

    /// `printer-input-tray` arrives as octetStrings of semicolon-separated
    /// key=value pairs.
    private static func inputTrayStrings(_ a: IPPAttributeGroup) -> [String] {
        (a["printer-input-tray"]?.values ?? []).compactMap { value in
            if case .octets(let d) = value.content {
                return String(data: d, encoding: .utf8)
            }
            return value.stringValue
        }
    }

    private static func parseFields(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                out[String(parts[0]).trimmingCharacters(in: .whitespaces)] = String(parts[1])
            }
        }
        return out
    }

    // MARK: - Supplies

    static func parseMarkers(_ a: IPPAttributeGroup) -> [Marker] {
        let names = a["marker-names"]?.asStrings ?? []
        let levels = a["marker-levels"]?.asInts ?? []
        let types = a["marker-types"]?.asStrings ?? []
        let colours = a["marker-colors"]?.asStrings ?? []

        return names.enumerated().map { index, name in
            Marker(
                name: name,
                level: index < levels.count ? levels[index] : -1,
                type: index < types.count ? types[index] : "",
                colour: index < colours.count ? colours[index] : nil
            )
        }
    }
}

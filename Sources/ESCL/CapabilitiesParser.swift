import Foundation

/// Reads the scanner's ScannerCapabilities document.
///
/// The document nests per-source capability blocks (`Platen`, `Adf`) that reuse
/// the same element names, so parsing tracks which block it is inside rather
/// than matching element names alone.
enum CapabilitiesParser {

    static func parse(_ data: Data) throws -> ScannerCapabilities {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            throw ESCLError.malformedCapabilities(
                parser.parserError?.localizedDescription ?? "unparseable XML")
        }
        guard !delegate.makeAndModel.isEmpty else {
            throw ESCLError.malformedCapabilities("no make and model reported")
        }
        return ScannerCapabilities(
            version: delegate.version.isEmpty ? "2.63" : delegate.version,
            makeAndModel: delegate.makeAndModel,
            serialNumber: delegate.serial.isEmpty ? nil : delegate.serial,
            uuid: delegate.uuid.isEmpty ? nil : delegate.uuid,
            platen: delegate.build(.platen),
            feeder: delegate.build(.feeder),
            feederSupportsDuplex: delegate.adfDuplex,
            feederCapacity: delegate.feederCapacity,
            brightness: delegate.ranges["BrightnessSupport"],
            contrast: delegate.ranges["ContrastSupport"],
            sharpen: delegate.ranges["SharpenSupport"],
            compressionFactor: delegate.ranges["CompressionFactorSupport"]
        )
    }

    private final class Section {
        var minWidth = 0, maxWidth = 0, minHeight = 0, maxHeight = 0
        var resolutions: Set<Int> = []
        var colourModes: [String] = []
        var intents: [String] = []
        var formats: Set<String> = []
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var version = "", makeAndModel = "", serial = "", uuid = ""
        var adfDuplex = false
        var feederCapacity: Int?

        var ranges: [String: ScanAdjustRange] = [:]
        private var adjustment: String?
        private var rangeValues: [String: Int] = [:]
        private let adjustmentNames: Set<String> = [
            "BrightnessSupport", "ContrastSupport", "SharpenSupport", "CompressionFactorSupport",
        ]
        private let platen = Section()
        private let adf = Section()
        private var current: Section?
        private var text = ""

        func build(_ source: ScanSource) -> ScanSourceCapabilities? {
            let s = source == .platen ? platen : adf
            guard s.maxWidth > 0, s.maxHeight > 0 else { return nil }
            return ScanSourceCapabilities(
                source: source,
                minWidth: ScanUnits(s.minWidth), maxWidth: ScanUnits(s.maxWidth),
                minHeight: ScanUnits(s.minHeight), maxHeight: ScanUnits(s.maxHeight),
                resolutions: s.resolutions.sorted(),
                colourModes: s.colourModes.compactMap(ScanColourMode.init(rawValue:)),
                intents: s.intents.compactMap(ScanIntent.init(rawValue:)),
                formats: s.formats.sorted()
            )
        }

        private func localName(_ name: String) -> String {
            name.contains(":") ? String(name.split(separator: ":").last!) : name
        }

        func parser(_ parser: XMLParser, didStartElement element: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            text = ""
            let name = localName(element)
            if adjustmentNames.contains(name) {
                adjustment = name
                rangeValues = [:]
            }
            switch name {
            case "Platen": current = platen
            case "Adf":    current = adf
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement element: String,
                    namespaceURI: String?, qualifiedName: String?) {
            let name = localName(element)
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""

            if let adjustment {
                if ["Min", "Max", "Normal", "Step"].contains(name), let number = Int(value) {
                    rangeValues[name] = number
                }
                if name == adjustment {
                    if let min = rangeValues["Min"], let max = rangeValues["Max"],
                       let normal = rangeValues["Normal"], let step = rangeValues["Step"],
                       min <= normal, normal <= max, step > 0 {
                        ranges[adjustment] = ScanAdjustRange(min: min, max: max, normal: normal, step: step)
                    }
                    self.adjustment = nil
                }
                return
            }

            switch name {
            case "Version" where version.isEmpty:           version = value
            case "MakeAndModel":                            makeAndModel = value
            case "SerialNumber":                            serial = value
            case "UUID" where uuid.isEmpty:                 uuid = value
            case "FeederCapacity":                          feederCapacity = Int(value)
            case "AdfDuplexInputCaps":                      adfDuplex = true
            case "Platen", "Adf":                           current = nil
            default:
                guard let section = current else { return }
                switch name {
                case "MinWidth":    section.minWidth = max(section.minWidth, Int(value) ?? 0)
                case "MaxWidth":    section.maxWidth = max(section.maxWidth, Int(value) ?? 0)
                case "MinHeight":   section.minHeight = max(section.minHeight, Int(value) ?? 0)
                case "MaxHeight":   section.maxHeight = max(section.maxHeight, Int(value) ?? 0)
                case "XResolution": if let r = Int(value) { section.resolutions.insert(r) }
                case "ColorMode":
                    if !section.colourModes.contains(value) { section.colourModes.append(value) }
                case "Intent", "ScanIntent":
                    if !value.isEmpty, !section.intents.contains(value) { section.intents.append(value) }
                case "DocumentFormat", "DocumentFormatExt":
                    if !value.isEmpty { section.formats.insert(value) }
                default: break
                }
            }
        }
    }
}

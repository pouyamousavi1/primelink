import Foundation
import Units

/// Where the paper comes from.
public enum ScanSource: String, CaseIterable, Hashable, Sendable, Codable {
    /// The glass.
    case platen = "Platen"
    /// The document feeder.
    case feeder = "Feeder"

    public var label: String { self == .platen ? "Glass" : "Document feeder" }
}

public enum ScanColourMode: String, CaseIterable, Hashable, Sendable, Codable {
    case blackAndWhite = "BlackAndWhite1"
    case greyscale = "Grayscale8"
    case colour = "RGB24"

    public var label: String {
        switch self {
        case .blackAndWhite: return "Black & white"
        case .greyscale:     return "Greyscale"
        case .colour:        return "Colour"
        }
    }
}

public enum ScanIntent: String, CaseIterable, Hashable, Sendable, Codable {
    case document = "Document"
    case photo = "Photo"
    case preview = "Preview"
    case textAndGraphic = "TextAndGraphic"

    public var label: String {
        switch self {
        case .document:       return "Document"
        case .photo:          return "Photo"
        case .preview:        return "Preview"
        case .textAndGraphic: return "Text and graphics"
        }
    }
}

/// eSCL states regions in three-hundredths of an inch. Kept as its own unit so
/// it cannot be confused with points or with IPP's hundredths of a millimetre.
public struct ScanUnits: Hashable, Sendable, Codable {
    public var value: Int
    public init(_ value: Int) { self.value = value }

    public static func from(_ mm: Millimetres) -> ScanUnits {
        ScanUnits(Int((mm.value / 25.4 * 300).rounded()))
    }
    public var millimetres: Millimetres { Millimetres(Double(value) / 300.0 * 25.4) }
}

public struct ScanSourceCapabilities: Hashable, Sendable {
    public var source: ScanSource
    public var minWidth: ScanUnits
    public var maxWidth: ScanUnits
    public var minHeight: ScanUnits
    public var maxHeight: ScanUnits
    public var resolutions: [Int]
    public var colourModes: [ScanColourMode]
    public var intents: [ScanIntent]
    public var formats: [String]

    /// The largest stock size this source can take, for labelling the UI.
    public var maxPaperDescription: String {
        let w = Int(maxWidth.millimetres.value.rounded())
        let h = Int(maxHeight.millimetres.value.rounded())
        return "\(w) x \(h) mm"
    }
}

/// Device-defined adjustment limits keep the controls and requests in step.
public struct ScanAdjustRange: Hashable, Sendable {
    public var min: Int
    public var max: Int
    public var normal: Int
    public var step: Int

    public init(min: Int, max: Int, normal: Int, step: Int) {
        self.min = min
        self.max = max
        self.normal = normal
        self.step = step
    }
}

public enum ScanFileSize: String, CaseIterable, Hashable, Sendable, Codable {
    case smaller, normal, best

    public var label: String {
        switch self {
        case .smaller: return "Smaller"
        case .normal: return "Normal"
        case .best: return "Best quality"
        }
    }

    public func compression(in range: ScanAdjustRange) -> Int {
        switch self {
        case .smaller: return range.max
        case .normal: return range.normal
        case .best: return range.min
        }
    }
}

public struct ScannerCapabilities: Hashable, Sendable {
    public var version: String
    public var makeAndModel: String
    public var serialNumber: String?
    public var uuid: String?
    public var platen: ScanSourceCapabilities?
    public var feeder: ScanSourceCapabilities?
    public var feederSupportsDuplex: Bool
    public var feederCapacity: Int?
    public var brightness: ScanAdjustRange? = nil
    public var contrast: ScanAdjustRange? = nil
    public var sharpen: ScanAdjustRange? = nil
    public var compressionFactor: ScanAdjustRange? = nil

    public var availableSources: [ScanSource] {
        var out: [ScanSource] = []
        if platen != nil { out.append(.platen) }
        if feeder != nil { out.append(.feeder) }
        return out
    }

    public func capabilities(for source: ScanSource) -> ScanSourceCapabilities? {
        source == .platen ? platen : feeder
    }
}

public struct ScanSettings: Hashable, Sendable {
    public var source: ScanSource
    public var colourMode: ScanColourMode
    public var resolution: Int
    public var intent: ScanIntent
    public var duplex: Bool
    public var format: String
    public var brightness: Int?
    public var contrast: Int?
    public var sharpen: Int?
    public var compressionFactor: Int?
    /// nil scans the source's full area.
    public var region: (width: ScanUnits, height: ScanUnits)?

    public init(
        source: ScanSource = .feeder,
        colourMode: ScanColourMode = .colour,
        resolution: Int = 300,
        intent: ScanIntent = .document,
        duplex: Bool = false,
        format: String = "application/pdf",
        region: (width: ScanUnits, height: ScanUnits)? = nil,
        brightness: Int? = nil,
        contrast: Int? = nil,
        sharpen: Int? = nil,
        compressionFactor: Int? = nil
    ) {
        self.source = source
        self.colourMode = colourMode
        self.resolution = resolution
        self.intent = intent
        self.duplex = duplex
        self.format = format
        self.region = region
        self.brightness = brightness
        self.contrast = contrast
        self.sharpen = sharpen
        self.compressionFactor = compressionFactor
    }

    public static func == (a: ScanSettings, b: ScanSettings) -> Bool {
        a.source == b.source && a.colourMode == b.colourMode
            && a.resolution == b.resolution && a.intent == b.intent
            && a.duplex == b.duplex && a.format == b.format
            && a.brightness == b.brightness && a.contrast == b.contrast
            && a.sharpen == b.sharpen && a.compressionFactor == b.compressionFactor
            && a.region?.width == b.region?.width && a.region?.height == b.region?.height
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(source); hasher.combine(colourMode); hasher.combine(resolution)
        hasher.combine(intent); hasher.combine(duplex); hasher.combine(format)
        hasher.combine(brightness); hasher.combine(contrast)
        hasher.combine(sharpen); hasher.combine(compressionFactor)
        hasher.combine(region?.width); hasher.combine(region?.height)
    }

    /// The ScanSettings document the scanner expects.
    public func xml(version: String) -> String {
        var regionXML = ""
        if let region {
            regionXML = """
                  <pwg:ScanRegions>
                    <pwg:ScanRegion>
                      <pwg:Height>\(region.height.value)</pwg:Height>
                      <pwg:Width>\(region.width.value)</pwg:Width>
                      <pwg:XOffset>0</pwg:XOffset>
                      <pwg:YOffset>0</pwg:YOffset>
                      <pwg:ContentRegionUnits>escl:ThreeHundredthsOfInches</pwg:ContentRegionUnits>
                    </pwg:ScanRegion>
                  </pwg:ScanRegions>
                """
        }
        // Duplex is only meaningful for the feeder; sending it for the glass
        // makes some scanners reject the whole job.
        let duplexXML = source == .feeder ? "  <scan:Duplex>\(duplex)</scan:Duplex>\n" : ""

        let adjustments = [("Brightness", brightness), ("Contrast", contrast),
                           ("Sharpen", sharpen), ("CompressionFactor", compressionFactor)]
            .compactMap { name, value in
                value.map { "  <scan:\(name)>\($0)</scan:\(name)>\n" }
            }.joined()

        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <scan:ScanSettings xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm" \
            xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03">
              <pwg:Version>\(version)</pwg:Version>
              <pwg:InputSource>\(source.rawValue)</pwg:InputSource>
            \(regionXML)  <scan:ColorMode>\(colourMode.rawValue)</scan:ColorMode>
              <scan:XResolution>\(resolution)</scan:XResolution>
              <scan:YResolution>\(resolution)</scan:YResolution>
            \(adjustments)  <pwg:DocumentFormat>\(format)</pwg:DocumentFormat>
              <scan:DocumentFormatExt>\(format)</scan:DocumentFormatExt>
            \(duplexXML)  <scan:Intent>\(intent.rawValue)</scan:Intent>
            </scan:ScanSettings>
            """
    }
}

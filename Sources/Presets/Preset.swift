import Foundation
import ESCL
import Imposition
import JobBuilder
import Units

/// A saved configuration, run in one click.
///
/// Stored as a value rather than as a reference to live model state, so a
/// preset saved today still means the same thing after the interface changes.
public struct Preset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var configuration: Configuration
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        configuration: Configuration,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.configuration = configuration
        self.createdAt = createdAt
    }

    public enum Configuration: Codable, Hashable, Sendable {
        case booklet(BookletPreset)
        case document(DocumentPreset)
        case scan(ScanPreset)

        public var symbol: String {
            switch self {
            case .booklet:  return "book.pages"
            case .document: return "doc"
            case .scan:     return "scanner"
            }
        }

        public var kindLabel: String {
            switch self {
            case .booklet:  return "Booklet"
            case .document: return "Document"
            case .scan:     return "Scan"
            }
        }
    }

    /// A one-line description, so a preset is recognisable without opening it.
    public var summary: String {
        switch configuration {
        case .booklet(let p):  return p.summary
        case .document(let p): return p.summary
        case .scan(let p):     return p.summary
        }
    }
}

public struct BookletPreset: Codable, Hashable, Sendable {
    public var copies: Int
    public var colour: ColourChoice
    public var binding: BindingDirection
    public var maxSheets: Int
    public var shrinkToSafeArea: Bool

    public init(copies: Int, colour: ColourChoice, binding: BindingDirection,
                maxSheets: Int, shrinkToSafeArea: Bool) {
        self.copies = copies
        self.colour = colour
        self.binding = binding
        self.maxSheets = maxSheets
        self.shrinkToSafeArea = shrinkToSafeArea
    }

    var summary: String {
        var parts = [colour == .colour ? "Colour" : "Black & white"]
        if copies > 1 { parts.append("\(copies) copies") }
        if binding == .rightToLeft { parts.append("right-to-left") }
        parts.append("max \(maxSheets) sheets")
        return parts.joined(separator: " · ")
    }
}

public struct DocumentPreset: Codable, Hashable, Sendable {
    public var copies: Int
    public var colour: ColourChoice
    public var duplex: DuplexOption
    public var staple: StapleOption
    public var punch: PunchOption
    public var quality: PrintQuality
    public var collate: Bool
    public var tray: String?

    public init(copies: Int, colour: ColourChoice, duplex: DuplexOption,
                staple: StapleOption, punch: PunchOption, quality: PrintQuality,
                collate: Bool, tray: String?) {
        self.copies = copies
        self.colour = colour
        self.duplex = duplex
        self.staple = staple
        self.punch = punch
        self.quality = quality
        self.collate = collate
        self.tray = tray
    }

    var summary: String {
        var parts = [colour == .colour ? "Colour" : "Black & white", duplex.label]
        if staple != .none { parts.append("staple \(staple.label.lowercased())") }
        if punch != .none { parts.append(punch.label.lowercased()) }
        if copies > 1 { parts.append("\(copies) copies") }
        if let tray { parts.append(tray) }
        return parts.joined(separator: " · ")
    }
}

public struct ScanPreset: Codable, Hashable, Sendable {
    public var source: ScanSource
    public var colour: ScanColourMode
    public var resolution: Int
    public var duplex: Bool
    public var paperName: String?
    public var asJPEG: Bool
    public var removeBlankPages: Bool
    public var intent: ScanIntent?
    public var brightness: Int?
    public var contrast: Int?
    public var sharpen: Int?
    public var fileSize: ScanFileSize?
    public var makeSearchable: Bool?

    public init(source: ScanSource, colour: ScanColourMode, resolution: Int,
                duplex: Bool, paperName: String?, asJPEG: Bool, removeBlankPages: Bool,
                intent: ScanIntent? = nil, brightness: Int? = nil, contrast: Int? = nil,
                sharpen: Int? = nil, fileSize: ScanFileSize? = nil, makeSearchable: Bool? = nil) {
        self.source = source
        self.colour = colour
        self.resolution = resolution
        self.duplex = duplex
        self.paperName = paperName
        self.asJPEG = asJPEG
        self.removeBlankPages = removeBlankPages
        self.intent = intent
        self.brightness = brightness
        self.contrast = contrast
        self.sharpen = sharpen
        self.fileSize = fileSize
        self.makeSearchable = makeSearchable
    }

    var summary: String {
        var parts = [source.label, colour.label, "\(resolution) dpi"]
        if duplex { parts.append("both sides") }
        if let paperName { parts.append(paperName) }
        if removeBlankPages { parts.append("drop blanks") }
        parts.append(asJPEG ? "JPEG" : "PDF")
        return parts.joined(separator: " · ")
    }
}

/// Saved presets on disk. Small enough to rewrite whole on every change, which
/// avoids any partial-write state.
public struct PresetStore: Sendable {
    public let url: URL

    public init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let base = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("PrimeLink", isDirectory: true)
            self.url = base.appendingPathComponent("presets.json")
        }
    }

    public func load() -> [Preset] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([Preset].self, from: data)) ?? []
    }

    public func save(_ presets: [Preset]) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(presets).write(to: url, options: .atomic)
    }
}

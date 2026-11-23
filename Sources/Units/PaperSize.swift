import Foundation

/// A named paper size, carrying both the PDF-space dimensions and the exact IPP
/// keyword this printer advertises.
///
/// The keywords here are transcribed verbatim from the PrimeLink C9065's own
/// `media-supported` list. There is no `ISOA3`, no `A3Rotated`, and no
/// landscape variant: IPP names media in portrait only, which is why the
/// booklet sheet has to be authored as a portrait page box with rotated
/// content rather than as a landscape page.
public struct PaperSize: Hashable, Sendable, Codable {
    /// Human name, e.g. "A4".
    public let name: String
    /// The IPP `media` / `media-col.media-size` keyword, e.g. `iso_a4_210x297mm`.
    public let ippKeyword: String
    /// Portrait dimensions in IPP hundredths of a millimetre.
    public let ippSize: IPPMediaSize

    public init(name: String, ippKeyword: String, ippSize: IPPMediaSize) {
        self.name = name
        self.ippKeyword = ippKeyword
        self.ippSize = ippSize
    }

    /// Portrait dimensions in points, derived from the millimetre truth rather
    /// than hardcoded, so A4 is 595.2756 x 841.8898 and not a rounded 595x842.
    public var portraitPoints: PointSize { ippSize.pointSize }
    /// Landscape dimensions in points.
    public var landscapePoints: PointSize { portraitPoints.landscape }
}

extension PaperSize {
    // Verified against `media-supported` on the device.
    public static let a3     = PaperSize(name: "A3",     ippKeyword: "iso_a3_297x420mm",   ippSize: .init(x: 29700, y: 42000))
    public static let a4     = PaperSize(name: "A4",     ippKeyword: "iso_a4_210x297mm",   ippSize: .init(x: 21000, y: 29700))
    public static let a5     = PaperSize(name: "A5",     ippKeyword: "iso_a5_148x210mm",   ippSize: .init(x: 14800, y: 21000))
    public static let a6     = PaperSize(name: "A6",     ippKeyword: "iso_a6_105x148mm",   ippSize: .init(x: 10500, y: 14800))
    public static let sra3   = PaperSize(name: "SRA3",   ippKeyword: "iso_sra3_320x450mm", ippSize: .init(x: 32000, y: 45000))
    public static let b4     = PaperSize(name: "JIS B4", ippKeyword: "jis_b4_257x364mm",   ippSize: .init(x: 25700, y: 36400))
    public static let b5     = PaperSize(name: "JIS B5", ippKeyword: "jis_b5_182x257mm",   ippSize: .init(x: 18200, y: 25700))
    public static let letter = PaperSize(name: "Letter", ippKeyword: "na_letter_8.5x11in", ippSize: .init(x: 21590, y: 27940))
    public static let legal  = PaperSize(name: "Legal",  ippKeyword: "na_legal_8.5x14in",  ippSize: .init(x: 21590, y: 35560))
    public static let ledger = PaperSize(name: "Ledger", ippKeyword: "na_ledger_11x17in",  ippSize: .init(x: 27940, y: 43180))

    public static let c4 = PaperSize(name: "C4 envelope", ippKeyword: "iso_c4_229x324mm",
                                     ippSize: .init(x: 22900, y: 32400))
    public static let c5 = PaperSize(name: "C5 envelope", ippKeyword: "iso_c5_162x229mm",
                                     ippSize: .init(x: 16200, y: 22900))
    public static let number10 = PaperSize(name: "#10 envelope", ippKeyword: "custom_104.8x241.3mm",
                                           ippSize: .init(x: 10480, y: 24130))

    /// These limits come from the device's advertised custom media sizes.
    public static let bypassRange = (
        min: IPPMediaSize(x: 10000, y: 14800),
        max: IPPMediaSize(x: 33020, y: 66040))

    public var isEnvelope: Bool { [Self.c4, .c5, .number10].contains(self) }

    public var fitsBypass: Bool {
        let range = Self.bypassRange
        return (range.min.xDimension.value ... range.max.xDimension.value).contains(ippSize.xDimension.value)
            && (range.min.yDimension.value ... range.max.yDimension.value).contains(ippSize.yDimension.value)
    }

    public var isExtraLong: Bool { ippSize.yDimension.value > 48800 }

    public static func custom(widthMM: Double, heightMM: Double) -> PaperSize {
        // Quantise once so the label, keyword and IPP dimensions agree.
        func hundredths(_ value: Double) -> Int {
            guard value.isFinite, abs(value) < Double(Int32.max) / 100 else { return 0 }
            return Int((value * 100).rounded())
        }
        func label(_ value: Int) -> String {
            var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(value) / 100)
            while text.last == "0" { text.removeLast() }
            if text.last == "." { text.removeLast() }
            return text
        }
        let x = hundredths(widthMM), y = hundredths(heightMM)
        let w = label(x), h = label(y)
        return PaperSize(name: "Custom \(w) × \(h) mm", ippKeyword: "custom_\(w)x\(h)mm",
                         ippSize: .init(x: x, y: y))
    }

    /// Sizes the classifier will recognise, ordered so the common ones win ties.
    public static let known: [PaperSize] = [
        .a4, .a3, .a5, .letter, .ledger, .legal, .b5, .b4, .sra3, .a6,
    ]
}

extension PaperSize {
    /// Finished page size -> the sheet a saddle-stitched booklet of that size
    /// prints on: two pages side by side.
    ///
    /// Keyed on the IPP keyword rather than the display name, because a display
    /// name is the sort of thing that gets edited for readability and would
    /// silently break the lookup. Note the doubling is only *exact* for A4 to
    /// A3; A5 on A4 leaves a 1 mm surplus, because ISO sizes are rounded to
    /// whole millimetres (two A5 widths make 296 mm against A4's 297).
    private static let bookletSheets: [String: PaperSize] = [
        PaperSize.a6.ippKeyword:     .a5,
        PaperSize.a5.ippKeyword:     .a4,
        PaperSize.a4.ippKeyword:     .a3,
        PaperSize.b5.ippKeyword:     .b4,
        PaperSize.letter.ippKeyword: .ledger,
    ]

    /// The sheet this finished page size needs, or nil where no stock sheet is
    /// twice its size — A3 would need A2, Ledger a size the machine does not take.
    public var doubledForBooklet: PaperSize? {
        PaperSize.bookletSheets[ippKeyword]
    }

    /// Every size that can be the finished page of a booklet, in the order a
    /// picker should offer them.
    public static var bookletFinishedSizes: [PaperSize] {
        known.filter { $0.doubledForBooklet != nil }
    }
}

extension PaperSize {
    /// Default matching tolerance. Generous enough to absorb the several
    /// spellings of A4 in the wild — Word writes 595.276 x 841.89, other tools
    /// write 595 x 842 — without letting A5 and A6 collide.
    public static let defaultTolerance = Points(3.0)

    /// Identifies a page box, ignoring orientation.
    ///
    /// Returns nil rather than guessing when nothing matches, so callers are
    /// forced to handle the unrecognised-size case explicitly.
    public static func classify(
        _ size: PointSize,
        tolerance: Points = PaperSize.defaultTolerance
    ) -> PaperSize? {
        let probe = size.portrait
        return known.first { candidate in
            let target = candidate.portraitPoints
            return abs(probe.width.value - target.width.value) <= tolerance.value
                && abs(probe.height.value - target.height.value) <= tolerance.value
        }
    }
}

extension PaperSize: CustomStringConvertible {
    public var description: String { name }
}

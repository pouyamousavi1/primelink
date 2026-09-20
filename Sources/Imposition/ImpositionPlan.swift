import Foundation
import Units

/// Which edge the finished booklet is bound on. A document property — never
/// inferred from the interface language.
public enum BindingDirection: String, Hashable, Sendable, Codable {
    /// Western: page 1 is the right-hand half of the outermost sheet's front.
    case leftToRight
    /// Page 1 on the left; the fold and staple positions are unchanged.
    case rightToLeft
}

public enum SheetSide: String, Hashable, Sendable, Codable {
    case front, back
}

public enum CellPosition: String, Hashable, Sendable, Codable {
    case left, right
}

/// One source page placed onto one half of one side of one sheet.
public struct Placement: Hashable, Sendable {
    /// 1-based source page number, or nil for a padding blank.
    public var sourcePage: Int?
    public var position: CellPosition
    /// How much this particular page was scaled to fit the finished page size.
    /// 1.0 when it already matched.
    public var pageScale: Double
    /// The region of the landscape sheet this page occupies, before the sheet
    /// is rotated into its portrait page box.
    public var cell: Rect
    /// Maps the source page's own coordinate space onto the final page box.
    public var transform: Transform

    public init(
        sourcePage: Int?, position: CellPosition, pageScale: Double = 1.0,
        cell: Rect, transform: Transform
    ) {
        self.sourcePage = sourcePage
        self.position = position
        self.pageScale = pageScale
        self.cell = cell
        self.transform = transform
    }

    public var isBlank: Bool { sourcePage == nil }
}

/// One physical side of one sheet — a single page of the imposed PDF.
public struct ImposedSide: Hashable, Sendable {
    public var signatureIndex: Int
    /// Position within the signature: 0 is the outermost sheet.
    public var sheetIndex: Int
    public var side: SheetSide
    public var placements: [Placement]

    public init(signatureIndex: Int, sheetIndex: Int, side: SheetSide, placements: [Placement]) {
        self.signatureIndex = signatureIndex
        self.sheetIndex = sheetIndex
        self.side = side
        self.placements = placements
    }
}

/// One saddle-stitched booklet.
public struct Signature: Hashable, Sendable {
    public var index: Int
    /// Number of physical sheets. Four source pages each.
    public var sheetCount: Int
    /// 1-based source page range this signature covers, blanks included.
    public var firstPage: Int
    public var lastPage: Int
    /// How many of its trailing pages are padding blanks.
    public var blankCount: Int

    public var pageCount: Int { sheetCount * 4 }
}

/// Everything `PDFWriter` needs, and nothing it has to work out for itself.
public struct ImpositionPlan: Hashable, Sendable {
    public enum Mode: String, Hashable, Sendable, Codable {
        /// We arrange the pages: two source pages per sheet side.
        case imposed
        /// We pass the document through untouched and let the device arrange it.
        /// Required if `finishings=13` turns out to impose, since imposing twice
        /// would halve the content and scramble the order.
        case passthrough
    }

    public var mode: Mode
    /// The page box to emit. Portrait, matching the IPP media size exactly, so
    /// nothing downstream needs to rotate or scale.
    public var pageBox: PointSize
    /// The source page size the plan was computed for — the modal size where
    /// pages differ. Individual pages are fitted on their own terms.
    public var sourcePageBox: PointSize
    /// The finished booklet page size. Each source page is scaled to fit this,
    /// and two of these sit side by side on a sheet.
    public var finishedPageBox: PointSize
    public var signatures: [Signature]
    /// Sides in emission order — one PDF page each.
    public var sides: [ImposedSide]
    /// Scale applied to a page that already matches the finished size. Pages of
    /// other sizes carry their own factor in `Placement.pageScale`.
    public var contentScale: Double
    /// Total padding blanks across all signatures.
    public var totalBlanks: Int

    public var sheetCount: Int { sides.count / 2 }
    public var isMultiSignature: Bool { signatures.count > 1 }
}

import Foundation
import Imposition
import Units

public enum ColourChoice: String, Hashable, Sendable, Codable {
    case monochrome, colour

    public var ippValue: String {
        self == .monochrome ? "monochrome" : "color"
    }
}

/// What the user asked for. Deliberately free of any device knowledge — the
/// builder combines it with live capabilities and the measured calibration.
public struct BookletRequest: Hashable, Sendable {
    public var documentName: String
    public var pageCount: Int
    /// The modal source page size, for reporting and for the legacy path.
    public var sourcePageBox: PointSize
    /// Every page's box, so each is fitted on its own terms. Empty falls back to
    /// treating the whole document as `sourcePageBox`.
    public var pageBoxes: [PointSize]
    /// What the finished booklet page should be. When set, the source is scaled
    /// to it and the sheet derives from it — which is how a Letter document
    /// becomes an A4 booklet. Nil keeps the old behaviour of classifying the
    /// source and refusing anything unrecognised.
    public var finishedSize: PaperSize?
    public var copies: Int
    public var colour: ColourChoice
    public var binding: BindingDirection
    /// Force a particular tray. Normally left nil so the builder picks one that
    /// can actually fold.
    public var trayOverride: String?
    public var options: BookletOptions

    public init(
        documentName: String,
        pageCount: Int,
        sourcePageBox: PointSize,
        pageBoxes: [PointSize] = [],
        finishedSize: PaperSize? = nil,
        copies: Int = 1,
        colour: ColourChoice = .monochrome,
        binding: BindingDirection = .leftToRight,
        trayOverride: String? = nil,
        options: BookletOptions = BookletOptions()
    ) {
        self.documentName = documentName
        self.pageCount = pageCount
        self.sourcePageBox = sourcePageBox
        self.pageBoxes = pageBoxes
        self.finishedSize = finishedSize
        self.copies = copies
        self.colour = colour
        self.binding = binding
        self.trayOverride = trayOverride
        self.options = options
    }

    /// One box per page, filled in from the modal size where the caller did not
    /// supply them.
    public var resolvedPageBoxes: [PointSize] {
        pageBoxes.count == pageCount
            ? pageBoxes
            : Array(repeating: sourcePageBox, count: max(0, pageCount))
    }
}

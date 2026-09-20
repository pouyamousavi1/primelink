import Foundation
import Units

/// Which way the landscape sheet is turned to fit its portrait page box.
///
/// Both produce a valid A3 page box; the content differs by 180°. Which one is
/// correct is a property of the device, not of geometry, so it is calibrated by
/// a test print rather than reasoned about.
public enum SheetRotation: String, Hashable, Sendable, Codable {
    case counterClockwise
    case clockwise
}

/// Whether the outermost sheet is sent first or last. Also a device property:
/// get it wrong and page 1 lands in the middle of the booklet.
public enum EmissionOrder: String, Hashable, Sendable, Codable {
    case outermostFirst
    case innermostFirst
}

public struct BookletOptions: Hashable, Sendable {
    public var binding: BindingDirection

    /// Extra space at the spine. Defaults to zero because at A4-on-A3 the cells
    /// are *exactly* 210 mm wide — there is no slack, so any gutter is paid for
    /// by shrinking the content. Xerox's own 24 pt default would cost 8.5 mm off
    /// every page.
    public var gutter: Points

    /// Per-sheet paper thickness used for creep compensation. 0.1 mm suits
    /// 80 g/m².
    public var creepCaliper: Millimetres
    /// nil means "decide from the sheet count" using `creepAutoThreshold`.
    public var creepEnabled: Bool?
    /// Below this many sheets the fore-edge shift is invisible, and a
    /// wrong-signed creep is worse than none.
    public var creepAutoThreshold: Int

    /// Sheets per booklet before it is split into several.
    ///
    /// Defaults to the stitcher's full capacity, so a document becomes one
    /// booklet whenever it physically can. 30 sheets at 60–90 g/m² uncoated;
    /// the ceiling falls to 20 at 91–105 and 15 at 106–128 (User Guide p.309),
    /// so heavy stock needs this lowered by hand — nothing in IPP reports what
    /// weight is actually loaded.
    public var maxSheetsPerSignature: Int

    /// Non-nil shrinks all content so nothing falls in the printer's
    /// unprintable border. The device reports a 4.1 mm margin on all four edges
    /// with no borderless mode, so at 1:1 the outer 4.1 mm of head, foot and
    /// fore-edge is lost — the spine loses nothing. Left nil by default: 1:1
    /// keeps the fold at exactly 210 mm and makes any measured scaling in a test
    /// print a bug signal rather than an expected artefact.
    public var safeAreaMargin: Points?

    public var rotation: SheetRotation
    /// Set when the device's duplex flip leaves back sides upside down.
    public var backSideRotate180: Bool
    public var emissionOrder: EmissionOrder

    public init(
        binding: BindingDirection = .leftToRight,
        gutter: Points = .zero,
        creepCaliper: Millimetres = Millimetres(0.1),
        creepEnabled: Bool? = nil,
        creepAutoThreshold: Int = 8,
        maxSheetsPerSignature: Int = 30,
        safeAreaMargin: Points? = nil,
        rotation: SheetRotation = .counterClockwise,
        backSideRotate180: Bool = false,
        emissionOrder: EmissionOrder = .outermostFirst
    ) {
        self.binding = binding
        self.gutter = gutter
        self.creepCaliper = creepCaliper
        self.creepEnabled = creepEnabled
        self.creepAutoThreshold = creepAutoThreshold
        self.maxSheetsPerSignature = maxSheetsPerSignature
        self.safeAreaMargin = safeAreaMargin
        self.rotation = rotation
        self.backSideRotate180 = backSideRotate180
        self.emissionOrder = emissionOrder
    }

    /// The printer's reported unprintable border, for callers that want to fill
    /// in `safeAreaMargin` from the device rather than guess.
    public static let deviceMargin = Millimetres(4.1).points

    func creepApplies(sheetCount: Int) -> Bool {
        creepEnabled ?? (sheetCount > creepAutoThreshold)
    }
}

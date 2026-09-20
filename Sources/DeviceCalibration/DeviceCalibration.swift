import Foundation
import Imposition
import Units

/// The facts about a specific machine that no manual, PPD or IPP attribute list
/// will tell you, and that can only be settled by printing a test sheet and
/// looking at it.
///
/// Gathering these costs paper and a person's attention, so they are captured
/// once, in one place, and persisted — rather than scattered as constants
/// through the job builder where a later edit could quietly contradict them.
public struct DeviceCalibration: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var printerUUID: String?
    public var makeAndModel: String?
    public var calibratedAt: Date?

    // MARK: - Measured behaviour

    /// Whether the printer performs booklet imposition itself.
    ///
    /// If it ever becomes true, the app must send the document unimposed:
    /// imposing twice halves the content and scrambles the order.
    public var deviceImposes: Bool

    /// The IPP `sides` value that yields correctly-registered booklet pages.
    public var sides: String

    /// Which way the landscape layout is turned into its portrait page box.
    public var rotation: SheetRotation

    /// Set when the duplex flip leaves back sides upside down.
    public var backSideRotate180: Bool

    /// Whether the outermost sheet is sent first or last.
    public var emissionOrder: EmissionOrder

    /// The `finishings` enums that produce a folded, stapled booklet.
    public var bookletFinishings: [Int]

    /// Fewest sheets the stitcher will staple. A one-sheet booklet is commonly
    /// folded but not stapled, which looks like a failure until you know.
    public var minimumSheetsForStaple: Int?

    /// Sheets per booklet before splitting.
    ///
    /// Deliberately the stitcher's ceiling rather than a cautious fraction of
    /// it, so a document becomes one booklet whenever it physically can.
    /// Splitting is a real cost to whoever collects the output — two booklets
    /// to keep together, or three — and a thicker spine with a slightly less
    /// crisp fold is worth accepting to avoid it. Lower it by hand for heavy
    /// stock, where the real limit is lower.
    public var maxSheetsPerSignature: Int

    /// The most sheets the stitcher will physically take. Exceeding it risks a
    /// staple fault or a jam, which is the most expensive failure available
    /// here, so this is a hard ceiling rather than a preference.
    ///
    /// 30 sheets at 60–90 g/m² uncoated (User Guide p.309). Heavier stock is
    /// lower — 20 at 91–105, 15 at 106–128 — so this assumes ordinary paper.
    public var hardwareSheetLimit: Int

    /// Observations worth keeping that do not fit a field.
    public var notes: [String]

    public init(
        schemaVersion: Int = 1,
        printerUUID: String? = nil,
        makeAndModel: String? = nil,
        calibratedAt: Date? = nil,
        deviceImposes: Bool = false,
        sides: String = "two-sided-short-edge",
        rotation: SheetRotation = .counterClockwise,
        backSideRotate180: Bool = false,
        emissionOrder: EmissionOrder = .outermostFirst,
        bookletFinishings: [Int] = [13],
        minimumSheetsForStaple: Int? = nil,
        maxSheetsPerSignature: Int = 30,
        hardwareSheetLimit: Int = 30,
        notes: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.printerUUID = printerUUID
        self.makeAndModel = makeAndModel
        self.calibratedAt = calibratedAt
        self.deviceImposes = deviceImposes
        self.sides = sides
        self.rotation = rotation
        self.backSideRotate180 = backSideRotate180
        self.emissionOrder = emissionOrder
        self.bookletFinishings = bookletFinishings
        self.minimumSheetsForStaple = minimumSheetsForStaple
        self.maxSheetsPerSignature = maxSheetsPerSignature
        self.hardwareSheetLimit = hardwareSheetLimit
        self.notes = notes
    }

    /// Applies the measured settings to a booklet options set.
    public func apply(to options: BookletOptions) -> BookletOptions {
        var o = options
        o.rotation = rotation
        o.backSideRotate180 = backSideRotate180
        o.emissionOrder = emissionOrder
        // Clamp to what the stitcher can physically take, never to the
        // preference — reducing someone's explicit choice to a default, with
        // nothing said, is how a control comes to look broken.
        o.maxSheetsPerSignature = min(o.maxSheetsPerSignature, hardwareSheetLimit)
        return o
    }
}

extension DeviceCalibration {
    /// What the PrimeLink C9065 at 192.168.22.24 actually did, verified by
    /// printing and inspecting the sheets on 2026-09-20.
    ///
    /// Each value below was read off paper, not inferred:
    ///   · Two full A4 pages appeared per side at full size, so the device does
    ///     not impose and our imposition must stay.
    ///   · The folded booklet read 1,2,3,4 with every page upright, confirming
    ///     two-sided-short-edge and the counter-clockwise rotation together.
    ///   · The solid square landed top-left and the circle top-right, ruling out
    ///     mirroring, which a rotation-only check would have missed.
    ///   · finishings=13 creased and stapled a two-sheet booklet; a one-sheet
    ///     booklet was creased only, which is the stitcher's minimum.
    public static let primeLinkC9065 = DeviceCalibration(
        printerUUID: "11fe2630-1dd2-11b2-af7a-1c7d224bc77e",
        makeAndModel: "FUJI XEROX PrimeLink C9065",
        deviceImposes: false,
        sides: "two-sided-short-edge",
        rotation: .counterClockwise,
        backSideRotate180: false,
        emissionOrder: .outermostFirst,
        bookletFinishings: [13],
        minimumSheetsForStaple: 2,
        maxSheetsPerSignature: 30,
        hardwareSheetLimit: 30,
        notes: [
            "Verified on paper: device does not re-impose; two full A4 pages per A3 side.",
            "Verified on paper: 4pp read 1,2,3,4 and 8pp read 1-8, every page upright and "
                + "not mirrored — so sides, rotation, and sheet emission order are all correct.",
            "finishings=13 both folds and saddle-staples. A one-sheet booklet comes out "
                + "creased but unstapled: that is the stitcher's two-sheet minimum, not a "
                + "missing attribute. Warn rather than appear broken.",
            "Saddle-stitch capacity: 30 sheets at 60-90 g/m2 uncoated, 25 coated, falling "
                + "to 20 at 91-105 and 15 at 106-128 (User Guide p.309). The default is the "
                + "full 30, so a document stays one booklet whenever it can; on heavier stock "
                + "it must be lowered by hand, since IPP does not report the loaded weight.",
            "ipp-attribute-fidelity is advertised in job-creation-attributes-supported but "
                + "is rejected as unsupported; do not send it.",
            "Accept-Encoding must be identity — the default gzip offer draws HTTP 406.",
            "IPP does not enforce the short-edge-feed rule; a booklet from a long-edge-fed "
                + "tray validates cleanly and would emerge unfoldable. The app must enforce it.",
        ]
    )
}

/// Persists calibration alongside the app's other settings.
public struct CalibrationStore: Sendable {
    public let url: URL

    public init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let base = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("PrimeLink", isDirectory: true)
            self.url = base.appendingPathComponent("calibration.json")
        }
    }

    public func load() -> DeviceCalibration? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(DeviceCalibration.self, from: data)
    }

    public func save(_ calibration: DeviceCalibration) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(calibration).write(to: url, options: .atomic)
    }

    /// Falls back to the measured defaults when nothing has been saved yet, so a
    /// fresh install still behaves correctly on this machine.
    public func loadOrDefault() -> DeviceCalibration {
        load() ?? .primeLinkC9065
    }
}

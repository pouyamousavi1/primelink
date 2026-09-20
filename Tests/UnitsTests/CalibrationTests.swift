import Testing
import Foundation
import Imposition
@testable import DeviceCalibration

@Suite("Device calibration")
struct CalibrationTests {

    @Test("the measured PrimeLink values are the ones verified on paper")
    func measuredValues() {
        let c = DeviceCalibration.primeLinkC9065
        #expect(c.deviceImposes == false, "two full A4 pages appeared per A3 side")
        #expect(c.sides == "two-sided-short-edge")
        #expect(c.rotation == .counterClockwise)
        #expect(c.backSideRotate180 == false, "pages printed upright on both sides")
        #expect(c.emissionOrder == .outermostFirst, "8pp read 1-8 in order")
        #expect(c.bookletFinishings == [13])
        #expect(c.minimumSheetsForStaple == 2, "a one-sheet booklet folds but does not staple")
        #expect(c.maxSheetsPerSignature == 15)
    }

    @Test("calibration survives a round trip through JSON")
    func codableRoundTrip() throws {
        let original = DeviceCalibration.primeLinkC9065
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(
            DeviceCalibration.self, from: try encoder.encode(original))
        #expect(restored == original)
    }

    @Test("calibration overrides booklet options")
    func appliesToOptions() {
        var c = DeviceCalibration.primeLinkC9065
        c.backSideRotate180 = true
        c.rotation = .clockwise
        c.maxSheetsPerSignature = 10

        let applied = c.apply(to: BookletOptions())
        #expect(applied.backSideRotate180 == true)
        #expect(applied.rotation == .clockwise)
        #expect(applied.maxSheetsPerSignature == 10)
    }

    @Test("a tighter user limit is never loosened by calibration")
    func userLimitWins() {
        var options = BookletOptions()
        options.maxSheetsPerSignature = 6
        let applied = DeviceCalibration.primeLinkC9065.apply(to: options)
        #expect(applied.maxSheetsPerSignature == 6,
                "calibration should cap the limit, never raise a stricter user choice")
    }

    @Test("an unsaved store falls back to the measured defaults")
    func storeFallsBack() {
        let store = CalibrationStore(
            url: URL(fileURLWithPath: "/nonexistent/booklet/calibration.json"))
        #expect(store.loadOrDefault() == .primeLinkC9065)
    }
}

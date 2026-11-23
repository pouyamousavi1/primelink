import Testing
import TestSupport
import Foundation
@testable import ESCL

@Suite("Scan adjustments")
struct ScanAdjustmentTests {
    @Test("all four device ranges are read outside the source blocks")
    func recordedRanges() throws {
        let caps = try CapabilitiesParser.parse(try Fixture.data(Fixture.scannerCapabilities))
        #expect(caps.brightness == ScanAdjustRange(min: -3, max: 3, normal: 0, step: 1))
        #expect(caps.contrast == ScanAdjustRange(min: -2, max: 2, normal: 0, step: 1))
        #expect(caps.sharpen == ScanAdjustRange(min: -2, max: 2, normal: 0, step: 1))
        #expect(caps.compressionFactor == ScanAdjustRange(min: -2, max: 2, normal: 1, step: 1))
    }

    @Test("only requested adjustments reach the settings XML")
    func settingsXML() {
        let defaults = ScanSettings().xml(version: "2.63")
        for name in ["Brightness", "Contrast", "Sharpen", "CompressionFactor"] {
            #expect(!defaults.contains("<scan:\(name)>"))
        }
        let settings = ScanSettings(brightness: 2, contrast: -1, sharpen: 1, compressionFactor: -2)
        let xml = settings.xml(version: "2.63")
        #expect(xml.contains("<scan:Brightness>2</scan:Brightness>"))
        #expect(xml.contains("<scan:Contrast>-1</scan:Contrast>"))
        #expect(xml.contains("<scan:Sharpen>1</scan:Sharpen>"))
        #expect(xml.contains("<scan:CompressionFactor>-2</scan:CompressionFactor>"))
        #expect(settings != ScanSettings())
        #expect(Set([settings, ScanSettings()]).count == 2)
    }

    @Test("file size maps onto compression, not a fixed assumed scale")
    func fileSizes() {
        let range = ScanAdjustRange(min: -2, max: 2, normal: 1, step: 1)
        #expect(ScanFileSize.smaller.compression(in: range) == 2)
        #expect(ScanFileSize.normal.compression(in: range) == 1)
        #expect(ScanFileSize.best.compression(in: range) == -2)
    }

    @Test("incomplete adjustment ranges are absent")
    func incompleteRange() throws {
        let xml = """
        <ScannerCapabilities><MakeAndModel>Test</MakeAndModel>
        <BrightnessSupport><Min>-3</Min><Max>3</Max></BrightnessSupport>
        </ScannerCapabilities>
        """
        #expect(try CapabilitiesParser.parse(Data(xml.utf8)).brightness == nil)
    }
}

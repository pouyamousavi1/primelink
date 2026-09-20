import Testing
import Foundation
import Units
@testable import ESCL

private enum Fixture {
    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name))
    }
}

@Suite("Scanner capabilities, parsed from the live device's response")
struct ScannerCapabilitiesTests {

    private func capabilities() throws -> ScannerCapabilities {
        try CapabilitiesParser.parse(try Fixture.data("scanner-capabilities.xml"))
    }

    @Test("identity")
    func identity() throws {
        let c = try capabilities()
        #expect(c.makeAndModel == "PrimeLink C9065")
        #expect(c.version == "2.63")
        #expect(c.serialNumber == "101659")
    }

    @Test("both a glass and a document feeder are reported")
    func bothSources() throws {
        let c = try capabilities()
        #expect(c.availableSources.contains(.platen))
        #expect(c.availableSources.contains(.feeder))
        #expect(c.platen != nil)
        #expect(c.feeder != nil)
    }

    @Test("the feeder scans both sides in one pass and holds 250 sheets")
    func duplexFeeder() throws {
        let c = try capabilities()
        #expect(c.feederSupportsDuplex, "duplex ADF is the capability that makes this worth having")
        #expect(c.feederCapacity == 250)
    }

    @Test("resolutions and colour modes are read for each source")
    func modes() throws {
        let c = try capabilities()
        let feeder = try #require(c.feeder)
        #expect(feeder.resolutions == [200, 300, 400, 600])
        #expect(feeder.colourModes.contains(.colour))
        #expect(feeder.colourModes.contains(.greyscale))
        #expect(feeder.colourModes.contains(.blackAndWhite))
        #expect(feeder.formats.contains("application/pdf"))
    }

    @Test("the scan area reaches A3")
    func maximumSize() throws {
        let c = try capabilities()
        let platen = try #require(c.platen)
        // eSCL states regions in three-hundredths of an inch.
        let widthMM = platen.maxWidth.millimetres.value
        let heightMM = platen.maxHeight.millimetres.value
        #expect(widthMM >= 296 && widthMM <= 298, "expected ~297 mm, got \(widthMM)")
        #expect(heightMM >= 420, "expected at least A3 length, got \(heightMM)")
    }

    @Test("a garbled document is rejected rather than half-parsed")
    func rejectsGarbage() throws {
        #expect(throws: (any Error).self) {
            try CapabilitiesParser.parse(Data("<nonsense/>".utf8))
        }
    }
}

@Suite("Scan settings document")
struct ScanSettingsTests {

    @Test("millimetres convert to eSCL's three-hundredths of an inch")
    func unitConversion() {
        // A4 width, 210 mm = 8.2677 in = 2480 units.
        let a4Width = ScanUnits.from(Millimetres(210))
        #expect(a4Width.value == 2480, "got \(a4Width.value)")
        #expect(abs(a4Width.millimetres.value - 210) < 0.2)
    }

    @Test("a feeder scan states its duplex setting")
    func feederXMLIncludesDuplex() {
        let settings = ScanSettings(source: .feeder, duplex: true)
        let xml = settings.xml(version: "2.63")
        #expect(xml.contains("<pwg:InputSource>Feeder</pwg:InputSource>"))
        #expect(xml.contains("<scan:Duplex>true</scan:Duplex>"))
    }

    @Test("a glass scan omits duplex entirely")
    func platenXMLOmitsDuplex() {
        // Some scanners reject the whole job if duplex is stated for the glass.
        let settings = ScanSettings(source: .platen, duplex: true)
        let xml = settings.xml(version: "2.63")
        #expect(xml.contains("<pwg:InputSource>Platen</pwg:InputSource>"))
        #expect(!xml.contains("Duplex"), "duplex must not be sent for a flatbed scan")
    }

    @Test("a constrained region is expressed in scan units")
    func regionXML() {
        var settings = ScanSettings(source: .platen)
        settings.region = (
            width: ScanUnits.from(Millimetres(210)),
            height: ScanUnits.from(Millimetres(297)))
        let xml = settings.xml(version: "2.63")
        #expect(xml.contains("<pwg:Width>2480</pwg:Width>"))
        #expect(xml.contains("<pwg:Height>3508</pwg:Height>"))
        #expect(xml.contains("escl:ThreeHundredthsOfInches"))
    }

    @Test("colour mode and resolution reach the document")
    func settingsReachXML() {
        let settings = ScanSettings(
            source: .feeder, colourMode: .greyscale, resolution: 600, intent: .photo)
        let xml = settings.xml(version: "2.63")
        #expect(xml.contains("<scan:ColorMode>Grayscale8</scan:ColorMode>"))
        #expect(xml.contains("<scan:XResolution>600</scan:XResolution>"))
        #expect(xml.contains("<scan:YResolution>600</scan:YResolution>"))
        #expect(xml.contains("<scan:Intent>Photo</scan:Intent>"))
    }
}

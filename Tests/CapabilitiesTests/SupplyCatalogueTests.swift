import Testing
import Capabilities

@Suite("Xerox replacement supplies")
struct SupplyCatalogueTests {
    @Test("marker serials and duplicate black cartridges do not affect matching")
    func markerNames() {
        #expect(SupplyCatalogue.part(for: "Black Toner Cartridge2;SN05…")?.partNumber == "006R01734")
        #expect(SupplyCatalogue.part(for: "Magenta Drum Cartridge;SN…")?.partNumber == "013R00664")
        #expect(SupplyCatalogue.part(for: "Tray 1") == nil)
        #expect(SupplyCatalogue.part(for: "Tray 1;black toner") == nil)
    }

    @Test("all catalogue yields match the spec sheet", arguments: [
        ("black toner", "006R01734", 30_000), ("cyan toner", "006R01737", 34_000),
        ("magenta toner", "006R01736", 32_000), ("yellow toner", "006R01735", 34_000),
        ("black drum", "013R00663", 190_000), ("cyan drum", "013R00664", 85_000),
        ("yellow drum", "013R00664", 85_000), ("corotron", "013R00650", 190_000),
        ("fuser", "008R13065", 200_000), ("waste", "008R12990", 50_000),
        ("feed roll", "008R13169", 300_000),
    ])
    func yields(_ name: String, _ part: String, _ pages: Int) {
        let supply = SupplyCatalogue.part(for: name.uppercased())
        #expect(supply?.partNumber == part)
        #expect(supply?.yieldPages == pages)
    }
}

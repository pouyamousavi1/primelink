import Testing
import Foundation
import ESCL
import Presets

@Suite("Scan preset compatibility")
struct ScanPresetCompatibilityTests {
    @Test("JSON saved before adjustments and OCR still decodes")
    func oldJSON() throws {
        let json = """
        {"source":"Feeder","colour":"Grayscale8","resolution":300,"duplex":true,
         "paperName":"A4","asJPEG":false,"removeBlankPages":true}
        """
        let preset = try JSONDecoder().decode(ScanPreset.self, from: Data(json.utf8))
        #expect(preset.duplex && preset.removeBlankPages)
        #expect(preset.intent == nil)
        #expect(preset.brightness == nil && preset.contrast == nil && preset.sharpen == nil)
        #expect(preset.fileSize == nil && preset.makeSearchable == nil)
    }

    @Test("new fields survive a JSON round trip")
    func newJSON() throws {
        let preset = ScanPreset(source: .platen, colour: .colour, resolution: 300, duplex: false,
                                paperName: nil, asJPEG: false, removeBlankPages: false,
                                intent: .textAndGraphic, brightness: 2, contrast: -1, sharpen: 1,
                                fileSize: .best, makeSearchable: true)
        let data = try JSONEncoder().encode(preset)
        #expect(try JSONDecoder().decode(ScanPreset.self, from: data) == preset)
    }
}

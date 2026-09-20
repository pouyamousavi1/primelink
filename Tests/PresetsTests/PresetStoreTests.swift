import Testing
import Foundation
import ESCL
import Imposition
import JobBuilder
import Units
@testable import Presets

private func temporaryStore() -> PresetStore {
    PresetStore(url: FileManager.default.temporaryDirectory
        .appendingPathComponent("presets-\(UUID().uuidString).json"))
}

@Suite("Saved setups")
struct PresetStoreTests {

    @Test("a booklet setup survives being written and read back")
    func bookletRoundTrip() throws {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.url) }

        try store.save([Preset(name: "Course handbook", configuration: .booklet(
            BookletPreset(copies: 3, colour: .monochrome, binding: .leftToRight,
                          maxSheets: 12, shrinkToSafeArea: true)))])

        let loaded = store.load()
        #expect(loaded.count == 1)
        #expect(loaded[0].name == "Course handbook")
        guard case .booklet(let restored) = loaded[0].configuration else {
            Issue.record("expected a booklet configuration"); return
        }
        #expect(restored.copies == 3)
        #expect(restored.maxSheets == 12)
        #expect(restored.shrinkToSafeArea)
    }

    @Test("a document setup keeps its finishing choices")
    func documentRoundTrip() throws {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.url) }

        try store.save([Preset(name: "Stapled report", configuration: .document(
            DocumentPreset(copies: 1, colour: .colour, duplex: .longEdge,
                           staple: .dualLeft, punch: .quadLeft, quality: .high,
                           collate: true, tray: "tray-3")))])

        guard case .document(let restored) = store.load()[0].configuration else {
            Issue.record("expected a document configuration"); return
        }
        #expect(restored.staple == .dualLeft)
        #expect(restored.punch == .quadLeft)
        #expect(restored.quality == .high)
        #expect(restored.tray == "tray-3")
    }

    @Test("a scan setup keeps duplex and blank-page removal")
    func scanRoundTrip() throws {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.url) }

        try store.save([Preset(name: "Archive duplex", configuration: .scan(
            ScanPreset(source: .feeder, colour: .greyscale, resolution: 300,
                       duplex: true, paperName: "A4", asJPEG: false,
                       removeBlankPages: true)))])

        guard case .scan(let restored) = store.load()[0].configuration else {
            Issue.record("expected a scan configuration"); return
        }
        #expect(restored.duplex)
        #expect(restored.removeBlankPages)
        #expect(restored.paperName == "A4")
    }

    @Test("summaries describe a setup without having to open it")
    func summaries() {
        let booklet = Preset(name: "x", configuration: .booklet(
            BookletPreset(copies: 2, colour: .monochrome, binding: .leftToRight,
                          maxSheets: 15, shrinkToSafeArea: false)))
        #expect(booklet.summary.contains("Black & white"))
        #expect(booklet.summary.contains("2 copies"))

        let scan = Preset(name: "y", configuration: .scan(
            ScanPreset(source: .feeder, colour: .colour, resolution: 600,
                       duplex: true, paperName: nil, asJPEG: false, removeBlankPages: true)))
        #expect(scan.summary.contains("both sides"))
        #expect(scan.summary.contains("drop blanks"))
    }

    @Test("an absent file reads as no presets rather than failing")
    func missingFile() {
        let store = PresetStore(url: URL(fileURLWithPath: "/nonexistent/primelink/presets.json"))
        #expect(store.load().isEmpty)
    }
}

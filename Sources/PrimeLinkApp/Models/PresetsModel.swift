import Foundation
import Observation
import Presets
import Units

@MainActor
@Observable
final class PresetsModel {
    private(set) var presets: [Preset] = []
    private let store = PresetStore()

    init() { presets = store.load() }

    func presets(matching kind: PresetKind) -> [Preset] {
        presets.filter { preset in
            switch (preset.configuration, kind) {
            case (.booklet, .booklet), (.document, .document), (.scan, .scan): return true
            default: return false
            }
        }
    }

    func add(name: String, configuration: Preset.Configuration) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        // Saving under an existing name replaces it, which is what people
        // expect from "save" and avoids a list of near-duplicates.
        presets.removeAll { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
            && sameKind($0.configuration, configuration) }
        presets.append(Preset(name: trimmed, configuration: configuration))
        presets.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        persist()
    }

    func remove(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        persist()
    }

    private func sameKind(_ a: Preset.Configuration, _ b: Preset.Configuration) -> Bool {
        a.kindLabel == b.kindLabel
    }

    private func persist() {
        try? store.save(presets)
    }
}

enum PresetKind { case booklet, document, scan }

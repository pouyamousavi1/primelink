import SwiftUI
import Presets

/// One-touch workflows: save the current setup under a name and run it again
/// in a click.
struct PresetBar: View {
    let kind: PresetKind
    @Environment(AppModel.self) private var model
    @State private var isNaming = false
    @State private var draftName = ""

    private var matching: [Preset] { model.presets.presets(matching: kind) }

    var body: some View {
        HStack(spacing: 8) {
            if matching.isEmpty {
                Text("No saved setups yet")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(matching) { preset in
                            PresetChip(preset: preset) {
                                model.apply(preset)
                            } onDelete: {
                                model.presets.remove(preset)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            Button {
                draftName = ""
                isNaming = true
            } label: {
                Label("Save setup", systemImage: "plus.circle")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .popover(isPresented: $isNaming, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Name this setup").font(.system(size: 12, weight: .medium))
                    TextField("Course handbook", text: $draftName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 230)
                        .onSubmit(save)
                    HStack {
                        Spacer()
                        Button("Cancel") { isNaming = false }
                        Button("Save", action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(draftName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(14)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func save() {
        let configuration = kind == .scan
            ? model.currentScanConfiguration()
            : model.currentConfiguration()
        model.presets.add(name: draftName, configuration: configuration)
        isNaming = false
    }
}

private struct PresetChip: View {
    let preset: Preset
    let onApply: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onApply) {
            HStack(spacing: 5) {
                Image(systemName: preset.configuration.symbol).font(.system(size: 9))
                Text(preset.name).font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(.quaternary.opacity(0.7)))
        }
        .buttonStyle(.plain)
        .help(preset.summary)
        .accessibilityLabel("\(preset.name). \(preset.summary). Activate to apply.")
        .contextMenu {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

import SwiftUI
import Capabilities

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(Section.allCases, selection: $model.section) { section in
                Label(section.label, systemImage: section.symbol)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 168, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom) { ConnectionFooter() }
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbar { PrinterStatusToolbar() }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.section {
        case .print:   PrintSection()
        case .scan:    ScanSection()
        case .jobs:    JobsSection()
        case .printer: PrinterSection()
        case .admin:   AdminSection()
        }
    }
}

/// Address and connection state, kept at the foot of the sidebar where it is
/// visible but out of the way.
private struct ConnectionFooter: View {
    @Environment(AppModel.self) private var model
    @State private var isEditing = false
    @State private var draftHost = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            if isEditing {
                HStack(spacing: 6) {
                    TextField("Address", text: $draftHost)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .onSubmit { commit() }
                    Button("Go", action: commit)
                        .font(.system(size: 11))
                }
            } else {
                Button {
                    draftHost = model.host
                    isEditing = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(model.capabilities == nil ? Color.secondary : Color.green)
                            .frame(width: 7, height: 7)
                        Text(model.host)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Image(systemName: "pencil")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Printer address \(model.host). Activate to change.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func commit() {
        isEditing = false
        let target = draftHost.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty, target != model.host else { return }
        Task { await model.changeHost(to: target) }
    }
}

/// Printer identity, live state and tray chips, in the window toolbar so every
/// section shows the same truth.
private struct PrinterStatusToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.capabilities?.makeAndModel ?? "Not connected")
                    .font(.system(size: 11, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(statusTint)
            }
            .accessibilityElement(children: .combine)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let capabilities = model.capabilities {
                ForEach(loadedTrays(capabilities), id: \.source) { tray in
                    TrayChip(tray: tray)
                }
            }
            Button {
                Task { await model.identify() }
            } label: {
                Image(systemName: "light.beacon.max")
            }
            .help("Flash the printer's panel so you can tell which machine this is")
            .accessibilityLabel("Identify printer")

            Button {
                Task { await model.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(model.isRefreshing)
            .help("Re-read trays, supplies and the queue")
            .accessibilityLabel("Refresh")
        }
    }

    // Prefiltered rather than filtered inside ForEach.
    private func loadedTrays(_ capabilities: PrinterCapabilities) -> [Tray] {
        capabilities.trays.filter { !$0.isUnavailable && $0.size != nil }
    }

    private var subtitle: String {
        if let error = model.connectionError { return error }
        guard let c = model.capabilities else { return model.host }
        if !c.errorReasons.isEmpty { return c.errorReasons.joined(separator: ", ") }
        return c.state.label
    }

    private var statusTint: Color {
        guard let c = model.capabilities else { return .secondary }
        return c.errorReasons.isEmpty ? .secondary : .orange
    }
}

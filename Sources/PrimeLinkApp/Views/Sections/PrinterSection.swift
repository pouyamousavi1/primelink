import SwiftUI
import AppKit
import Capabilities
import DriverBackend

struct PrinterSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let queue = model.driverQueue {
                    DriverQueueCard(queue: queue)
                }
                if let capabilities = model.capabilities {
                    OverviewCard(capabilities: capabilities)
                    TraysCard(trays: capabilities.trays)
                    SuppliesCard(markers: capabilities.markers)
                    if !capabilities.alerts.isEmpty {
                        AlertsCard(alerts: capabilities.alerts)
                    }
                } else {
                    ContentUnavailableView(
                        "Not connected",
                        systemImage: "printer.dotmatrix",
                        description: Text(model.connectionError ?? "Could not reach \(model.host)."))
                    .padding(40)
                }
            }
            .padding(20)
        }
        .task { if model.capabilities == nil { await model.refresh() } }
    }
}

private struct DriverQueueCard: View {
    @Environment(AppModel.self) private var model
    let queue: DriverQueue

    var body: some View {
        Card("Mac print queue") {
            Text(queue.name).font(.system(size: 12, weight: .medium))
            let mismatches = FittedHardware.mismatches(on: queue)
            if mismatches.isEmpty {
                Label("Queue matches the fitted hardware", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(.green)
            } else {
                ForEach(mismatches, id: \.option) { mismatch in
                    Text("\(mismatch.option): \(mismatch.have ?? "not set") → \(mismatch.want)")
                        .font(.system(size: 11))
                }
                Button("Match print queue to hardware") {
                    Task { await model.matchQueueToHardware() }
                }
                .disabled(model.isMatchingHardware)
                Text("macOS will ask for administrator approval to update the queue.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if let error = model.hardwareMatchError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange)
            }
        }
    }
}

private struct OverviewCard: View {
    let capabilities: PrinterCapabilities

    var body: some View {
        Card("Printer") {
            HStack(spacing: 22) {
                Fact("Model", capabilities.makeAndModel)
                Fact("State", capabilities.state.label)
                if let firmware = capabilities.firmware { Fact("Firmware", firmware) }
                Fact("Queue", "\(capabilities.queuedJobCount)")
            }
            if !capabilities.errorReasons.isEmpty {
                NoteRow(symbol: "exclamationmark.triangle.fill", tint: .orange,
                        message: capabilities.errorReasons.joined(separator: ", "),
                        remedy: nil)
            }
        }
    }
}

private struct TraysCard: View {
    let trays: [Tray]

    var body: some View {
        Card("Paper") {
            Text("A booklet can only be folded from a tray fed short-edge-first.")
                .font(.system(size: 11)).foregroundStyle(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
                GridRow {
                    HeaderCell("Tray"); HeaderCell("Paper"); HeaderCell("Feed")
                    HeaderCell("Level"); HeaderCell("Booklets")
                }
                ForEach(trays, id: \.source) { tray in
                    GridRow {
                        Text(tray.source).font(.system(size: 11, weight: .medium))
                        Text(tray.isUnavailable ? "empty" : tray.describesPaper)
                            .font(.system(size: 11))
                            .foregroundStyle(tray.isUnavailable ? .secondary : .primary)
                        Text(tray.isUnavailable ? "—" : tray.feed.rawValue)
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Text(tray.levelPercent.map { "\($0)%" } ?? "—")
                            .font(.system(size: 11)).monospacedDigit()
                        if tray.isUnavailable {
                            Text("—").font(.system(size: 11)).foregroundStyle(.secondary)
                        } else if tray.feed.canFold {
                            Label("yes", systemImage: "checkmark")
                                .font(.system(size: 11)).foregroundStyle(.green)
                        } else {
                            Text("long-edge feed").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct HeaderCell: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
    }
}

private struct SuppliesCard: View {
    let markers: [Marker]

    var body: some View {
        Card("Supplies") {
            ForEach(markers, id: \.name) { marker in
                SupplyRow(marker: marker)
            }
            Text("Xerox part numbers. Fuji Xerox regions may use different codes. Check the cartridge label.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

private struct SupplyRow: View {
    let marker: Marker

    private var shortName: String {
        marker.name.split(separator: ";").first.map(String.init) ?? marker.name
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(shortName).font(.system(size: 11))
                if let part = SupplyCatalogue.part(for: marker.name) {
                    HStack(spacing: 4) {
                        Text("\(part.partNumber) · ~\(part.yieldPages.formatted()) pages")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(part.partNumber, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc").font(.system(size: 9))
                        }
                        .buttonStyle(.borderless).help("Copy part number")
                        .accessibilityLabel("Copy part number \(part.partNumber)")
                    }
                }
            }
            .frame(width: 230, alignment: .leading)
            ProgressView(value: Double(max(0, marker.level)), total: 100)
                .progressViewStyle(.linear)
                .tint(tint)
                .frame(width: 150)
            Text(marker.level >= 0 ? "\(marker.level)%" : "—")
                .font(.system(size: 11)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
            if marker.isExhausted {
                Text("needs replacing").font(.system(size: 10)).foregroundStyle(.red)
            } else if marker.isLow {
                Text("low").font(.system(size: 10)).foregroundStyle(.orange)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(shortName), \(marker.level) percent")
    }

    private var tint: Color {
        if marker.isExhausted { return .red }
        if marker.isLow { return .orange }
        return .accentColor
    }
}

private struct AlertsCard: View {
    let alerts: [String]

    var body: some View {
        Card("The printer says") {
            // The device's own wording, which is more precise than anything
            // this app could paraphrase.
            ForEach(alerts, id: \.self) { alert in
                Text(alert).font(.system(size: 11))
            }
        }
    }
}

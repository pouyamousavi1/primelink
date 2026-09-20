import SwiftUI
import AppKit
import ESCL
import Units

struct ScanSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var scan = model.scan
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let capabilities = scan.capabilities {
                    ScannerCard(capabilities: capabilities, state: scan.scannerState)
                    Card("Scan") {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                            GridRow {
                                ScanLabel("From")
                                Picker("", selection: $scan.source) {
                                    ForEach(capabilities.availableSources, id: \.self) { source in
                                        Text(source.label).tag(source)
                                    }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                            }
                            if scan.canDuplex {
                                GridRow {
                                    ScanLabel("Sides")
                                    Toggle("Scan both sides in one pass", isOn: $scan.duplex)
                                        .font(.system(size: 12))
                                }
                            }
                            GridRow {
                                ScanLabel("Colour")
                                Picker("", selection: $scan.colour) {
                                    ForEach(sourceColours, id: \.self) { mode in
                                        Text(mode.label).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                            }
                            GridRow {
                                ScanLabel("Resolution")
                                Picker("", selection: $scan.resolution) {
                                    ForEach(sourceResolutions, id: \.self) { dpi in
                                        Text("\(dpi) dpi").tag(dpi)
                                    }
                                }
                                .labelsHidden().frame(width: 260)
                            }
                            GridRow {
                                ScanLabel("Page size")
                                Picker("", selection: $scan.regionPaper) {
                                    Text("Whole area").tag(PaperSize?.none)
                                    ForEach(scanPaperSizes, id: \.self) { paper in
                                        Text(paper.name).tag(PaperSize?.some(paper))
                                    }
                                }
                                .labelsHidden().frame(width: 260)
                            }
                            GridRow {
                                ScanLabel("Blank pages")
                                Toggle("Drop blank sides automatically", isOn: $scan.removeBlankPages)
                                    .font(.system(size: 12))
                                    .disabled(scan.asJPEG)
                                    .help(scan.asJPEG
                                          ? "Only applies to PDF output"
                                          : "Useful when single-sided originals go through the duplex feeder")
                            }
                            GridRow {
                                ScanLabel("Save as")
                                HStack(spacing: 10) {
                                    Picker("", selection: $scan.asJPEG) {
                                        Text("PDF").tag(false)
                                        Text("JPEG").tag(true)
                                    }
                                    .pickerStyle(.segmented).labelsHidden().frame(width: 130)
                                    Toggle("Open when done", isOn: $scan.openWhenDone)
                                        .font(.system(size: 12))
                                }
                            }
                        }
                        .font(.system(size: 12))

                        Text(scan.source == .feeder
                             ? "Pages go in the document feeder, face up."
                             : "Place the page on the glass, face down.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    ScanResultCard(phase: scan.phase, removedPages: scan.blankPagesRemoved)
                } else {
                    Card {
                        Label("Scanner not available", systemImage: "scanner")
                            .font(.system(size: 12, weight: .semibold))
                        Text(scan.error ?? "Could not reach the scanner.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                PresetBar(kind: .scan)
                Divider()
                actionBar
            }
        }
        .task { if scan.capabilities == nil { await scan.refresh() } }
    }

    private var sourceColours: [ScanColourMode] {
        model.scan.sourceCapabilities?.colourModes ?? ScanColourMode.allCases
    }
    private var sourceResolutions: [Int] {
        model.scan.sourceCapabilities?.resolutions ?? [200, 300, 400, 600]
    }
    /// Only sizes the source can physically accommodate.
    private var scanPaperSizes: [PaperSize] {
        guard let caps = model.scan.sourceCapabilities else { return [] }
        let maxW = caps.maxWidth.millimetres.value
        let maxH = caps.maxHeight.millimetres.value
        return PaperSize.known.filter { paper in
            paper.ippSize.xDimension.millimetres.value <= maxW + 1
                && paper.ippSize.yDimension.millimetres.value <= maxH + 1
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            if case .scanning(let page) = model.scan.phase {
                ProgressView().controlSize(.small)
                Text(page == 0 ? "Starting…" : "Scanned \(page) page\(page == 1 ? "" : "s")…")
                    .font(.system(size: 12))
            }
            Spacer()
            Button {
                Task { await model.scan.scan() }
            } label: {
                Text("Scan").frame(minWidth: 110)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(model.scan.capabilities == nil || model.scan.phase.isScanning)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct ScanLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).gridColumnAlignment(.trailing).foregroundStyle(.secondary)
    }
}

private struct ScannerCard: View {
    let capabilities: ScannerCapabilities
    let state: String

    var body: some View {
        Card {
            HStack(spacing: 18) {
                Fact("Scanner", capabilities.makeAndModel)
                Fact("State", state)
                if capabilities.feederSupportsDuplex {
                    Fact("Feeder", capabilities.feederCapacity.map { "\($0) sheets, duplex" } ?? "duplex")
                }
            }
        }
    }
}

private struct ScanResultCard: View {
    let phase: ScanModel.Phase
    var removedPages: [Int] = []

    var body: some View {
        switch phase {
        case .finished(let files):
            Card("Saved") {
                if !removedPages.isEmpty {
                    Text("\(removedPages.count) blank side\(removedPages.count == 1 ? "" : "s") removed.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                ForEach(files, id: \.self) { url in
                    HStack(spacing: 6) {
                        Image(systemName: "doc.fill").font(.system(size: 10))
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(url.lastPathComponent).font(.system(size: 11))
                        Spacer()
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.link).font(.system(size: 11))
                    }
                }
            }
        case .failed(let message):
            Card {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }
        default:
            EmptyView()
        }
    }
}

extension ScanModel.Phase {
    var isScanning: Bool {
        if case .scanning = self { return true }
        return false
    }
}

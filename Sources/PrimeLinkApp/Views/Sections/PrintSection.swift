import SwiftUI
import UniformTypeIdentifiers
import Capabilities
import Imposition
import JobBuilder
import DriverBackend
import Units

struct PrintSection: View {
    @Environment(AppModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if let document = model.document {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("", selection: $model.printMode) {
                            ForEach(PrintMode.allCases, id: \.self) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 260)

                        DocumentCard(document: document) { model.clearDocument() }

                        if let refusal = model.refusal {
                            RefusalCard(refusal: refusal)
                        }
                        if model.printMode == .booklet {
                            BookletSettings()
                            if let job = model.job {
                                BookletPreflight(job: job)
                                PreviewToggle(sideCount: job.plan.sides.count)
                            }
                        } else {
                            DocumentSettings()
                            FinishingCard()
                            CoversCard()
                            HandlingCard()
                            if let job = model.plainJob { DocumentPreflight(job: job) }
                        }
                    }
                    .padding(20)
                }
                Divider()
                PresetBar(kind: model.printMode == .booklet ? .booklet : .document)
                Divider()
                PrintActionBar()
            } else {
                EmptyDropTarget(
                    symbol: "doc.badge.plus",
                    title: "Drop a PDF here",
                    subtitle: "Booklets work out their own paper size and folding.\nDocuments give you stapling, punching and trays.",
                    isTargeted: isTargeted)
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first(where: { $0.pathExtension.lowercased() == "pdf" })
                    else { return false }
                    model.open(url)
                    return true
                } isTargeted: { isTargeted = $0 }
            }
        }
    }
}

private struct BookletSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Card("Booklet") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    SettingLabel("Finished size")
                    VStack(alignment: .leading, spacing: 3) {
                        Picker("", selection: $model.finishedSize) {
                            Text("Match the document").tag(PaperSize?.none)
                            ForEach(model.availableFinishedSizes, id: \.ippKeyword) { size in
                                Text(sheetDescription(size)).tag(PaperSize?.some(size))
                            }
                        }
                        .labelsHidden().frame(width: 240)
                        Text("The document is scaled to this. Nothing is cropped.")
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
                GridRow {
                    SettingLabel("Copies")
                    Stepper(value: $model.copies, in: 1 ... 99) {
                        Text("\(model.copies)").monospacedDigit()
                    }
                    .frame(width: 110)
                }
                GridRow {
                    SettingLabel("Colour")
                    ColourPicker(selection: $model.colour,
                                 degradedParts: model.capabilities?.exhaustedColourParts ?? [])
                }
                GridRow {
                    SettingLabel("Binding")
                    Picker("", selection: $model.binding) {
                        Text("Left to right").tag(BindingDirection.leftToRight)
                        Text("Right to left").tag(BindingDirection.rightToLeft)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Sheets per booklet")
                    HStack(spacing: 8) {
                        Stepper(value: $model.maxSheets, in: 1 ... model.hardwareSheetLimit) {
                            Text("\(model.maxSheets)").monospacedDigit()
                        }
                        .frame(width: 110)
                        Text("up to \(model.hardwareSheetLimit) on ordinary paper")
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
                WatermarkSettings()
                GridRow {
                    SettingLabel("Margins")
                    Toggle("Shrink slightly so nothing is cut off", isOn: $model.shrinkToSafeArea)
                        .font(.system(size: 12))
                }
            }
            .font(.system(size: 12))
        }
    }
}

private struct DocumentSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Card("Document") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    SettingLabel("Copies")
                    HStack(spacing: 10) {
                        Stepper(value: $model.copies, in: 1 ... 999) {
                            Text("\(model.copies)").monospacedDigit()
                        }
                        .frame(width: 110)
                        Toggle("Collate", isOn: $model.collate).font(.system(size: 12))
                    }
                }
                GridRow {
                    SettingLabel("Colour")
                    ColourPicker(selection: $model.colour,
                                 degradedParts: model.capabilities?.exhaustedColourParts ?? [])
                }
                GridRow {
                    SettingLabel("Sides")
                    Picker("", selection: $model.duplex) {
                        ForEach(DuplexOption.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Paper")
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("", selection: $model.paperChoice) {
                            Text("Match document").tag(PaperChoice.matchDocument)
                            Text("C5 envelope").tag(PaperChoice.envelope(.c5))
                            Text("C4 envelope").tag(PaperChoice.envelope(.c4))
                            Text("#10 envelope").tag(PaperChoice.envelope(.number10))
                            Text("Custom size…").tag(PaperChoice.custom)
                        }
                        .labelsHidden().frame(width: 240)
                        if model.paperChoice == .custom {
                            HStack {
                                TextField("Width", value: $model.customWidthMM, format: .number)
                                Text("×")
                                TextField("Height", value: $model.customHeightMM, format: .number)
                                Text("mm")
                            }
                            .textFieldStyle(.roundedBorder).frame(width: 240)
                            Text("Width 100–330.2 mm · Length 148–660.4 mm · Bypass tray")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                }
                WatermarkSettings()
                GridRow {
                    SettingLabel("Tray")
                    Picker("", selection: $model.trayChoice) {
                        Text("Choose automatically").tag(String?.none)
                        ForEach(model.selectableTrays, id: \.source) { tray in
                            Text("\(tray.source) — \(tray.describesPaper)")
                                .tag(String?.some(tray.source))
                        }
                        ForEach(model.extraDriverTrays, id: \.self) { source in
                            Text(source == "tray-6" ? "Tray 6 (OHCF)" : "Tray 7 (OHCF)")
                                .tag(String?.some(source))
                        }
                    }
                    .labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Pages per sheet")
                    HStack(spacing: 8) {
                        Picker("", selection: $model.pagesPerSheet) {
                            ForEach(NUpImposer.supportedCounts, id: \.self) { count in
                                Text(count == 1 ? "One" : "\(count)").tag(count)
                            }
                        }
                        .labelsHidden().frame(width: 110)
                        if model.pagesPerSheet > 1 {
                            Text("arranged here, not by the printer")
                                .font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                    }
                }
                GridRow {
                    SettingLabel("Pages")
                    HStack(spacing: 8) {
                        TextField("All", text: $model.pageRangeText)
                            .textFieldStyle(.roundedBorder).frame(width: 110)
                        Text("e.g. 5-8").font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
            }
            .font(.system(size: 12))
        }
    }
}

private struct WatermarkSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        GridRow {
            SettingLabel("Watermark")
            VStack(alignment: .leading, spacing: 6) {
                Picker("", selection: $model.watermark) {
                    ForEach(WatermarkChoice.allCases, id: \.self) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
                .labelsHidden().frame(width: 240)
                if model.watermark == .custom {
                    TextField("Watermark text", text: $model.customWatermark)
                        .textFieldStyle(.roundedBorder).frame(width: 240)
                }
            }
        }
    }
}

/// "A4 pages on A3 sheets" — names both halves, because the whole point is
/// that the user no longer has to know the second one.
private func sheetDescription(_ size: PaperSize) -> String {
    guard let sheet = size.doubledForBooklet else { return size.name }
    return "\(size.name) pages on \(sheet.name) sheets"
}

/// Staple, punch, quality and delivery — folded away, because most jobs leave
/// all four alone.
private struct FinishingCard: View {
    @Environment(AppModel.self) private var model
    @State private var isExpanded = false

    var body: some View {
        @Bindable var model = model
        CollapsibleCard(
            title: "Finishing",
            summary: model.finishingSummary,
            isActive: model.finishingIsActive,
            isExpanded: $isExpanded
        ) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    SettingLabel("Staple")
                    Picker("", selection: $model.staple) {
                        ForEach(model.availableStaples, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Hole punch")
                    Picker("", selection: $model.punch) {
                        ForEach(model.availablePunches, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Quality")
                    Picker("", selection: $model.quality) {
                        ForEach(PrintQuality.allCases, id: \.self) { q in
                            Text(q.label).tag(q)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Optimise for")
                    Picker("", selection: $model.contentOptimise) {
                        Text("Automatic").tag(String?.none)
                        Text("Text").tag(String?.some("text"))
                        Text("Graphics").tag(String?.some("graphics"))
                        Text("Text and graphics").tag(String?.some("text-and-graphics"))
                    }
                    .labelsHidden().frame(width: 240)
                }
                GridRow {
                    SettingLabel("Deliver to")
                    Picker("", selection: $model.outputBin) {
                        Text("Let the finisher decide").tag(String?.none)
                        ForEach(model.availableOutputBins, id: \.self) { bin in
                            Text(bin).tag(String?.some(bin))
                        }
                    }
                    .labelsHidden().frame(width: 240)
                }
            }
            .font(.system(size: 12))
        }
    }
}

/// Features the Xerox driver can reach and IPP cannot.
///
/// Each one flips the job onto the driver route, which is stated plainly rather
/// than happening invisibly — the two routes behave differently enough that it
/// is worth knowing which one a job took.
private struct HandlingCard: View {
    @Environment(AppModel.self) private var model

    @State private var isExpanded = false

    var body: some View {
        @Bindable var model = model
        CollapsibleCard(
            title: "Handling",
            summary: model.driverQueue == nil ? "Driver queue unavailable" : model.handlingSummary,
            isActive: model.handlingIsActive,
            isExpanded: $isExpanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
            if model.driverQueue == nil {
                Label(model.driverQueueProblem ?? "The Xerox driver queue is not available.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
                Text("Secure, sample, delayed and mailbox jobs, tri-folds, square fold, trim, "
                     + "driver punch, gloss, blank-page skipping, mirroring, banners, blank covers, "
                     + "OHCF trays, separators and accounting need it. "
                     + "Everything else still works over the network.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            } else if let queue = model.driverQueue {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    if ["Secure", "Proof", "Delay", "StoreInFolder"].contains(where: {
                        queue.supports("XRJobType", $0)
                    }) {
                        GridRow {
                            SettingLabel("Release")
                            DriverReleaseSettings(queue: queue)
                        }
                    }
                    if model.availableFolds.count > 1 {
                        GridRow {
                            SettingLabel("Fold")
                            VStack(alignment: .leading, spacing: 3) {
                                Picker("", selection: $model.driverFold) {
                                    ForEach(model.availableFolds, id: \.self) { fold in
                                        Text(fold.label).tag(fold)
                                    }
                                }
                                .labelsHidden().frame(width: 240)
                                if model.canSquareFold {
                                    Picker("Square fold", selection: $model.squareFold) {
                                        ForEach(SquareFold.allCases, id: \.self) { fold in
                                            Text(fold.label).tag(fold)
                                        }
                                    }
                                    .frame(width: 280)
                                    if queue.supports("XRTrimBooklet", "True") {
                                        Toggle("Trim the fore-edge", isOn: $model.trimBooklet)
                                    }
                                }
                                if let note = foldNote {
                                    Text(note).font(.system(size: 10)).foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    if model.availableDriverPunches.count > 1 {
                        GridRow {
                            SettingLabel("Punch")
                            VStack(alignment: .leading, spacing: 3) {
                                Picker("", selection: $model.driverPunch) {
                                    ForEach(model.availableDriverPunches, id: \.self) { punch in
                                        Text(punch.label).tag(punch)
                                    }
                                }
                                .labelsHidden().frame(width: 300)
                                Text("Coil punch prepares sheets for GBC binding.")
                                    .font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if queue.supports("XRGlossLevel", "Enhanced")
                        || queue.supports("XRSkipBlankPages", "True")
                        || queue.supports("MirrorPrint", "True")
                        || queue.supports("XRBannerSheet", "AtStart") {
                        GridRow {
                            SettingLabel("Finish")
                            DriverFinishSettings(queue: queue)
                        }
                    }
                    GridRow {
                        SettingLabel("Separators")
                        Toggle("A sheet between each set", isOn: $model.separatorsAfterSet)
                            .font(.system(size: 12))
                    }
                    GridRow {
                        SettingLabel("Binding margin")
                        HStack(spacing: 8) {
                            Slider(value: $model.bindingShift, in: 0 ... 36, step: 3)
                                .frame(width: 150)
                            Text(model.bindingShift == 0
                                 ? "none"
                                 : String(format: "%.0f mm", model.bindingShift / 72 * 25.4))
                                .font(.system(size: 11)).monospacedDigit().frame(width: 52)
                        }
                    }
                    GridRow {
                        SettingLabel("Account")
                        HStack(spacing: 8) {
                            TextField("User ID", text: $model.accountingUserID)
                                .textFieldStyle(.roundedBorder).frame(width: 110)
                            TextField("Account ID", text: $model.accountingAccountID)
                                .textFieldStyle(.roundedBorder).frame(width: 110)
                        }
                    }
                }
                .font(.system(size: 12))

                RouteBadge()
            }
            }
        }
    }

    /// Tri-folds are strictly limited by the manual, so say so before the job
    /// reaches the folder rather than after.
    private var foldNote: String? {
        let fold = model.driverFold
        guard fold.needsTriFoldModule else { return nil }
        let sizes = fold.permittedPaper.map(\.name).joined(separator: " or ")
        return "\(sizes) only, 60–90 g/m² uncoated, delivered to the fold tray."
    }
}

private struct DriverReleaseSettings: View {
    @Environment(AppModel.self) private var model
    let queue: DriverQueue

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 5) {
            if queue.supportsSecurePrint {
                Toggle("Hold for a passcode at the machine", isOn: $model.securePrint)
                if model.securePrint {
                    HStack(spacing: 8) {
                        TextField("Passcode", text: $model.securePasscode)
                            .textFieldStyle(.roundedBorder).frame(width: 110)
                        Text("digits, 1–12. Released at the panel only.")
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
            }
            if queue.supports("XRJobType", "Proof") {
                Toggle("Print one set first, hold the rest", isOn: $model.sampleSet)
                    .disabled(model.securePrint)
            }
            if queue.supports("XRJobType", "Delay") {
                Toggle("Print later", isOn: $model.delayPrint)
                    .disabled(model.securePrint || model.sampleSet || model.storeInMailbox)
                if model.delayPrint {
                    DatePicker("Release at", selection: $model.delayUntil, in: Date()...,
                               displayedComponents: [.date, .hourAndMinute])
                        .controlSize(.small).fixedSize()
                        .disabled(model.securePrint || model.sampleSet || model.storeInMailbox)
                }
            }
            if queue.supports("XRJobType", "StoreInFolder") {
                Toggle("Save to mailbox, don't print", isOn: $model.storeInMailbox)
                    .disabled(model.securePrint || model.sampleSet)
                if model.storeInMailbox {
                    Stepper("Mailbox \(model.mailboxNumber)", value: $model.mailboxNumber, in: 1...500)
                        .fixedSize().disabled(model.securePrint || model.sampleSet)
                }
            }
        }
        .font(.system(size: 12))
    }
}

private struct DriverFinishSettings: View {
    @Environment(AppModel.self) private var model
    let queue: DriverQueue

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 5) {
            if queue.supports("XRGlossLevel", "Enhanced") {
                Toggle("Enhanced gloss", isOn: $model.enhancedGloss)
            }
            if queue.supports("XRSkipBlankPages", "True") {
                Toggle("Skip blank pages", isOn: $model.skipBlankPages)
            }
            if queue.supports("MirrorPrint", "True") {
                Toggle("Mirror image", isOn: $model.mirror)
            }
            if queue.supports("XRBannerSheet", "AtStart") {
                Toggle("Banner sheet first", isOn: $model.bannerSheet)
                Text("Secure, delayed and folded jobs suppress banner sheets.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12))
    }
}

private struct RouteBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let driver = model.usesDriverRoute
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: driver ? "arrow.triangle.branch" : "network")
                    .font(.system(size: 10))
                Text(driver
                     ? "This job goes through the Xerox driver"
                     : "This job goes straight to the printer")
                    .font(.system(size: 11, weight: .medium))
            }
            Text(driver
                 ? "Needed for what you have chosen. Slower, and imposition is the driver's."
                 : "Faster, and checked against the printer before anything is sent.")
                .font(.system(size: 10)).foregroundStyle(.secondary)

            if !model.driverMismatches.isEmpty {
                Text("This queue does not offer: \(model.driverMismatches.joined(separator: ", "))")
                    .font(.system(size: 10)).foregroundStyle(.orange)
            }
        }
        .padding(.top, 4)
    }
}

/// Covers on their own stock.
///
/// Front and back share one override because that is all the device accepts —
/// two were measured as rejected — so they necessarily use the same paper. The
/// interface says so rather than letting it be discovered.
private struct CoversCard: View {
    @Environment(AppModel.self) private var model

    @State private var isExpanded = false

    var body: some View {
        @Bindable var model = model
        CollapsibleCard(
            title: "Covers",
            summary: model.coversSummary,
            isActive: model.coversAreActive,
            isExpanded: $isExpanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Toggle("Front", isOn: $model.coverFront).font(.system(size: 12))
                Toggle("Back", isOn: $model.coverBack).font(.system(size: 12))
            }
            if model.coverFront || model.coverBack {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        SettingLabel("From")
                        Picker("", selection: $model.coverTray) {
                            Text("Same tray as the body").tag(String?.none)
                            ForEach(model.selectableTrays, id: \.source) { tray in
                                Text("\(tray.source) — \(tray.describesPaper)")
                                    .tag(String?.some(tray.source))
                            }
                        }
                        .labelsHidden().frame(width: 240)
                    }
                    GridRow {
                        SettingLabel("Stock")
                        Picker("", selection: $model.coverMediaType) {
                            Text("Whatever is loaded").tag(String?.none)
                            ForEach(model.coverMediaTypes, id: \.self) { type in
                                Text(mediaTypeLabel(type)).tag(String?.some(type))
                            }
                        }
                        .labelsHidden().frame(width: 240)
                    }
                }
                .font(.system(size: 12))

                if model.driverQueue != nil {
                    Toggle("Blank insert (nothing printed on covers)", isOn: $model.blankCovers)
                        .font(.system(size: 12))
                    if model.blankCovers && model.coverTray == nil {
                        Text("Choose a cover tray for blank inserts through the driver.")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }

                if model.coverFront && model.coverBack {
                    Text("Both covers use the same paper — this printer accepts only one "
                         + "per-page media rule, so front and back cannot differ.")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
            }
            }
        }
    }
}

/// "stationery-heavyweight" is what the wire says; "Heavyweight" is what a
/// person says.
private func mediaTypeLabel(_ raw: String) -> String {
    switch raw {
    case "stationery":                    return "Plain"
    case "stationery-heavyweight":        return "Heavyweight"
    case "stationery-coated":             return "Coated"
    case "stationery-heavyweight-coated": return "Heavyweight coated"
    case "cardstock":                     return "Cardstock"
    case "transparency":                  return "Transparency"
    default:
        return raw.replacingOccurrences(of: "-", with: " ").capitalized
    }
}

private struct SettingLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).gridColumnAlignment(.trailing).foregroundStyle(.secondary)
    }
}

/// Warns where the choice is made, not only in the pre-flight below it. On this
/// machine all three colour drums read 0%, so choosing colour has a real and
/// expensive consequence.
private struct ColourPicker: View {
    @Binding var selection: ColourChoice
    var degradedParts: [String] = []

    private var shouldWarn: Bool {
        selection == .colour && !degradedParts.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("", selection: $selection) {
                Text("Black & white").tag(ColourChoice.monochrome)
                Text("Colour").tag(ColourChoice.colour)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 240)

            if shouldWarn {
                Label("\(degradedParts.joined(separator: ", ")) exhausted — colour will look wrong",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 240, alignment: .leading)
            }
        }
        .animation(.easeOut(duration: 0.15), value: shouldWarn)
    }
}

/// The preview is opt-in and regenerates when the settings it depends on
/// change, rather than re-rendering on every keystroke.
private struct PreviewToggle: View {
    let sideCount: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show me the sheets before printing", isOn: $model.showPreview)
                .font(.system(size: 12))
            if model.showPreview {
                SheetPreview(model: model.preview, totalSides: sideCount)
            }
        }
        .task(id: previewKey) { await model.refreshPreview() }
    }

    /// Everything that changes the imposed result. Binding and margins alter
    /// the geometry; copies and colour do not, so they are left out.
    private var previewKey: String {
        "\(model.showPreview)-\(model.binding)-\(model.maxSheets)-"
            + "\(model.shrinkToSafeArea)-\(model.document?.url.path ?? "")"
    }
}

private struct BookletPreflight: View {
    let job: BookletJob

    var body: some View {
        Card("What will happen") {
            // The sentence this whole app exists to make true: nobody had to
            // say "A3".
            Text(job.summary).font(.system(size: 13))
            HStack(spacing: 18) {
                Fact("Page", job.finishedPaper.name)
                Fact("Paper", job.sheet.name)
                Fact("Tray", job.tray.source.replacingOccurrences(of: "tray-", with: "Tray "))
                Fact("Sheets", "\(job.totalSheets)")
                Fact("Booklets", "\(job.bookletCount)")
            }
            .padding(.top, 2)

            if !job.findings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(job.findings) { FindingRow(finding: $0) }
                }
                .padding(.top, 6)
            }
        }
    }
}

private struct DocumentPreflight: View {
    let job: PlainJob

    var body: some View {
        Card("What will happen") {
            HStack(spacing: 18) {
                Fact("Paper", job.paper?.name ?? "chosen by printer")
                Fact("Sheets", "\(job.estimatedSheets)")
            }
            if !job.findings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(job.findings) { FindingRow(finding: $0) }
                }
                .padding(.top, 6)
            }
        }
    }
}

private struct PrintActionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            PhaseIndicator(phase: model.phase)
            Spacer()
            Button(action: send) {
                Text(label).frame(minWidth: 110)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canSend)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func send() {
        Task {
            if model.printMode == .booklet { await model.printBooklet() }
            else { await model.printDocument() }
        }
    }

    private var canSend: Bool {
        guard !model.phase.isBusy else { return false }
        return model.printMode == .booklet ? model.job != nil : model.plainJob != nil
    }

    private var label: String {
        guard model.printMode == .booklet else { return "Print" }
        guard let job = model.job else { return "Print booklet" }
        return job.bookletCount > 1 ? "Print \(job.bookletCount) booklets" : "Print booklet"
    }
}

struct PhaseIndicator: View {
    let phase: AppModel.Phase

    var body: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .imposing:
            Busy(text: "Arranging pages…")
        case .printing(let n, let total):
            Busy(text: total == 1 ? "Sending…" : "Sending booklet \(n) of \(total)…")
        case .finished(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.system(size: 12)).foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(.orange)
        }
    }

    private struct Busy: View {
        let text: String
        var body: some View {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(text).font(.system(size: 12))
            }
        }
    }
}

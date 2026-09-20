import SwiftUI
import AppKit
import PDFKit
import Imposition
import PDFWriter
import JobBuilder

/// Renders the sheets that will actually be printed.
///
/// Deliberately the real imposed PDF rather than a drawing of one: a schematic
/// that is generated separately can agree with itself while disagreeing with
/// the output, which would hide exactly the rotation and page-order mistakes a
/// preview exists to catch.
/// One rendered sheet side. Image and caption travel together with a stable
/// identity, rather than as parallel arrays indexed in a ForEach.
struct PreviewSheet: Identifiable {
    let id: String
    let image: NSImage
    let caption: String
}

@MainActor
@Observable
final class SheetPreviewModel {
    private(set) var sheets: [PreviewSheet] = []
    private(set) var isRendering = false
    private(set) var error: String?

    /// Only the first couple of sheets are rendered: enough to confirm the
    /// arrangement, cheap enough to redo whenever a setting changes.
    private let maximumSides = 4

    func render(job: BookletJob, source: URL) async {
        guard job.plan.mode == .imposed, !job.plan.sides.isEmpty else {
            sheets = []; return
        }
        isRendering = true
        defer { isRendering = false }

        var slice = job.plan
        let sides = Array(job.plan.sides.prefix(maximumSides))
        slice.sides = sides

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-\(UUID().uuidString.prefix(8))")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }

            let url = directory.appendingPathComponent("preview.pdf")
            _ = try await ImposedPDFRenderer().render(plan: slice, source: source, to: url)

            guard let document = PDFDocument(url: url) else {
                error = "Could not render a preview."; return
            }
            var rendered: [PreviewSheet] = []
            for index in 0 ..< min(document.pageCount, sides.count) {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .cropBox)
                let scale = 520 / max(bounds.width, bounds.height)
                let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)

                let side = sides[index]
                let face = side.side == .front ? "front" : "back"
                let pages = side.placements
                    .map { $0.sourcePage.map(String.init) ?? "blank" }
                    .joined(separator: " · ")

                rendered.append(PreviewSheet(
                    id: "\(side.signatureIndex)-\(side.sheetIndex)-\(face)",
                    image: page.thumbnail(of: size, for: .cropBox),
                    caption: "Sheet \(side.sheetIndex + 1) \(face) — \(pages)"))
            }
            sheets = rendered
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    func clear() { sheets = [] }
}

struct SheetPreview: View {
    let model: SheetPreviewModel
    let totalSides: Int

    var body: some View {
        Card("Preview") {
            if model.isRendering {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Rendering…").font(.system(size: 11))
                }
            } else if let error = model.error {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange)
            } else if model.sheets.isEmpty {
                Text("No preview available.").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(model.sheets) { sheet in
                            SheetThumbnail(image: sheet.image, caption: sheet.caption)
                        }
                    }
                    .padding(.vertical, 2)
                }
                if totalSides > model.sheets.count {
                    Text("Showing the first \(model.sheets.count) of \(totalSides) sides.")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Text("The dashed line is the fold; the marks on it are the staples.")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
    }
}

private struct SheetThumbnail: View {
    let image: NSImage
    let caption: String

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 190)
                .background(Color.white)
                .overlay { FoldAndStapleOverlay() }
                .overlay {
                    Rectangle().strokeBorder(.quaternary, lineWidth: 1)
                }
                .accessibilityLabel(caption)
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

/// The fold runs across the middle of the sheet, because the imposed page box
/// is portrait with the two halves stacked along its long axis — which is the
/// axis the booklet maker creases when the sheet feeds short-edge-first.
private struct FoldAndStapleOverlay: View {
    var body: some View {
        GeometryReader { geometry in
            let midY = geometry.size.height / 2
            Path { path in
                path.move(to: CGPoint(x: 0, y: midY))
                path.addLine(to: CGPoint(x: geometry.size.width, y: midY))
            }
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            .foregroundStyle(.blue.opacity(0.65))

            ForEach([0.33, 0.67], id: \.self) { fraction in
                Rectangle()
                    .fill(.blue.opacity(0.75))
                    .frame(width: 2, height: 12)
                    .position(x: geometry.size.width * fraction, y: midY)
            }
        }
        .allowsHitTesting(false)
    }
}

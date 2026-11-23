import Foundation
import Observation
import AppKit
import ESCL
import PDFWriter
import Units

@MainActor
@Observable
final class ScanModel {
    private(set) var capabilities: ScannerCapabilities?
    private(set) var scannerState: String = "—"
    private(set) var error: String?

    var source: ScanSource = .feeder
    var colour: ScanColourMode = .colour
    var resolution: Int = 300
    var duplex = false
    var intent: ScanIntent = .document
    var brightness = 0
    var contrast = 0
    var sharpen = 0
    var fileSize: ScanFileSize = .normal
    var makeSearchable = false
    private(set) var finishedMessage: String?
    var asJPEG = false
    /// nil scans the whole area the source allows.
    var regionPaper: PaperSize?
    var openWhenDone = true
    /// Feeding single-sided originals through the duplex feeder produces a
    /// blank image per back side; dropping them halves the result.
    var removeBlankPages = false
    private(set) var blankPagesRemoved: [Int] = []

    enum Phase: Equatable {
        case idle
        case scanning(page: Int)
        case finished(files: [URL])
        case failed(String)
    }
    private(set) var phase: Phase = .idle

    private var host: String
    private var client: ESCLClient

    init(host: String) {
        self.host = host
        self.client = ESCLClient(host: host)
    }

    func reconnect(host: String) {
        self.host = host
        self.client = ESCLClient(host: host)
        capabilities = nil
    }

    func refresh() async {
        do {
            capabilities = try await client.capabilities()
            scannerState = (try? await client.status()) ?? "—"
            error = nil
            // Fall back to whichever source exists if the preferred one is absent.
            if let caps = capabilities, caps.capabilities(for: source) == nil,
               let first = caps.availableSources.first {
                source = first
            }
            if let caps = capabilities?.capabilities(for: source),
               !caps.resolutions.contains(resolution) {
                resolution = caps.resolutions.contains(300) ? 300 : (caps.resolutions.first ?? 300)
            }
        } catch {
            capabilities = nil
            self.error = "\(error)"
        }
    }

    var sourceCapabilities: ScanSourceCapabilities? {
        capabilities?.capabilities(for: source)
    }

    var canDuplex: Bool {
        source == .feeder && (capabilities?.feederSupportsDuplex ?? false)
    }

    func scan() async {
        guard let caps = capabilities else { return }
        phase = .scanning(page: 0)
        finishedMessage = nil

        var settings = ScanSettings(
            source: source,
            colourMode: colour,
            resolution: resolution,
            intent: intent,
            duplex: duplex && canDuplex,
            format: asJPEG ? "image/jpeg" : "application/pdf"
        )
        // Omit the device defaults rather than overriding its normal processing.
        func adjustment(_ value: Int, in range: ScanAdjustRange?) -> Int? {
            guard let range else { return nil }
            let clamped = min(range.max, max(range.min, value))
            let stepped = range.min + ((clamped - range.min) / range.step) * range.step
            return stepped == range.normal ? nil : stepped
        }
        settings.brightness = adjustment(brightness, in: caps.brightness)
        settings.contrast = adjustment(contrast, in: caps.contrast)
        settings.sharpen = adjustment(sharpen, in: caps.sharpen)
        if let range = caps.compressionFactor {
            settings.compressionFactor = adjustment(fileSize.compression(in: range), in: range)
        }
        if let paper = regionPaper {
            settings.region = (
                width: ScanUnits.from(paper.ippSize.xDimension.millimetres),
                height: ScanUnits.from(paper.ippSize.yDimension.millimetres))
        }

        do {
            var documents = try await client.scan(settings, version: caps.version) { page in
                Task { @MainActor in self.phase = .scanning(page: page) }
            }
            blankPagesRemoved = []
            if removeBlankPages && !asJPEG {
                documents = documents.map { document in
                    let result = BlankPageFilter.removingBlankPages(fromPDF: document.data)
                    blankPagesRemoved.append(contentsOf: result.removedPages)
                    return ScannedDocument(
                        data: result.data, format: document.format, index: document.index)
                }
            }
            if makeSearchable && !asJPEG {
                for index in documents.indices {
                    do {
                        let original = documents[index]
                        let searchable = try await SearchablePDF.make(from: original.data)
                        documents[index] = ScannedDocument(
                            data: searchable, format: original.format, index: original.index)
                    } catch {
                        finishedMessage = "Saved the scan, but OCR failed: \(error). The original PDF was kept."
                    }
                }
                if finishedMessage == nil { finishedMessage = "Text made searchable on this Mac." }
            }
            let urls = try write(documents)
            phase = .finished(files: urls)
            if openWhenDone, let first = urls.first {
                NSWorkspace.shared.open(first)
            }
        } catch {
            phase = .failed("\(error)")
        }
    }

    /// Scans land in the user's Downloads folder, named by date, because a scan
    /// the app cannot find again is not much use.
    private func write(_ documents: [ScannedDocument]) throws -> [URL] {
        let folder = FileManager.default
            .urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = formatter.string(from: Date())
        let ext = asJPEG ? "jpg" : "pdf"

        var urls: [URL] = []
        if documents.count == 1 {
            let url = folder.appendingPathComponent("Scan \(stamp).\(ext)")
            try documents[0].data.write(to: url)
            urls.append(url)
        } else {
            for doc in documents {
                let url = folder.appendingPathComponent(
                    String(format: "Scan %@ page %03d.%@", stamp, doc.index + 1, ext))
                try doc.data.write(to: url)
                urls.append(url)
            }
        }
        return urls
    }
}

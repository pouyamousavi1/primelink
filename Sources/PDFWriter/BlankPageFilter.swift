import Foundation
import CoreGraphics
import PDFKit
import ImageIO

/// Drops blank sides from a scan.
///
/// Feeding single-sided originals through a duplex feeder produces a blank
/// image for every back side, which doubles the page count of the result for no
/// benefit. Detection works on ink coverage rather than average brightness,
/// because a scanned blank page is never pure white: it carries paper texture,
/// sensor noise and usually a dark band at one edge where the lid or feeder
/// guide ends. Those artefacts sit at the margins, so the outer border is
/// ignored, and a page counts as blank only when almost no pixel anywhere in
/// the remaining area is meaningfully darker than the paper.
public enum BlankPageFilter {

    public struct Result: Sendable {
        public var data: Data
        /// 1-based page numbers that were dropped.
        public var removedPages: [Int]
        public var keptPages: Int
    }

    /// Fraction of pixels that must carry ink for a page to be kept.
    ///
    /// Chosen from measurements rather than intuition. A real blank page
    /// scanned from this machine's glass measures 0.0009% coverage; a page of
    /// ordinary text measures 4–5%. Two hundredths of a percent sits two
    /// decades above the noise floor and two decades below real content, and
    /// still catches a page carrying only a short word.
    public static let defaultInkThreshold = 0.0002
    /// Proportion of each edge ignored, where scanner artefacts live.
    public static let defaultMarginFraction = 0.04

    /// Removes blank pages from a PDF, returning the rebuilt document.
    ///
    /// If every page looks blank the original is returned untouched — a scan
    /// that silently produces nothing would be worse than one with blanks in it.
    public static func removingBlankPages(
        fromPDF data: Data,
        inkThreshold: Double = defaultInkThreshold,
        marginFraction: Double = defaultMarginFraction
    ) -> Result {
        guard let document = PDFDocument(data: data), document.pageCount > 0 else {
            return Result(data: data, removedPages: [], keptPages: 0)
        }

        var blank: Set<Int> = []
        for index in 0 ..< document.pageCount {
            guard let page = document.page(at: index) else { continue }
            if isBlank(page: page, inkThreshold: inkThreshold, marginFraction: marginFraction) {
                blank.insert(index)
            }
        }

        guard !blank.isEmpty, blank.count < document.pageCount else {
            return Result(data: data, removedPages: [], keptPages: document.pageCount)
        }

        let output = PDFDocument()
        var kept = 0
        for index in 0 ..< document.pageCount where !blank.contains(index) {
            if let page = document.page(at: index) {
                output.insert(page, at: kept)
                kept += 1
            }
        }

        let rebuilt = output.dataRepresentation() ?? data
        return Result(
            data: rebuilt,
            removedPages: blank.sorted().map { $0 + 1 },
            keptPages: kept)
    }

    /// Ink coverage for every page, exposed so thresholds can be checked
    /// against real documents rather than chosen by intuition.
    public static func pageInkCoverage(
        fromPDF data: Data,
        marginFraction: Double = defaultMarginFraction
    ) -> [Double] {
        guard let document = PDFDocument(data: data) else { return [] }
        return (0 ..< document.pageCount).compactMap { index in
            document.page(at: index).map {
                coverage(page: $0, marginFraction: marginFraction)
            }
        }
    }

    /// Whether a single scanned image is blank.
    public static func isBlank(
        imageData: Data,
        inkThreshold: Double = defaultInkThreshold,
        marginFraction: Double = defaultMarginFraction
    ) -> Bool {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return false }
        return inkCoverage(of: image, marginFraction: marginFraction) < inkThreshold
    }

    // MARK: - Measurement

    private static func isBlank(
        page: PDFPage, inkThreshold: Double, marginFraction: Double
    ) -> Bool {
        coverage(page: page, marginFraction: marginFraction) < inkThreshold
    }

    private static func coverage(page: PDFPage, marginFraction: Double) -> Double {
        let bounds = page.bounds(for: .cropBox)
        guard bounds.width > 0, bounds.height > 0 else { return 1 }

        // A deliberately small raster: enough to notice a word, cheap enough to
        // run over hundreds of pages, and it blurs away isolated speckle.
        let targetWidth: CGFloat = 300
        let scale = targetWidth / bounds.width
        let width = Int(targetWidth)
        let height = max(1, Int(bounds.height * scale))

        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return 1 }

        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .cropBox, to: context)

        guard let image = context.makeImage() else { return 1 }
        return inkCoverage(of: image, marginFraction: marginFraction)
    }

    /// Fraction of pixels darker than the paper, ignoring the outer border.
    private static func inkCoverage(of image: CGImage, marginFraction: Double) -> Double {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return 1 }

        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return 1 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let insetX = Int(Double(width) * marginFraction)
        let insetY = Int(Double(height) * marginFraction)
        let xs = insetX ..< max(insetX + 1, width - insetX)
        let ys = insetY ..< max(insetY + 1, height - insetY)

        // Paper brightness is taken from the page itself rather than assumed to
        // be 255, so a grey or off-white original is not read as covered in ink.
        var histogram = [Int](repeating: 0, count: 256)
        for y in ys {
            let row = y * width
            for x in xs { histogram[Int(pixels[row + x])] += 1 }
        }
        let total = xs.count * ys.count
        guard total > 0 else { return 1 }

        var running = 0
        var paper = 255
        for level in stride(from: 255, through: 0, by: -1) {
            running += histogram[level]
            if running >= total / 10 { paper = level; break }   // the 90th percentile
        }
        // Anything appreciably darker than the paper counts as ink.
        let inkCutoff = max(0, paper - 45)

        var dark = 0
        for level in 0 ..< inkCutoff { dark += histogram[level] }
        return Double(dark) / Double(total)
    }
}

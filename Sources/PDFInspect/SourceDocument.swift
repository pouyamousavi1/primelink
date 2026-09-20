import Foundation
import PDFKit
import CoreGraphics
import Units

public enum DocumentIssue: Hashable, Sendable {
    case cannotOpen
    case noPages
    case encryptedAndPrintingDisallowed
    case encryptedNeedsPassword
    case mixedPageSizes(distinct: Int, modal: PointSize, oddPages: [Int])
    case landscapePages([Int])
    case hasAnnotations(pageCount: Int)
    case unrecognisedPageSize(PointSize)
    case rotatedPages([Int])

    public var isBlocking: Bool {
        switch self {
        case .cannotOpen, .noPages, .encryptedAndPrintingDisallowed, .encryptedNeedsPassword:
            return true
        default:
            return false
        }
    }

    public var message: String {
        switch self {
        case .cannotOpen:
            return "This file could not be opened as a PDF."
        case .noPages:
            return "This PDF has no pages."
        case .encryptedAndPrintingDisallowed:
            return "This PDF is protected and its owner has disallowed printing."
        case .encryptedNeedsPassword:
            return "This PDF needs a password before it can be opened."
        case .mixedPageSizes(let distinct, let modal, let odd):
            let w = Int(modal.width.millimetres.value.rounded())
            let h = Int(modal.height.millimetres.value.rounded())
            let list = odd.prefix(8).map(String.init).joined(separator: ", ")
            let more = odd.count > 8 ? " and \(odd.count - 8) more" : ""
            return "This PDF mixes \(distinct) page sizes. Most pages are \(w) x \(h) mm; "
                + "page\(odd.count == 1 ? "" : "s") \(list)\(more) differ."
        case .landscapePages(let pages):
            return "\(pages.count) page\(pages.count == 1 ? " is" : "s are") landscape. "
                + "Two landscape pages side by side do not make a standard sheet, and the "
                + "booklet maker can only fold across the direction of travel."
        case .hasAnnotations(let count):
            return "\(count) page\(count == 1 ? " carries" : "s carry") annotations or form fields."
        case .unrecognisedPageSize(let size):
            let w = Int(size.width.millimetres.value.rounded())
            let h = Int(size.height.millimetres.value.rounded())
            return "The page size \(w) x \(h) mm is not one I recognise."
        case .rotatedPages(let pages):
            return "\(pages.count) page\(pages.count == 1 ? " has" : "s have") a rotation flag, "
                + "which has been taken into account."
        }
    }

    public var remedy: String? {
        switch self {
        case .mixedPageSizes:
            return "Each page is fitted to the booklet page individually, so nothing is cropped."
        case .landscapePages:
            return "Rotate them to portrait, or print this one without folding."
        case .hasAnnotations:
            return "They will be rendered into the booklet, not dropped."
        case .encryptedAndPrintingDisallowed:
            return "Export an unprotected copy first."
        default:
            return nil
        }
    }
}

/// What a source PDF actually contains, as opposed to what it is assumed to.
public struct SourceDocument: Sendable {
    public var url: URL
    public var pageCount: Int
    /// Every page's box, in document order, with any `/Rotate` already applied.
    ///
    /// Kept per page rather than collapsed to the modal size because imposition
    /// needs to fit each page individually: a document that mixes sizes must
    /// have each page scaled on its own terms, and scaling to a chosen finished
    /// size is the same operation.
    public var pageBoxes: [PointSize]
    /// The most common page box, which the booklet is built around.
    public var modalPageBox: PointSize
    public var paper: PaperSize?
    /// Distinct page sizes and how many pages have each.
    public var sizeCounts: [PointSize: Int]
    public var landscapePages: [Int]
    public var rotatedPages: [Int]
    public var annotatedPageCount: Int
    public var isEncrypted: Bool
    public var allowsPrinting: Bool
    public var issues: [DocumentIssue]

    public var hasMixedSizes: Bool { sizeCounts.count > 1 }
    public var isUsable: Bool { !issues.contains(where: \.isBlocking) }
}

public enum PDFInspector {

    /// Reads a PDF's structure without rendering it.
    ///
    /// Page geometry comes from the crop box, not the media box: press-ready
    /// PDFs carry bleed and crop marks in the media box, and imposing on that
    /// would put the crop marks inside the finished booklet. The `/Rotate` flag
    /// is applied too, since a 595x842 page rotated 90 degrees is landscape and
    /// reading the box alone would misjudge both its size and its orientation.
    public static func inspect(_ url: URL, password: String? = nil) -> SourceDocument {
        let empty = PointSize(width: 0, height: 0)

        guard let document = PDFDocument(url: url) else {
            return SourceDocument(
                url: url, pageCount: 0, pageBoxes: [], modalPageBox: empty, paper: nil,
                sizeCounts: [:], landscapePages: [], rotatedPages: [],
                annotatedPageCount: 0, isEncrypted: false, allowsPrinting: false,
                issues: [.cannotOpen])
        }

        var issues: [DocumentIssue] = []

        if document.isEncrypted && document.isLocked {
            if let password, document.unlock(withPassword: password) {
                // unlocked, carry on
            } else {
                return SourceDocument(
                    url: url, pageCount: 0, pageBoxes: [], modalPageBox: empty, paper: nil,
                    sizeCounts: [:], landscapePages: [], rotatedPages: [],
                    annotatedPageCount: 0, isEncrypted: true, allowsPrinting: false,
                    issues: [.encryptedNeedsPassword])
            }
        }
        if document.isEncrypted && !document.allowsPrinting {
            issues.append(.encryptedAndPrintingDisallowed)
        }

        let count = document.pageCount
        guard count > 0 else {
            return SourceDocument(
                url: url, pageCount: 0, pageBoxes: [], modalPageBox: empty, paper: nil,
                sizeCounts: [:], landscapePages: [], rotatedPages: [],
                annotatedPageCount: 0, isEncrypted: document.isEncrypted,
                allowsPrinting: document.allowsPrinting, issues: issues + [.noPages])
        }

        var boxes: [PointSize] = []
        var sizeCounts: [PointSize: Int] = [:]
        var landscape: [Int] = []
        var rotated: [Int] = []
        var annotated = 0

        for index in 0 ..< count {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .cropBox)
            var size = PointSize(width: bounds.width, height: bounds.height)

            // A quarter-turn rotation swaps the effective dimensions.
            let rotation = ((page.rotation % 360) + 360) % 360
            if rotation == 90 || rotation == 270 {
                size = size.transposed
                rotated.append(index + 1)
            }

            boxes.append(size)
            sizeCounts[size, default: 0] += 1
            if size.isLandscape { landscape.append(index + 1) }
            if !page.annotations.isEmpty { annotated += 1 }
        }

        let modal = sizeCounts.max { a, b in
            a.value == b.value ? a.key.height < b.key.height : a.value < b.value
        }?.key ?? empty

        if sizeCounts.count > 1 {
            let odd = boxes.enumerated().filter { $0.element != modal }.map { $0.offset + 1 }
            issues.append(.mixedPageSizes(distinct: sizeCounts.count, modal: modal, oddPages: odd))
        }
        if !landscape.isEmpty { issues.append(.landscapePages(landscape)) }
        if !rotated.isEmpty { issues.append(.rotatedPages(rotated)) }
        if annotated > 0 { issues.append(.hasAnnotations(pageCount: annotated)) }

        let paper = PaperSize.classify(modal)
        if paper == nil { issues.append(.unrecognisedPageSize(modal)) }

        return SourceDocument(
            url: url, pageCount: count, pageBoxes: boxes, modalPageBox: modal, paper: paper,
            sizeCounts: sizeCounts, landscapePages: landscape, rotatedPages: rotated,
            annotatedPageCount: annotated, isEncrypted: document.isEncrypted,
            allowsPrinting: document.allowsPrinting, issues: issues)
    }
}

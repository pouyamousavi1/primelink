import Foundation
import Units

/// Several source pages arranged on one printed side.
///
/// Done here rather than asked of the printer: this device reports
/// `number-up-supported = 1` and refuses anything above it, so the only way to
/// get pages-per-sheet is to lay them out before sending.
public enum NUpImposer {

    /// The counts the User Guide lists for this machine (p.52).
    public static let supportedCounts = [1, 2, 4, 6, 9, 16]

    /// Reading order within the grid.
    public enum Order: String, Hashable, Sendable, Codable {
        /// Left to right, then down — how most documents read.
        case acrossThenDown
        /// Top to bottom, then across.
        case downThenAcross
    }

    public struct Options: Hashable, Sendable {
        public var perSheet: Int
        public var order: Order
        /// Space between cells, and around the outside.
        public var spacing: Points
        /// Draw a hairline around each cell, as the vendor driver can.
        public var drawBorders: Bool

        public init(
            perSheet: Int = 2,
            order: Order = .acrossThenDown,
            spacing: Points = Points(8),
            drawBorders: Bool = false
        ) {
            self.perSheet = perSheet
            self.order = order
            self.spacing = spacing
            self.drawBorders = drawBorders
        }
    }

    /// One printed side of an N-up job.
    public struct Page: Hashable, Sendable {
        public var placements: [Placement]
    }

    public struct Plan: Hashable, Sendable {
        /// The emitted page box — the sheet, in the orientation that suits the grid.
        public var pageBox: PointSize
        public var pages: [Page]
        public var perSheet: Int
        public var grid: (columns: Int, rows: Int)

        public static func == (a: Plan, b: Plan) -> Bool {
            a.pageBox == b.pageBox && a.pages == b.pages && a.perSheet == b.perSheet
                && a.grid == b.grid
        }
        public func hash(into hasher: inout Hasher) {
            hasher.combine(pageBox); hasher.combine(pages); hasher.combine(perSheet)
        }
    }

    /// Columns and rows for a given count, chosen so the cells come out as close
    /// to square as the count allows — which is what keeps a portrait source
    /// from being shrunk more than it needs to be.
    static func grid(for count: Int) -> (columns: Int, rows: Int) {
        switch count {
        case 1:  return (1, 1)
        case 2:  return (1, 2)
        case 4:  return (2, 2)
        case 6:  return (2, 3)
        case 9:  return (3, 3)
        case 16: return (4, 4)
        default:
            let columns = max(1, Int(Double(count).squareRoot().rounded(.down)))
            let rows = Int(ceil(Double(count) / Double(columns)))
            return (columns, rows)
        }
    }

    public static func plan(
        sourcePages: [PointSize],
        sheetBox: PointSize,
        options: Options = Options()
    ) -> Plan {
        let perSheet = max(1, options.perSheet)
        var (columns, rows) = grid(for: perSheet)

        // Orient the sheet so the cells best match the source pages. Putting two
        // portrait pages on a portrait sheet would waste half the width; turning
        // the sheet landscape gives each of them nearly a full half.
        let source = sourcePages.first?.portrait ?? sheetBox.portrait
        let portrait = sheetBox.portrait
        let landscape = portrait.landscape

        func wastedArea(_ sheet: PointSize, _ cols: Int, _ rws: Int) -> Double {
            let cellW = sheet.width.value / Double(cols)
            let cellH = sheet.height.value / Double(rws)
            let scale = min(cellW / source.width.value, cellH / source.height.value)
            let used = source.width.value * scale * source.height.value * scale
            return (cellW * cellH) - used
        }

        let portraitWaste = wastedArea(portrait, columns, rows)
        let landscapeWaste = wastedArea(landscape, rows, columns)
        let sheet: PointSize
        if landscapeWaste < portraitWaste {
            sheet = landscape
            swap(&columns, &rows)
        } else {
            sheet = portrait
        }

        let gap = options.spacing.value
        let cellW = (sheet.width.value - gap * Double(columns + 1)) / Double(columns)
        let cellH = (sheet.height.value - gap * Double(rows + 1)) / Double(rows)

        var pages: [Page] = []
        var index = 0
        while index < sourcePages.count {
            var placements: [Placement] = []
            for slot in 0 ..< perSheet {
                let pageNumber = index + slot + 1
                guard pageNumber <= sourcePages.count else { break }

                let (column, row): (Int, Int)
                switch options.order {
                case .acrossThenDown:
                    column = slot % columns
                    row = slot / columns
                case .downThenAcross:
                    column = slot / rows
                    row = slot % rows
                }

                // PDF space has y increasing upward, so the first row is at the top.
                let x = gap + Double(column) * (cellW + gap)
                let y = sheet.height.value - gap - Double(row + 1) * cellH - Double(row) * gap
                let cell = Rect(x: x, y: y, width: cellW, height: cellH)

                let box = sourcePages[pageNumber - 1].portrait
                let pw = box.width.value, ph = box.height.value
                let scale = (pw > 0 && ph > 0) ? min(cellW / pw, cellH / ph) : 1.0

                let transform = Transform
                    .scale(x: scale, y: scale)
                    .then(.translation(
                        x: cell.x + (cellW - pw * scale) / 2,
                        y: cell.y + (cellH - ph * scale) / 2))

                placements.append(Placement(
                    sourcePage: pageNumber,
                    position: column < columns / 2 || columns == 1 ? .left : .right,
                    pageScale: scale,
                    cell: cell,
                    transform: transform))
            }
            pages.append(Page(placements: placements))
            index += perSheet
        }

        return Plan(pageBox: sheet, pages: pages, perSheet: perSheet,
                    grid: (columns: columns, rows: rows))
    }
}

import Foundation

// Three unit systems meet in this app and silently corrupt each other if mixed:
//   - PDF user space, in points (1/72 inch)
//   - human/manual measurements, in millimetres
//   - IPP media dimensions, in hundredths of a millimetre (29700 == 297.00 mm)
// Each gets its own type so a 72/25.4 or 100x slip is a compile error, not a
// misfolded A3 sheet.

/// A length in PostScript/PDF points (1/72 inch). The unit of PDF user space.
public struct Points: Hashable, Comparable, Sendable, Codable {
    public var value: Double
    public init(_ value: Double) { self.value = value }

    public static func < (a: Points, b: Points) -> Bool { a.value < b.value }
    public static func + (a: Points, b: Points) -> Points { Points(a.value + b.value) }
    public static func - (a: Points, b: Points) -> Points { Points(a.value - b.value) }
    public static func * (a: Points, s: Double) -> Points { Points(a.value * s) }
    public static func / (a: Points, s: Double) -> Points { Points(a.value / s) }
    public static prefix func - (a: Points) -> Points { Points(-a.value) }

    public static let zero = Points(0)

    public var millimetres: Millimetres { Millimetres(value / 72.0 * 25.4) }
}

/// A length in millimetres. What the manuals and the user interface speak.
public struct Millimetres: Hashable, Comparable, Sendable, Codable {
    public var value: Double
    public init(_ value: Double) { self.value = value }

    public static func < (a: Millimetres, b: Millimetres) -> Bool { a.value < b.value }
    public static func + (a: Millimetres, b: Millimetres) -> Millimetres { Millimetres(a.value + b.value) }
    public static func - (a: Millimetres, b: Millimetres) -> Millimetres { Millimetres(a.value - b.value) }
    public static func * (a: Millimetres, s: Double) -> Millimetres { Millimetres(a.value * s) }
    public static func / (a: Millimetres, s: Double) -> Millimetres { Millimetres(a.value / s) }

    public static let zero = Millimetres(0)

    public var points: Points { Points(value / 25.4 * 72.0) }

    /// Rounds to the nearest hundredth of a millimetre, as IPP requires integers.
    public var ippLength: IPPLength { IPPLength(Int((value * 100).rounded())) }
}

/// A length in hundredths of a millimetre — the integer unit IPP uses for
/// `media-size`, `media-*-margin` and friends.
public struct IPPLength: Hashable, Comparable, Sendable, Codable {
    public var value: Int
    public init(_ value: Int) { self.value = value }

    public static func < (a: IPPLength, b: IPPLength) -> Bool { a.value < b.value }
    public static func + (a: IPPLength, b: IPPLength) -> IPPLength { IPPLength(a.value + b.value) }
    public static func - (a: IPPLength, b: IPPLength) -> IPPLength { IPPLength(a.value - b.value) }

    public static let zero = IPPLength(0)

    public var millimetres: Millimetres { Millimetres(Double(value) / 100.0) }
    public var points: Points { millimetres.points }
}

/// A width/height pair in points, as PDF page boxes are expressed.
public struct PointSize: Hashable, Sendable, Codable {
    public var width: Points
    public var height: Points
    public init(width: Points, height: Points) { self.width = width; self.height = height }
    public init(width: Double, height: Double) {
        self.init(width: Points(width), height: Points(height))
    }

    public var isLandscape: Bool { width > height }
    public var isPortrait: Bool { height > width }

    /// The same size with the long side vertical.
    public var portrait: PointSize {
        isLandscape ? PointSize(width: height, height: width) : self
    }
    /// The same size with the long side horizontal.
    public var landscape: PointSize {
        isPortrait ? PointSize(width: height, height: width) : self
    }
    /// Swaps width and height.
    public var transposed: PointSize { PointSize(width: height, height: width) }
}

/// A width/height pair in IPP hundredths-of-a-millimetre. IPP always states
/// media sizes in portrait orientation: x-dimension is the narrow one.
public struct IPPMediaSize: Hashable, Sendable, Codable {
    public var xDimension: IPPLength
    public var yDimension: IPPLength
    public init(xDimension: IPPLength, yDimension: IPPLength) {
        self.xDimension = xDimension
        self.yDimension = yDimension
    }
    public init(x: Int, y: Int) {
        self.init(xDimension: IPPLength(x), yDimension: IPPLength(y))
    }

    public var pointSize: PointSize {
        PointSize(width: xDimension.points, height: yDimension.points)
    }
}

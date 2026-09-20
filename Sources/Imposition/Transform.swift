import Foundation
import Units

/// A 2-D affine transform in the PDF convention:
///
///     x' = a·x + c·y + tx
///     y' = b·x + d·y + ty
///
/// Defined here rather than reusing `CGAffineTransform` so this module stays
/// free of CoreGraphics and remains pure, deterministic and testable without a
/// graphics context. `PDFWriter` converts at the boundary.
public struct Transform: Hashable, Sendable {
    public var a, b, c, d, tx, ty: Double

    public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty
    }

    public static let identity = Transform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func translation(x: Double, y: Double) -> Transform {
        Transform(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y)
    }

    public static func scale(x: Double, y: Double) -> Transform {
        Transform(a: x, b: 0, c: 0, d: y, tx: 0, ty: 0)
    }

    /// Rotation by a quarter turn. Only the four right angles are needed, and
    /// using exact integers avoids the 6.1e-17 dust that `cos(.pi/2)` leaves.
    public static func rotation(quarterTurns n: Int) -> Transform {
        switch ((n % 4) + 4) % 4 {
        case 1:  return Transform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)   // +90 CCW
        case 2:  return Transform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)  // 180
        case 3:  return Transform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)   // -90 CW
        default: return .identity
        }
    }

    /// `self` then `other` — i.e. `other · self` in matrix terms. Reads in the
    /// order operations are applied, which is how the imposer composes them.
    public func then(_ other: Transform) -> Transform {
        Transform(
            a:  a * other.a + b * other.c,
            b:  a * other.b + b * other.d,
            c:  c * other.a + d * other.c,
            d:  c * other.b + d * other.d,
            tx: tx * other.a + ty * other.c + other.tx,
            ty: tx * other.b + ty * other.d + other.ty
        )
    }

    public func apply(x: Double, y: Double) -> (x: Double, y: Double) {
        (a * x + c * y + tx, b * x + d * y + ty)
    }
}

/// An axis-aligned rectangle in points.
public struct Rect: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func insetBy(dx: Double, dy: Double) -> Rect {
        Rect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }
}

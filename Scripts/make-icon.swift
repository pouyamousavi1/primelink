// Generates Resources/icon-source.pdf — an open booklet seen from above, with a
// visible spine fold. Vector, so `sips` can rasterise it crisply at every size
// the iconset needs. Run: swift Scripts/make-icon.swift
import Foundation
import CoreGraphics
import AppKit

let side: CGFloat = 1024
var box = CGRect(x: 0, y: 0, width: side, height: side)
let url = URL(fileURLWithPath: "Resources/icon-source.pdf")
guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { exit(1) }
ctx.beginPDFPage(nil)

// Rounded square backdrop.
let inset: CGFloat = side * 0.09
let plate = CGRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
let radius = side * 0.20
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: plate, cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()
let colours = [
    CGColor(red: 0.16, green: 0.40, blue: 0.86, alpha: 1),
    CGColor(red: 0.10, green: 0.24, blue: 0.62, alpha: 1),
]
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colours as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient,
                       start: CGPoint(x: plate.minX, y: plate.maxY),
                       end: CGPoint(x: plate.maxX, y: plate.minY),
                       options: [])
ctx.restoreGState()

// The booklet: two leaves meeting at a fold, drawn slightly open.
let cx = side / 2
let top = side * 0.70
let bottom = side * 0.32
let outer = side * 0.30
let lift = side * 0.045

ctx.setFillColor(CGColor(gray: 1, alpha: 1))
// Left leaf.
ctx.move(to: CGPoint(x: cx, y: top))
ctx.addLine(to: CGPoint(x: cx - outer, y: top - lift))
ctx.addLine(to: CGPoint(x: cx - outer, y: bottom - lift))
ctx.addLine(to: CGPoint(x: cx, y: bottom))
ctx.closePath()
ctx.fillPath()
// Right leaf, a shade darker so the fold reads.
ctx.setFillColor(CGColor(gray: 0.87, alpha: 1))
ctx.move(to: CGPoint(x: cx, y: top))
ctx.addLine(to: CGPoint(x: cx + outer, y: top - lift))
ctx.addLine(to: CGPoint(x: cx + outer, y: bottom - lift))
ctx.addLine(to: CGPoint(x: cx, y: bottom))
ctx.closePath()
ctx.fillPath()

// The spine.
ctx.setStrokeColor(CGColor(red: 0.10, green: 0.24, blue: 0.62, alpha: 1))
ctx.setLineWidth(side * 0.012)
ctx.move(to: CGPoint(x: cx, y: top))
ctx.addLine(to: CGPoint(x: cx, y: bottom))
ctx.strokePath()

// Saddle staples on the spine.
ctx.setLineWidth(side * 0.022)
ctx.setLineCap(.round)
for t in [0.32, 0.68] {
    let y = bottom + (top - bottom) * t
    ctx.move(to: CGPoint(x: cx, y: y - side * 0.035))
    ctx.addLine(to: CGPoint(x: cx, y: y + side * 0.035))
}
ctx.strokePath()

// Text lines on each leaf.
ctx.setStrokeColor(CGColor(gray: 0.72, alpha: 1))
ctx.setLineWidth(side * 0.008)
for i in 0 ..< 5 {
    let y = top - lift - side * 0.055 - CGFloat(i) * side * 0.048
    ctx.move(to: CGPoint(x: cx - outer + side * 0.035, y: y))
    ctx.addLine(to: CGPoint(x: cx - side * 0.035, y: y + lift * 0.5))
    ctx.move(to: CGPoint(x: cx + side * 0.035, y: y + lift * 0.5))
    ctx.addLine(to: CGPoint(x: cx + outer - side * 0.035, y: y))
}
ctx.strokePath()

ctx.endPDFPage()
ctx.closePDF()
print("wrote Resources/icon-source.pdf")

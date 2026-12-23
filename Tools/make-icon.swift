// Draws the placeholder Hexjot app icon: a paper-white rounded hexagon with three jotted lines on an ink background.
// Usage: swift Tools/make-icon.swift <output.png>
// The App Store rejects icons with alpha, so the 1024 × 1024 canvas is fully opaque.
import AppKit

let size = 1024.0
let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"

guard let cg = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Could not make a bitmap") }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)

// Ink background, slightly lighter at the top.
let background = NSGradient(
    starting: NSColor(srgbRed: 0.20, green: 0.20, blue: 0.22, alpha: 1),
    ending: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1))!
background.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: -90)

// A pointy-top hexagon with softened corners.
let center = CGPoint(x: size / 2, y: size / 2)
let radius = 330.0
let corner = 60.0
let vertices = (0..<6).map { index -> CGPoint in
    let angle = Double.pi / 2 + Double(index) * Double.pi / 3
    return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
}
let hexagon = CGMutablePath()
for index in 0..<6 {
    let current = vertices[index]
    let next = vertices[(index + 1) % 6]
    let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
    if index == 0 {
        let previous = vertices[5]
        hexagon.move(to: CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2))
    }
    hexagon.addArc(tangent1End: current, tangent2End: mid, radius: corner)
    hexagon.addLine(to: mid)
}
hexagon.closeSubpath()

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor.black.withAlphaComponent(0.45).cgColor)
cg.addPath(hexagon)
cg.setFillColor(NSColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1).cgColor)
cg.fillPath()
cg.restoreGState()

// Three jotted lines, the last one short, like a note in progress.
let ink = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1).cgColor
cg.setStrokeColor(ink)
cg.setLineWidth(38)
cg.setLineCap(.round)
let left = center.x - 150
for (offset, length) in [(95.0, 300.0), (0.0, 300.0), (-95.0, 170.0)] {
    cg.move(to: CGPoint(x: left, y: center.y + offset))
    cg.addLine(to: CGPoint(x: left + length, y: center.y + offset))
}
cg.strokePath()

// The amber caret at the end of the short line.
cg.setStrokeColor(NSColor(srgbRed: 0.98, green: 0.66, blue: 0.15, alpha: 1).cgColor)
cg.move(to: CGPoint(x: left + 235, y: center.y - 95 - 30))
cg.addLine(to: CGPoint(x: left + 235, y: center.y - 95 + 30))
cg.strokePath()

NSGraphicsContext.restoreGraphicsState()

guard let image = cg.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
else { fatalError("Could not encode PNG") }
try png.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")

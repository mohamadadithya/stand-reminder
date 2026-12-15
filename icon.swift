// Renders the 1024 px app icon: a figure walking away from a chair.
// Usage: swift icon.swift <output.png>
import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

// macOS icon grid: 824 px body inset 100 px, with a soft drop shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let tile = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowBlurRadius = 28
shadow.set()
NSColor(red: 1, green: 0.35, blue: 0.12, alpha: 1).setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(starting: NSColor(red: 1, green: 0.62, blue: 0.27, alpha: 1),
           ending: NSColor(red: 0.93, green: 0.26, blue: 0.1, alpha: 1))!.draw(in: body, angle: -70)

// One path per call, so overlapping translucent lines do not double up.
func stroke(_ lines: [[NSPoint]], width: CGFloat, color: NSColor) {
    let path = NSBezierPath()
    for points in lines {
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
    }
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
}

// Ground shadow under the walker.
NSColor.black.withAlphaComponent(0.12).setFill()
NSBezierPath(ovalIn: NSRect(x: 440, y: 190, width: 300, height: 44)).fill()

// The chair left behind.
let chair = NSColor.white.withAlphaComponent(0.4)
stroke([[NSPoint(x: 250, y: 650), NSPoint(x: 250, y: 420), NSPoint(x: 400, y: 420), NSPoint(x: 400, y: 240)],
        [NSPoint(x: 250, y: 420), NSPoint(x: 250, y: 240)]], width: 40, color: chair)

// The walker.
let white = NSColor.white
let shoulder = NSPoint(x: 592, y: 590)
let hip = NSPoint(x: 548, y: 440)
stroke([[shoulder, NSPoint(x: 522, y: 510), NSPoint(x: 470, y: 448)],
        [hip, NSPoint(x: 500, y: 330), NSPoint(x: 445, y: 235)],
        [NSPoint(x: 606, y: 645), hip],
        [hip, NSPoint(x: 635, y: 335), NSPoint(x: 700, y: 225)],
        [shoulder, NSPoint(x: 660, y: 522), NSPoint(x: 725, y: 478)]], width: 58, color: white)
white.setFill()
NSBezierPath(ovalIn: NSRect(x: 560, y: 668, width: 124, height: 124)).fill()
NSGraphicsContext.restoreGraphicsState()

let output = CommandLine.arguments.dropFirst().first ?? "icon.png"
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))

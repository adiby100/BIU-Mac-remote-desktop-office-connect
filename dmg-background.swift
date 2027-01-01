import AppKit
// Draws the disk image window background: swift dmg-background.swift <output.tiff>
let size = NSSize(width: 600, height: 380)
var reps: [NSBitmapImageRep] = []
for scale in [1, 2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600 * scale, pixelsHigh: 380 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.97, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    let center = NSMutableParagraphStyle(); center.alignment = .center
    ("Drag the app into Applications" as NSString).draw(
        in: NSRect(x: 0, y: 310, width: 600, height: 30),
        withAttributes: [.font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor(white: 0.15, alpha: 1), .paragraphStyle: center])
    let arrow = NSBezierPath()
    arrow.lineWidth = 6; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 255, y: 205)); arrow.line(to: NSPoint(x: 345, y: 205))
    arrow.move(to: NSPoint(x: 323, y: 227)); arrow.line(to: NSPoint(x: 345, y: 205)); arrow.line(to: NSPoint(x: 323, y: 183))
    NSColor(red: 0.06, green: 0.36, blue: 0.33, alpha: 1).setStroke()
    arrow.stroke()
    reps.append(rep)
}
try! NSBitmapImageRep.representationOfImageReps(in: reps, using: .tiff, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))

import AppKit
// Draws the app icon: swift icon.swift <output.iconset>
let out = CommandLine.arguments[1]
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), r = NSRect(x: s*0.1, y: s*0.1, width: s*0.8, height: s*0.8)
    NSColor(red: 0.06, green: 0.36, blue: 0.33, alpha: 1).setFill()
    NSBezierPath(roundedRect: r, xRadius: s*0.18, yRadius: s*0.18).fill()
    let cfg = NSImage.SymbolConfiguration(pointSize: s*0.4, weight: .medium).applying(.init(paletteColors: [.white]))
    let img = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
    let k = s*0.5/max(img.size.width, img.size.height), w = img.size.width*k, h = img.size.height*k
    img.draw(in: NSRect(x: (s-w)/2, y: (s-h)/2, width: w, height: h))
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}

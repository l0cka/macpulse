import AppKit
let white = NSColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1)
let yellow = NSColor(srgbRed: 1, green: 0.80, blue: 0.16, alpha: 1)
let red = NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
func body() {
    let shape = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.3); shadow.shadowBlurRadius = 20; shadow.shadowOffset = NSSize(width: 0, height: -10); shadow.set()
    NSColor.black.setFill(); shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1), ending: NSColor(srgbRed: 0.21, green: 0.24, blue: 0.30, alpha: 1))!.draw(in: shape, angle: 90)
}
func stroke(_ p: CGPath, _ width: CGFloat, vertical: Bool, _ colors: [NSColor], _ stops: [CGFloat], _ a: CGFloat, _ b: CGFloat) {
    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    c.addPath(p.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)); c.clip()
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cgColor) as CFArray, locations: stops)!
    c.drawLinearGradient(g, start: vertical ? CGPoint(x: 0, y: a) : CGPoint(x: a, y: 0), end: vertical ? CGPoint(x: 0, y: b) : CGPoint(x: b, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}
func pulse() {
    let p = CGMutablePath()
    p.addLines(between: [(212, 470), (358, 470), (478, 752), (584, 292), (662, 470), (812, 470)].map { CGPoint(x: $0.0, y: $0.1) })
    stroke(p, 72, vertical: true, [white, white, yellow, red], [0, 0.5, 0.72, 0.95], 292, 752)
}
func image(_ w: Int, _ h: Int, _ draw: () -> Void) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGraphicsContext.current!.imageInterpolation = .high; draw()
    NSGraphicsContext.restoreGraphicsState()
    return r
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let icon = image(1024, 1024) { body(); pulse() }
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let scaled = image(pixels, pixels) {
            icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try scaled.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}

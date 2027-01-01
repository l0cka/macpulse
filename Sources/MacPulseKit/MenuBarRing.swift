import AppKit

public final class MenuBarRing: NSView {
    public static let diameter: CGFloat = 20
    private static let lineWidth: CGFloat = 2
    private let ring = CALayer()

    public var reading = MenuBarReading() {
        didSet { if reading != oldValue { render() } }
    }

    public init() {
        super.init(frame: .zero)
        wantsLayer = true
        ring.contentsGravity = .center
        layer?.addSublayer(ring)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func layout() {
        super.layout()
        render()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        render()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        render()
    }

    private func render() {
        let scale = max(2, window?.backingScaleFactor ?? 2)
        var image: CGImage?
        effectiveAppearance.performAsCurrentDrawingAppearance { image = Self.image(of: reading, scale: scale) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.contentsScale = scale
        ring.frame = bounds
        ring.contents = image
        CATransaction.commit()
    }

    static func image(of reading: MenuBarReading, scale: CGFloat) -> CGImage? {
        let pixels = Int(diameter * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        drawRing(reading, in: context)
        drawNumber(reading.temperature)
        return context.makeImage()
    }

    private static func drawRing(_ reading: MenuBarReading, in context: CGContext) {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let radius = (diameter - lineWidth) / 2
        let color = reading.level.color ?? .labelColor
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setStrokeColor(color.withAlphaComponent(reading.level == .normal ? 0.25 : 0.4).cgColor)
        context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        context.strokePath()
        guard let load = reading.load, load > 0 else { return }
        let fraction = CGFloat(min(load, 100)) / 100
        context.setStrokeColor(color.cgColor)
        context.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * fraction, clockwise: true)
        context.strokePath()
    }

    private static func drawNumber(_ temperature: Int?) {
        let text = temperature.map(String.init) ?? Format.missing
        let font = NSFont.monospacedDigitSystemFont(ofSize: text.count > 2 ? 7 : 9, weight: .semibold)
        let number = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let baseline = (diameter - font.capHeight) / 2
        number.draw(at: NSPoint(x: (diameter - number.size().width) / 2, y: baseline + font.descender))
    }
}

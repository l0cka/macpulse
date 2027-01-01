import AppKit

public final class MenuBarLabel: NSView {
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private let text = CALayer()
    private var title = ""
    private var level = Level.normal

    public init() {
        super.init(frame: .zero)
        wantsLayer = true
        text.contentsGravity = .center
        layer?.addSublayer(text)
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

    public func show(_ title: String, level: Level) -> CGFloat {
        self.title = title
        self.level = level
        return render()
    }

    @discardableResult
    private func render() -> CGFloat {
        let scale = max(2, window?.backingScaleFactor ?? 2)
        var size = NSSize.zero
        var image: CGImage?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let string = Format.coloredTitle(title, level: level, font: font)
            size = string.size()
            size = NSSize(width: ceil(size.width), height: ceil(size.height))
            image = Self.image(of: string, size: size, scale: scale)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        text.contentsScale = scale
        text.frame = bounds
        text.contents = image
        CATransaction.commit()
        return size.width
    }

    private static func image(of string: NSAttributedString, size: NSSize, scale: CGFloat) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        string.draw(at: .zero)
        return context.makeImage()
    }
}

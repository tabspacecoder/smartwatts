import AppKit

/// Design tokens from ui_design/DESIGN.md §2 (verbatim values).
enum D {
    // Colors
    static let surface = NSColor(hex: 0x131315)
    static let previewBg = NSColor(hex: 0x0B0B0D)
    static let control = NSColor(hex: 0x202024)
    static let controlSelected = NSColor(hex: 0x3A3A40)
    static let track = NSColor(hex: 0x232327)
    static let textPrimary = NSColor(hex: 0xF5F5F7)
    static let textSecondary = NSColor(hex: 0xA1A1A8)
    static let switchOn = NSColor(hex: 0x0A84FF)
    static let statusOk = NSColor(hex: 0x30D158)
    static let statusWarn = NSColor(hex: 0xFFB020)
    static let barDim = NSColor(hex: 0x30D158, alpha: 0.42)
    static let onFill = NSColor(hex: 0x1A1A1C)
    static let thumbDark = NSColor(hex: 0x0F0F11)
    static let offStroke = NSColor(hex: 0x8E8E96)
    static let whiteRing = NSColor(white: 1, alpha: 0.14)

    static let hairline = NSColor(white: 1, alpha: 0.08)
    static let trackBorder = NSColor(white: 1, alpha: 0.12)

    // Geometry
    static let popoverWidth: CGFloat = 360
    static let padding: CGFloat = 20
    static let contentWidth: CGFloat = 320      // popoverWidth - 2 * padding
    static let sectionGap: CGFloat = 20

    // Type
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func tabularFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    // Color-mode swatch hues for the Party conic gradient
    static let partyColors: [NSColor] = [
        NSColor(hex: 0xFF3B8D), NSColor(hex: 0xFFB020), NSColor(hex: 0x34D399),
        NSColor(hex: 0x38BDF8), NSColor(hex: 0xA855F7), NSColor(hex: 0xFF3B8D),
    ]
    static let tempStops: (colors: [NSColor], locations: [CGFloat]) = (
        [NSColor(hex: 0xFF8E1C), NSColor(hex: 0xFFB36B), NSColor(hex: 0xFFD6AE),
         NSColor(hex: 0xFFEFE0), NSColor(hex: 0xF4F6FF), NSColor(hex: 0xCFE0FF)],
        [0, 0.22, 0.44, 0.66, 0.82, 1.0]
    )
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
    }
}

// MARK: - Helpers

func lightDisplayColour(_ state: LightUIState) -> NSColor {
    guard state.isOn else { return D.textSecondary }
    if state.mode == .colour {
        return NSColor(hue: CGFloat(state.hue) / 360, saturation: CGFloat(state.saturation),
                       brightness: 1, alpha: 1)
    }
    // Perceived white pulled toward cream (matches Controls preview math upstream).
    let t = Double(state.kelvin) / 100
    let r = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
    let g = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492)
    let b = t >= 66 ? 255 : (t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307)
    func mix(_ v: Double, _ cream: Double) -> Double { (min(max(v, 0), 255) / 255) * 0.3 + cream * 0.7 }
    return NSColor(calibratedRed: CGFloat(mix(r, 1)), green: CGFloat(mix(g, 1)),
                   blue: CGFloat(mix(b, 0.8)), alpha: 1)
}

/// Capsule helper for drawing.
func capsulePath(_ rect: CGRect) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
}

// MARK: - Menu bar house-plug icon (SmartWatts, non-template with status dot/badge)

enum MenuBarIcon {
    /// Draws the SmartWatts house-plug + lightning bolt glyph on a 24×24 grid.
    static func image(isOn: Bool, dotColour: NSColor?, syncing: Bool = false, size: CGFloat = 18) -> NSImage {
        let img = NSImage(size: NSSize(width: size + 2, height: size + 2), flipped: true) { rect in
            let s = min(rect.width - 2, rect.height - 2) / 24
            let ox = (rect.width - 24 * s) / 2 - 0.5 * s
            let oy = (rect.height - 24 * s) / 2
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }

            let fg = NSColor(hex: isOn ? 0xF5F5F7 : 0x8E8E96)

            // House-plug silhouette (roof + rounded body)
            let house = NSBezierPath()
            house.move(to: pt(12, 2.5))
            house.line(to: pt(20.5, 9.5))
            house.line(to: pt(18, 9.5))
            house.line(to: pt(18, 16.2))
            house.curve(to: pt(16, 18.2), controlPoint1: pt(18, 17.3), controlPoint2: pt(17.1, 18.2))
            house.line(to: pt(8, 18.2))
            house.curve(to: pt(6, 16.2), controlPoint1: pt(6.9, 18.2), controlPoint2: pt(6, 17.3))
            house.line(to: pt(6, 9.5))
            house.line(to: pt(3.5, 9.5))
            house.close()
            house.lineJoinStyle = .round
            house.lineCapStyle = .round

            // Lightning bolt inside house
            let bolt = NSBezierPath()
            bolt.move(to: pt(12.9, 7.6))
            bolt.line(to: pt(9.5, 12.6))
            bolt.line(to: pt(12.0, 12.6))
            bolt.line(to: pt(11.1, 16.4))
            bolt.line(to: pt(14.5, 11.4))
            bolt.line(to: pt(12.0, 11.4))
            bolt.close()
            bolt.lineJoinStyle = .round

            // Plug prongs (bottom)
            func drawProng(x: CGFloat) {
                let p = NSBezierPath()
                p.move(to: pt(x, 18.2))
                p.line(to: pt(x, 21.8))
                p.lineWidth = max(1.8 * s, 1.3)
                p.lineCapStyle = .round
                fg.setStroke()
                p.stroke()
            }

            if isOn {
                fg.setFill()
                house.fill()
                fg.setStroke()
                house.lineWidth = max(1.2 * s, 0.9)
                house.stroke()

                // Cut out the bolt cleanly using clear blend mode
                if let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.saveGState()
                    ctx.setBlendMode(.clear)
                    bolt.fill()
                    ctx.restoreGState()
                }
            } else {
                fg.setStroke()
                house.lineWidth = max(1.8 * s, 1.3)
                house.stroke()
                fg.setFill()
                bolt.fill()
            }

            drawProng(x: 9.6)
            drawProng(x: 14.4)

            if syncing {
                // Rounded-rect badge, diagonal blue->amber gradient
                let bRect = NSRect(x: ox + 13.0 * s, y: oy + 14.0 * s, width: 10.5 * s, height: 7.2 * s)
                let badge = NSBezierPath(roundedRect: bRect, xRadius: 2.4 * s, yRadius: 2.4 * s)
                if let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.saveGState()
                    badge.addClip()
                    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                        NSColor(hex: 0x3B5CA8).cgColor, NSColor(hex: 0xD9894F).cgColor,
                    ] as CFArray, locations: [0, 1])!
                    ctx.drawLinearGradient(grad, start: CGPoint(x: bRect.minX, y: bRect.minY),
                                           end: CGPoint(x: bRect.maxX, y: bRect.maxY), options: [])
                    ctx.restoreGState()
                }
                badge.lineWidth = max(1.2 * s, 0.9)
                NSColor(hex: 0x131315).setStroke()
                badge.stroke()
            } else if let dot = dotColour {
                let dSize = 5.8 * s
                let dotRect = NSRect(x: ox + 16.5 * s, y: oy + 15.6 * s, width: dSize, height: dSize)
                let outer = NSBezierPath(ovalIn: dotRect.insetBy(dx: -1.1 * s, dy: -1.1 * s))
                NSColor(hex: 0x131315).setFill()
                outer.fill()
                dot.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }
            return true
        }
        img.isTemplate = false // non-template so status dot / sync badge retains color
        return img
    }
}

enum AdapterView {
    static func applyFill(_ path: NSBezierPath, _ color: NSColor) {
        NSGraphicsContext.current?.saveGraphicsState()
        color.setFill()
        path.fill()
        NSGraphicsContext.current?.restoreGraphicsState()
    }
}

// MARK: - Reusable navigation & card components

/// Compact "‹ Home" capsule pill used in detail views.
final class BackPillButton: NSView {
    var onClick: (() -> Void)?
    private var isHovered = false
    private let label = NSTextField(labelWithString: "Home")
    private let chevron = NSImageView()

    init(title: String = "Home", onClick: (() -> Void)? = nil) {
        self.onClick = onClick
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.backgroundColor = D.control.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = D.hairline.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        chevron.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        chevron.contentTintColor = D.textSecondary
        chevron.translatesAutoresizingMaskIntoConstraints = false

        label.stringValue = title
        label.font = D.font(12, .medium)
        label.textColor = D.textSecondary
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(chevron)
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            chevron.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 3),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Back to \(title)")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        layer?.backgroundColor = D.controlSelected.cgColor
        label.textColor = D.textPrimary
        chevron.contentTintColor = D.textPrimary
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        layer?.backgroundColor = D.control.cgColor
        label.textColor = D.textSecondary
        chevron.contentTintColor = D.textSecondary
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) {
            onClick?()
        }
    }
}

/// Rounded card that responds cleanly to clicks without swallowing nested `NSSwitch` or `NSButton` events.
final class ClickableCardView: NSView {
    var onClick: (() -> Void)?
    private let baseColor: NSColor
    private let hoverColor: NSColor
    private var isHovered = false

    init(
        backgroundColor: NSColor = D.control,
        hoverColor: NSColor = NSColor(hex: 0x28282E),
        cornerRadius: CGFloat = 14,
        borderColor: NSColor? = nil,
        borderWidth: CGFloat = 1
    ) {
        self.baseColor = backgroundColor
        self.hoverColor = hoverColor
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = backgroundColor.cgColor
        layer?.cornerRadius = cornerRadius
        if let borderColor {
            layer?.borderColor = borderColor.cgColor
            layer?.borderWidth = borderWidth
        }
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        guard onClick != nil else { return }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    private func isInsideInteractiveControl(_ pointInSelf: NSPoint) -> Bool {
        let pointInSuper = convert(pointInSelf, to: superview)
        guard var v = hitTest(pointInSuper) else { return false }
        while v !== self {
            if v is NSSwitch || v is NSButton { return true }
            guard let next = v.superview else { break }
            v = next
        }
        return false
    }

    override func mouseEntered(with event: NSEvent) {
        guard onClick != nil else { return }
        isHovered = true
        layer?.backgroundColor = hoverColor.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        layer?.backgroundColor = baseColor.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isInsideInteractiveControl(p) {
            super.mouseDown(with: event)
            return
        }
        if onClick != nil {
            layer?.backgroundColor = NSColor(hex: 0x303038).cgColor
        }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        layer?.backgroundColor = (isHovered && onClick != nil) ? hoverColor.cgColor : baseColor.cgColor
        if isInsideInteractiveControl(p) {
            super.mouseUp(with: event)
            return
        }
        if bounds.contains(p) {
            onClick?()
        }
    }
}

/// Circular icon button (e.g., 32×32 refresh/rescan button in header).
final class CircularIconButton: NSView {
    var onClick: (() -> Void)?
    private let iconView = NSImageView()
    private var spinning = false

    init(symbolName: String, accessibilityLabel: String, size: CGFloat = 32) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = size / 2
        layer?.backgroundColor = D.control.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = D.hairline.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.contentTintColor = D.textSecondary
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibilityLabel)
        toolTip = accessibilityLabel
    }

    required init?(coder: NSCoder) { fatalError() }

    func setSpinning(_ active: Bool) {
        guard spinning != active else { return }
        spinning = active
        iconView.wantsLayer = true
        if active {
            let anim = CABasicAnimation(keyPath: "transform.rotation.z")
            anim.fromValue = 0
            anim.toValue = -Double.pi * 2
            anim.duration = 0.9
            anim.repeatCount = .infinity
            iconView.layer?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            iconView.layer?.position = CGPoint(x: iconView.frame.midX, y: iconView.frame.midY)
            iconView.layer?.add(anim, forKey: "spin")
        } else {
            iconView.layer?.removeAnimation(forKey: "spin")
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = D.controlSelected.cgColor
        iconView.contentTintColor = D.textPrimary
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = D.control.cgColor
        iconView.contentTintColor = D.textSecondary
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) {
            onClick?()
        }
    }
}

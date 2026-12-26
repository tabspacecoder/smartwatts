import AppKit

/// UI-side state (HANDOFF.md). Kept separate from TuyaKit's BulbState so the UI can talk in
/// design units: hue 0-360, saturation 0-1, Kelvin (clamped by the device), brightness 0.01-1.
public enum LightMode: String, CaseIterable {
    case colour = "colour", white = "white", screen = "screen"
    var index: Int {
        switch self { case .colour: 0; case .white: 1; case .screen: 2 }
    }
}

struct LightUIState {
    var isOn = true
    var mode: LightMode = .colour
    var hue: Double = 28            // 0...360, 0 = red at top, clockwise
    var saturation: Double = 0.78   // 0...1 (wheel: centre white -> rim full)
    var kelvin: Int = 3400          // device-clamped
    var brightness: Double = 0.72   // 0.01...1
    var sceneID: String?
}

struct Scene {
    let id: String
    let name: String
    let mode: LightMode
    let swatch: NSColor
    let conic: Bool                 // Party's conic rainbow swatch
    var kelvin: Int = 3400
    var hue: Double = 0
    var saturation: Double = 1
    var brightness: Double = 1.0    // HANDOFF: default 100% unless told otherwise
    /// Animated: Party fades, Disco jumps on a steady beat, Music jumps on the song's beat.
    var cycle: Bool { ["party", "disco", "music"].contains(id) }

    static let colourScenes: [Scene] = [
        Scene(id: "romantic", name: "Romantic", mode: .colour, swatch: NSColor(hex: 0xFF3B6F), conic: false,
              hue: 349, saturation: 0.80, brightness: 0.75),
        Scene(id: "party", name: "Party", mode: .colour, swatch: NSColor(hex: 0xFF3B8D), conic: true,
              hue: 0, saturation: 1, brightness: 0.90),
        Scene(id: "disco", name: "Disco", mode: .colour, swatch: NSColor(hex: 0xA855F7), conic: false,
              hue: 280, saturation: 1, brightness: 1.0),
        Scene(id: "music", name: "Music", mode: .colour, swatch: NSColor(hex: 0x7C3AED), conic: false,
              hue: 265, saturation: 1, brightness: 1.0),
        Scene(id: "gaming", name: "Gaming", mode: .colour, swatch: NSColor(hex: 0x1A3FEE), conic: false,
              hue: 230, saturation: 1.0, brightness: 0.80),
        Scene(id: "developer", name: "Developer", mode: .colour, swatch: NSColor(hex: 0x2ED47A), conic: false,
              hue: 140, saturation: 0.85, brightness: 0.90),
    ]

    // White scenes (DESIGN.md notes these are placeholder Kelvin values; Night's purple swatch
    // reads as a dim night lamp rather than a colour, so Night = very dim warm white).
    static let whiteScenes: [Scene] = [
        Scene(id: "reading", name: "Reading", mode: .white, swatch: NSColor(hex: 0xFFC384), conic: false,
              kelvin: 3400, brightness: 0.90),
        Scene(id: "focus", name: "Focus", mode: .white, swatch: NSColor(hex: 0xDCE8FF), conic: false,
              kelvin: 5800, brightness: 0.90),
        Scene(id: "relax", name: "Relax", mode: .white, swatch: NSColor(hex: 0xFF9538), conic: false,
              kelvin: 2900, brightness: 0.60),
        Scene(id: "night", name: "Night", mode: .white, swatch: NSColor(hex: 0x6E56F2), conic: false,
              kelvin: 2200, brightness: 0.08),
    ]
}

// MARK: - Small shared pieces

final class SectionLabel: NSTextField {
    init(_ text: String) {
        super.init(frame: .zero)
        stringValue = text
        font = D.font(12, .medium)
        textColor = D.textSecondary
        isEditable = false
        isBordered = false
        drawsBackground = false
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class ValueLabel: NSTextField {
    init() {
        super.init(frame: .zero)
        font = D.font(12, .medium)
        textColor = D.textPrimary
        isEditable = false
        isBordered = false
        drawsBackground = false
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class DividerView: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }
    override func draw(_ dirtyRect: NSRect) {
        D.hairline.setFill()
        dirtyRect.fill()
    }
}

// MARK: - Segmented control (DESIGN.md §3.2)

protocol CapsuleSegmentedDelegate: AnyObject {
    func capsuleSegmented(_ control: CapsuleSegmentedControl, didSelect index: Int)
}

final class CapsuleSegmentedControl: NSView {
    var titles: [String] = ["Color", "White"] { didSet { needsDisplay = true } }
    var selectedIndex = 0 { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 13 { didSet { needsDisplay = true } }
    weak var delegate: CapsuleSegmentedDelegate?

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }

    override func draw(_ dirtyRect: NSRect) {
        capsulePath(bounds).addClip()
        D.control.setFill()
        bounds.fill()

        let w = bounds.width / CGFloat(max(titles.count, 1))
        for (i, title) in titles.enumerated() {
            let segment = NSRect(x: bounds.minX + w * CGFloat(i), y: bounds.minY, width: w, height: bounds.height)
            let selected = i == selectedIndex
            if selected {
                let pill = capsulePath(segment.insetBy(dx: 3, dy: 3))
                D.controlSelected.setFill()
                pill.fill()
            }
            let para = NSMutableParagraphStyle(); para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: D.font(fontSize, selected ? .semibold : .medium),
                .foregroundColor: selected ? D.textPrimary : D.textSecondary,
                .paragraphStyle: para,
            ]
            let label = NSAttributedString(string: title, attributes: attrs)
            let size = label.size()
            label.draw(in: NSRect(x: segment.midX - size.width / 2,
                                  y: segment.midY - size.height / 2,
                                  width: size.width + 2, height: size.height))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = min(titles.count - 1, max(0, Int(point.x / (bounds.width / CGFloat(titles.count)))))
        guard index != selectedIndex else { return }
        selectedIndex = index
        delegate?.capsuleSegmented(self, didSelect: index)
    }
}

// MARK: - Colour wheel (DESIGN.md §3.3)

protocol ColourWheelDelegate: AnyObject {
    func colourWheel(_ wheel: ColourWheelView, didChangeHue hue: Double, saturation sat: Double)
    func colourWheelDidEndDragging(_ wheel: ColourWheelView)
}

final class ColourWheelView: NSView {
    weak var delegate: ColourWheelDelegate?
    var hue: Double = 28 { didSet { updatePuck(); needsDisplay = true } }
    var saturation: Double = 0.78 { didSet { updatePuck(); needsDisplay = true } }

    private let puck = PuckView()
    private var cachedDisc: NSImage?

    override var intrinsicContentSize: NSSize { NSSize(width: 240, height: 240) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        puck.frame.size = NSSize(width: 28, height: 28)
        puck.wantsLayer = true
        puck.layer?.cornerRadius = 14
        puck.layer?.borderWidth = 3
        puck.layer?.borderColor = NSColor.white.cgColor
        puck.layer?.shadowColor = NSColor.black.cgColor
        puck.layer?.shadowOpacity = 0.5
        puck.layer?.shadowRadius = 4
        puck.layer?.masksToBounds = false
        addSubview(puck)
        updatePuck()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Hue runs clockwise from the top: hue = atan2(dx, -dy); saturation = distance / radius.
    private func pointToHueSat(_ point: NSPoint) -> (Double, Double) {
        let c = bounds.centerInRect(bounds)
        let dx = point.x - c.x
        let dy = point.y - c.y // not flipped: +dy up
        var deg = (atan2(dx, dy)) * 180 / .pi
        if deg < 0 { deg += 360 }
        let radius = min(bounds.width, bounds.height) / 2
        return (deg, min(1, hypot(dx, dy) / radius))
    }

    private func hueSatToPoint() -> NSPoint {
        let c = bounds.centerInRect(bounds)
        let radius = min(bounds.width, bounds.height) / 2
        let angle = CGFloat(hue) * .pi / 180
        return NSPoint(x: c.x + CGFloat(sin(angle)) * CGFloat(saturation) * radius,
                       y: c.y + CGFloat(cos(angle)) * CGFloat(saturation) * radius)
    }

    override func layout() {
        super.layout()
        updatePuck()
        cachedDisc = nil // disc is re-rendered for the new bounds
    }

    private func updatePuck() {
        // centre on the picked point, but keep the whole puck inside the disc
        let c = bounds.centerInRect(bounds)
        let radius = min(bounds.width, bounds.height) / 2
        let angle = CGFloat(hue) * .pi / 180
        let dist = min(CGFloat(saturation) * radius, max(radius - 16, 10))
        puck.frame.origin = CGPoint(x: c.x + sin(angle) * dist - puck.frame.width / 2,
                                    y: c.y + cos(angle) * dist - puck.frame.height / 2)
        puck.layer?.backgroundColor = NSColor(hue: CGFloat(hue) / 360,
                                              saturation: CGFloat(saturation),
                                              brightness: 1, alpha: 1).cgColor
    }

    override func draw(_ dirtyRect: NSRect) {
        if cachedDisc == nil || cachedDisc!.size.width != bounds.width {
            cachedDisc = Self.renderDisc(size: bounds.size)
        }
        cachedDisc?.draw(in: bounds)
        let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1
        NSColor(white: 1, alpha: 0.12).setStroke()
        ring.stroke()
    }

    /// Full disc rendered once per size, per-pixel: hue from angle (clockwise from the top),
    /// saturation from distance - a continuous field, so no wedge seams can exist.
    /// Writes RGBA bytes directly (no NSColor conversions, no console noise).
    static func renderDisc(size: NSSize) -> NSImage {
        let px = max(Int(size.width) * 2, 240)   // 2x backing for retina-crisp edge
        let py = max(Int(size.height) * 2, 240)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: py,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: NSColorSpaceName.deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let buf = rep.bitmapData else {
            return NSImage(size: size)
        }
        let cx = Double(px) / 2, cy = Double(py) / 2
        let radius = min(Double(px), Double(py)) / 2
        let rowBytes = rep.bytesPerRow
        let clear: [UInt8] = [0, 0, 0, 0]
        for y in 0..<py {
            let dy = cy - Double(y)   // y-up: angle 0 = top, clockwise
            for x in 0..<px {
                let dx = Double(x) - cx
                let dist = (dx * dx + dy * dy).squareRoot()
                let off = y * rowBytes + x * 4
                guard dist <= radius + 1.5 else {
                    buf[off] = 0; buf[off + 1] = 0; buf[off + 2] = 0; buf[off + 3] = 0
                    continue
                }
                var hue = atan2(dx, dy) * 180 / .pi
                if hue < 0 { hue += 360 }
                let sat = min(max(dist / radius, 0), 1)
                let alpha = min(255, max(0, Int((radius + 1.5 - dist) / 1.5 * 255)))
                // HSV (h, sat, v=1) -> RGB
                let c = 255.0
                let hh = hue / 60
                let frac = hh - floor(hh)
                let x2 = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
                let rgb: [Double]
                switch Int(hh) % 6 {
                case 0: rgb = [c, x2, 0]
                case 1: rgb = [x2, c, 0]
                case 2: rgb = [0, c, x2]
                case 3: rgb = [0, x2, c]
                case 4: rgb = [x2, 0, c]
                default: rgb = [c, 0, x2]
                }
                let fade = Double(alpha) / 255
                // saturation blends from white (centre) to the pure hue (rim)
                func blend(_ component: Double) -> Double { 255 - (255 - component) * sat * fade }
                buf[off]     = UInt8(max(0, min(255, blend(rgb[0]).rounded())))
                buf[off + 1] = UInt8(max(0, min(255, blend(rgb[1]).rounded())))
                buf[off + 2] = UInt8(max(0, min(255, blend(rgb[2]).rounded())))
                buf[off + 3] = UInt8(alpha)
            }
        }
        rep.size = size
        let img = NSImage(size: size)
        img.addRepresentation(rep)
        return img
    }

    override func mouseDown(with event: NSEvent) { beginTracking(with: event) }
    override func mouseDragged(with event: NSEvent) { beginTracking(with: event) }
    override func mouseUp(with event: NSEvent) {
        delegate?.colourWheelDidEndDragging(self)
    }

    private func beginTracking(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let (h, s) = pointToHueSat(p)
        hue = h; saturation = s
        delegate?.colourWheel(self, didChangeHue: h, saturation: s)
    }

    final class PuckView: NSView {}
}

// MARK: - Temperature capsule slider (DESIGN.md §3.4)

protocol TempSliderDelegate: AnyObject {
    func tempSlider(_ slider: TempCapsuleSlider, didChangeKelvin kelvin: Int)
    func tempSliderDidEndDragging(_ slider: TempCapsuleSlider)
}

final class TempCapsuleSlider: NSView {
    weak var delegate: TempSliderDelegate?
    var kelvin: Int = 3400 { didSet { layoutThumb(); needsDisplay = true } }
    var minKelvin = 2000
    var maxKelvin = 6500
    private var dragging = false

    private let thumb = TempThumb()
    private let startLabel = NSTextField(labelWithString: "2700K")
    private let endLabel = NSTextField(labelWithString: "6500K")

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        thumb.wantsLayer = true
        thumb.layer?.backgroundColor = D.thumbDark.cgColor
        thumb.layer?.cornerRadius = 20
        thumb.layer?.borderWidth = 1
        thumb.layer?.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
        thumb.layer?.shadowColor = NSColor.black.cgColor
        thumb.layer?.shadowOpacity = 0.45
        thumb.layer?.shadowRadius = 7
        thumb.layer?.masksToBounds = false
        addSubview(thumb)
        for label in [startLabel, endLabel] {
            label.font = D.font(12)
            label.textColor = D.textSecondary
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            startLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            startLabel.topAnchor.constraint(equalTo: bottomAnchor, constant: 1),
            endLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            endLabel.topAnchor.constraint(equalTo: bottomAnchor, constant: 1),
        ])
        layoutThumb()
        setAccessibilityLabel("Colour temperature")
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true } // natural top-down layout in the popover stack

    func setEndLabels(minValue: String, maxValue: String) {
        startLabel.stringValue = minValue
        endLabel.stringValue = maxValue
    }

    private func layoutThumb() {
        let t = Double(kelvin - minKelvin) / Double(maxKelvin - minKelvin)
        let inset: CGFloat = 4
        let x = inset + CGFloat(t) * (bounds.width - 76 - 2 * inset)
        let trackRect = bounds.insetBy(dx: 0, dy: (bounds.height / 2) - 32)
        let y = trackRect.minY + (trackRect.height - 56) / 2
        thumb.frame = NSRect(x: x, y: y, width: 76, height: 56)
        thumb.value = kelvin
    }

    override func layout() {
        super.layout()
        layoutThumb()
    }

    override func draw(_ dirtyRect: NSRect) {
        let trackRect = bounds.insetBy(dx: 0, dy: (bounds.height / 2) - 32)
        let track = capsulePath(trackRect)
        track.addClip()
        track.fill()
        // Horizontal warm->cool gradient
        if let ctx = NSGraphicsContext.current?.cgContext {
            let colors = D.tempStops.colors.map(\.cgColor) as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                  locations: D.tempStops.locations.map { CGFloat($0) })!
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            let cg = CGPath(roundedRect: trackRect, cornerWidth: trackRect.height / 2,
                            cornerHeight: trackRect.height / 2, transform: nil)
            ctx.addPath(cg)
            ctx.clip()
            ctx.drawLinearGradient(grad, start: CGPoint(x: -2, y: trackRect.midY),
                                   end: CGPoint(x: trackRect.width + 2, y: trackRect.midY),
                                   options: [])
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }

    override func mouseDown(with event: NSEvent) { dragging = true; trackEvent(with: event) }
    override func mouseDragged(with event: NSEvent) { trackEvent(with: event) }
    override func mouseUp(with event: NSEvent) {
        dragging = false
        delegate?.tempSliderDidEndDragging(self)
    }

    private func trackEvent(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let inset: CGFloat = 4
        let usable = max(bounds.width - 76 - 2 * inset, 1)
        let t = min(max((p.x - inset - 38) / usable, 0), 1)
        let k = minKelvin + Int(t * Double(maxKelvin - minKelvin))
        guard k != kelvin else { return }
        kelvin = k
        delegate?.tempSlider(self, didChangeKelvin: k)
    }

    final class TempThumb: NSView {
        var value: Int = 3400 { didSet { needsDisplay = true } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            layer?.backgroundColor = D.thumbDark.cgColor
            layer?.cornerRadius = bounds.height / 2
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.45
            layer?.shadowRadius = 7
            layer?.shadowOffset = .zero
            layer?.masksToBounds = false
        }

        override func draw(_ dirtyRect: NSRect) {
            D.thumbDark.setFill()
            capsulePath(bounds).fill()
            let big = NSMutableAttributedString(
                string: "\(value)",
                attributes: [.font: D.font(16, .semibold), .foregroundColor: D.textPrimary])
            big.append(NSAttributedString(
                string: " K",
                attributes: [.font: D.font(12, .medium), .foregroundColor: D.textSecondary]))
            let size = big.size()
            big.draw(at: NSPoint(x: (bounds.width - size.width) / 2,
                                 y: (bounds.height - size.height) / 2))
        }
    }
}

// MARK: - Brightness slider (DESIGN.md §3.5)

protocol BrightnessDelegate: AnyObject {
    func brightnessSlider(_ slider: BrightnessSlider, didChange brightness: Double)
    func brightnessSliderDidEndDragging(_ slider: BrightnessSlider)
}

final class BrightnessSlider: NSView {
    weak var delegate: BrightnessDelegate?
    var brightness: Double = 0.72 { didSet { needsDisplay = true; layoutHandle() } }
    var displayColour: NSColor = .white { didSet { needsDisplay = true } }
    private var dragging = false
    private let sun = NSImageView()
    private let handle = HandlePill()
    private var handleW: CGFloat { 4 }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 44) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        sun.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "Brightness")!
        sun.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        sun.translatesAutoresizingMaskIntoConstraints = false
        sun.contentTintColor = D.onFill
        addSubview(sun)
        NSLayoutConstraint.activate([
            sun.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            sun.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        addSubview(handle)
        setAccessibilityLabel("Brightness")
    }
    required init?(coder: NSCoder) { fatalError() }

    private var iconNeedsSecondary: Bool { fillWidth < 34 }

    override func layout() {
        super.layout()
        layoutHandle()
        sun.contentTintColor = iconNeedsSecondary ? D.textSecondary : D.onFill
    }

    private var fillWidth: CGFloat { bounds.width * CGFloat(brightness) }

    private func layoutHandle() {
        let x = max(fillWidth - 12 - handleW / 2, 4)
        handle.frame = NSRect(x: x, y: (bounds.height - 18) / 2, width: handleW, height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        capsulePath(bounds).addClip()
        D.track.setFill()
        bounds.fill()
        if brightness > 0 {
            displayColour.setFill()
            NSRect(x: 0, y: 0, width: fillWidth, height: bounds.height).fill()
        }
    }

    override func mouseDown(with event: NSEvent) { dragging = true; trackEvent(with: event) }
    override func mouseDragged(with event: NSEvent) { trackEvent(with: event) }
    override func mouseUp(with event: NSEvent) { dragging = false; delegate?.brightnessSliderDidEndDragging(self) }

    private func trackEvent(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let v = min(max(p.x / bounds.width, 0.01), 1.0) // never below 1% (DESIGN.md §5)
        brightness = v
        delegate?.brightnessSlider(self, didChange: v)
    }

    final class HandlePill: NSView {}
}

// MARK: - Scenes (DESIGN.md §3.7)

protocol SceneDelegate: AnyObject {
    func sceneWasTapped(_ scene: Scene)
}

final class SceneCell: NSView {
    let scene: Scene
    var selected: Bool { didSet { needsDisplay = true } }
    weak var delegate: SceneDelegate?

    init(scene: Scene) {
        self.scene = scene
        self.selected = false
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityLabel("Scene \(scene.name)")
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(tapped)))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Wide enough for the swatch and the label at its selected (heavier) weight.
    override var intrinsicContentSize: NSSize {
        let label = (scene.name as NSString).size(withAttributes: [.font: D.font(12, .medium)]).width
        return NSSize(width: max(44, ceil(label) + 1), height: 68)
    }

    @objc private func tapped() { delegate?.sceneWasTapped(scene) }

    override func draw(_ dirtyRect: NSRect) {
        let cx = bounds.midX
        let sw = NSRect(x: cx - 22, y: bounds.height - 44, width: 44, height: 44)
        let circle = NSBezierPath(ovalIn: sw)

        if scene.id == "disco" { // hard colour wedges, against Party's smooth blend
            let colours = D.partyColors.dropLast() + [NSColor(hex: 0xFDE047)]
            let step = 360 / CGFloat(colours.count)
            for (i, colour) in colours.enumerated() {
                let wedge = NSBezierPath()
                wedge.move(to: NSPoint(x: sw.midX, y: sw.midY))
                wedge.appendArc(withCenter: NSPoint(x: sw.midX, y: sw.midY), radius: 22,
                                startAngle: CGFloat(i) * step, endAngle: CGFloat(i + 1) * step)
                wedge.close()
                colour.setFill()
                wedge.fill()
            }
        } else if scene.conic {
            if let ctx = NSGraphicsContext.current?.cgContext {
                let stops: [NSColor] = [NSColor(hex: 0xFF3B8D), NSColor(hex: 0xFFB020), NSColor(hex: 0x34D399),
                                        NSColor(hex: 0x38BDF8), NSColor(hex: 0xA855F7), NSColor(hex: 0xFF3B8D)]
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: stops.map(\.cgColor) as CFArray,
                                      locations: stops.indices.map { CGFloat($0) / CGFloat(stops.count - 1) })!
                ctx.saveGState()
                circle.addClip()
                let center = sw.centerInRect(sw)
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: 22, options: [.drawsAfterEndLocation])
                ctx.restoreGState()
            }
        } else {
            scene.swatch.setFill()
            circle.fill()
            if scene.id == "music",
               let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                   .withSymbolConfiguration(.init(pointSize: 19, weight: .semibold)
                       .applying(.init(paletteColors: [.white]))) {
                note.draw(in: NSRect(x: sw.midX - note.size.width / 2, y: sw.midY - note.size.height / 2,
                                     width: note.size.width, height: note.size.height))
            }
        }

        let ring = NSBezierPath(ovalIn: sw.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1
        NSColor(white: 1, alpha: 0.14).setStroke()
        ring.stroke()

        if selected {
            ring.lineWidth = 3
            D.surface.setStroke()
            ring.stroke()
            let outer = NSBezierPath(ovalIn: sw.insetBy(dx: -4.5, dy: -4.5))
            outer.lineWidth = 1.6
            D.textPrimary.setStroke()
            outer.stroke()
        }

        let para = NSMutableParagraphStyle(); para.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: D.font(12, selected ? .medium : .regular),
            .foregroundColor: selected ? D.textPrimary : D.textSecondary,
            .paragraphStyle: para,
        ]
        NSAttributedString(string: scene.name, attributes: attrs)
            .draw(in: NSRect(x: bounds.minX, y: 2, width: bounds.width, height: 16))
    }
}

extension NSRect {
    func centerInRect(_ rect: NSRect) -> NSPoint {
        NSPoint(x: rect.midX, y: rect.midY)
    }
}

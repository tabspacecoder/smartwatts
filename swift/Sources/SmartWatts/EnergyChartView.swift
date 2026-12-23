import AppKit
import Foundation
import TuyaKit

enum EnergyRange: Int {
    case hourly24 = 0
    case daily7 = 1
}

// MARK: - Interactive Energy Bar Chart (24h / 7d)

final class EnergyBarChartView: NSView {
    var range: EnergyRange = .hourly24 {
        didSet {
            selectedIndex = defaultSelectedIndex()
            hoveredIndex = nil
            updateAccessibility()
            notifySelection()
            needsDisplay = true
        }
    }

    var buckets: [EnergyBucket] = [] {
        didSet {
            selectedIndex = defaultSelectedIndex()
            hoveredIndex = nil
            updateAccessibility()
            notifySelection()
            needsDisplay = true
        }
    }

    var onSelectionChange: ((String) -> Void)?

    private var hoveredIndex: Int?
    private var selectedIndex: Int?
    private var barRects: [NSRect] = []

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = D.previewBg.cgColor
        layer?.cornerRadius = 18
        layer?.borderWidth = 1
        layer?.borderColor = D.hairline.cgColor
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    private func defaultSelectedIndex() -> Int? {
        guard !buckets.isEmpty else { return nil }
        // Default to the peak bucket if there is data, otherwise the latest bucket.
        if let maxIdx = buckets.indices.max(by: { buckets[$0].wh < buckets[$1].wh }),
           buckets[maxIdx].wh > 0
        {
            return maxIdx
        }
        return buckets.count - 1
    }

    func currentSelectionText() -> String {
        let idx = hoveredIndex ?? selectedIndex ?? defaultSelectedIndex()
        guard let idx, idx >= 0, idx < buckets.count else { return "--" }
        return Self.describe(bucket: buckets[idx], range: range)
    }

    private func notifySelection() {
        onSelectionChange?(currentSelectionText())
    }

    static func describe(bucket: EnergyBucket, range: EnergyRange) -> String {
        let cal = Calendar.current
        switch range {
        case .hourly24:
            let h = cal.component(.hour, from: bucket.periodStart)
            let nextH = (h + 1) % 24
            let val = bucket.wh >= 1000
                ? String(format: "%.2f kWh", bucket.kwh)
                : String(format: "%.0f Wh", bucket.wh)
            return String(format: "%02d:00–%02d:00 · %@", h, nextH, val)
        case .daily7:
            let fmt = DateFormatter()
            fmt.dateFormat = "EEE"
            let day = fmt.string(from: bucket.periodStart)
            return String(format: "%@ · %.2f kWh", day, bucket.kwh)
        }
    }

    static func peakLabel(maxWh: Double, range: EnergyRange) -> String {
        if range == .daily7 || maxWh >= 1000 {
            return String(format: "Peak %.2f kWh", maxWh / 1000.0)
        }
        return String(format: "Peak %.0f Wh", maxWh)
    }

    private func updateAccessibility() {
        let totalWh = buckets.reduce(0) { $0 + $1.wh }
        let peakWh = buckets.map(\.wh).max() ?? 0
        let rangeText = range == .hourly24 ? "24 hours" : "7 days"
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        let peakText = peakWh >= 1000 || range == .daily7
            ? String(format: "%.2f kilowatt-hours", peakWh / 1000.0)
            : String(format: "%.0f watt-hours", peakWh)
        setAccessibilityLabel(
            String(
                format: "Energy chart, %@, total %.2f kilowatt-hours, peak %@",
                rangeText, totalWh / 1000.0, peakText
            )
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    private func barIndex(at point: NSPoint) -> Int? {
        guard !barRects.isEmpty else { return nil }
        let padX: CGFloat = 14
        let plotW = bounds.width - padX * 2
        guard plotW > 0, point.x >= padX - 4, point.x <= bounds.width - padX + 4 else { return nil }
        let slotW = plotW / CGFloat(barRects.count)
        let idx = Int((point.x - padX) / slotW)
        return (idx >= 0 && idx < barRects.count) ? idx : nil
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let next = barIndex(at: p)
        if next != hoveredIndex {
            hoveredIndex = next
            notifySelection()
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil {
            hoveredIndex = nil
            notifySelection()
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let idx = barIndex(at: p) {
            selectedIndex = idx
            notifySelection()
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 40, bounds.height > 60 else { return }
        let padX: CGFloat = 14
        let topPad: CGFloat = 28
        let bottomPad: CGFloat = 26
        let plotRect = NSRect(
            x: padX,
            y: topPad,
            width: bounds.width - padX * 2,
            height: bounds.height - topPad - bottomPad
        )

        let maxWh = buckets.map(\.wh).max() ?? 0
        let baselineY = plotRect.maxY

        // Baseline
        let basePath = NSBezierPath()
        basePath.move(to: NSPoint(x: plotRect.minX, y: baselineY))
        basePath.line(to: NSPoint(x: plotRect.maxX, y: baselineY))
        basePath.lineWidth = 1
        D.hairline.setStroke()
        basePath.stroke()

        // Empty / zero-data state
        if buckets.isEmpty || maxWh <= 0.01 {
            barRects = []
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: D.font(11.5, .medium),
                .foregroundColor: D.textSecondary,
                .paragraphStyle: para,
            ]
            let msg = NSAttributedString(string: "No usage recorded yet", attributes: attrs)
            let sz = msg.size()
            msg.draw(in: NSRect(
                x: plotRect.minX,
                y: plotRect.midY - sz.height / 2,
                width: plotRect.width,
                height: sz.height
            ))
            return
        }

        // Dashed peak guideline + right-aligned peak label
        let peakY = plotRect.minY + 4
        let dash = NSBezierPath()
        dash.move(to: NSPoint(x: plotRect.minX, y: peakY))
        dash.line(to: NSPoint(x: plotRect.maxX, y: peakY))
        dash.lineWidth = 1
        dash.setLineDash([3, 3], count: 2, phase: 0)
        NSColor(white: 1, alpha: 0.12).setStroke()
        dash.stroke()

        let peakStr = NSAttributedString(
            string: Self.peakLabel(maxWh: maxWh, range: range),
            attributes: [
                .font: D.tabularFont(10.5, .medium),
                .foregroundColor: D.textSecondary,
            ]
        )
        let peakSize = peakStr.size()
        peakStr.draw(at: NSPoint(x: plotRect.maxX - peakSize.width, y: 9))

        // Bars
        let count = buckets.count
        let slotW = plotRect.width / CGFloat(count)
        let gap: CGFloat = range == .hourly24 ? 3.0 : 12.0
        let barW = max(2, slotW - gap)
        let maxBarH = max(4, baselineY - peakY)
        let activeIdx = hoveredIndex ?? selectedIndex

        var rects: [NSRect] = []
        rects.reserveCapacity(count)

        for (i, bucket) in buckets.enumerated() {
            let ratio = min(max(bucket.wh / maxWh, 0), 1)
            let barH = bucket.wh > 0 ? max(3, CGFloat(ratio) * maxBarH) : 1.5
            let x = plotRect.minX + slotW * CGFloat(i) + (slotW - barW) / 2
            let y = baselineY - barH
            let rect = NSRect(x: x, y: y, width: barW, height: barH)
            rects.append(rect)

            let color: NSColor
            if bucket.wh <= 0 {
                color = D.track
            } else if i == activeIdx {
                color = D.statusOk
            } else {
                color = D.barDim
            }

            let radius = min(barW / 2, range == .hourly24 ? 3 : 5)
            let path = Self.topRoundedRect(rect, radius: radius)
            color.setFill()
            path.fill()
        }
        barRects = rects

        // X-axis labels
        let cal = Calendar.current
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: D.tabularFont(10, .medium),
            .foregroundColor: D.textSecondary,
        ]
        switch range {
        case .hourly24:
            let tickIndices = [0, 6, 12, 18, count - 1]
            for idx in tickIndices where idx >= 0 && idx < rects.count && idx < buckets.count {
                let text: String
                if idx == count - 1 {
                    text = "Now"
                } else {
                    let h = cal.component(.hour, from: buckets[idx].periodStart)
                    text = String(format: "%02d", h)
                }
                let s = NSAttributedString(string: text, attributes: labelAttrs)
                let sz = s.size()
                let centerX = rects[idx].midX
                let clampedX = min(max(centerX - sz.width / 2, plotRect.minX), plotRect.maxX - sz.width)
                s.draw(at: NSPoint(x: clampedX, y: baselineY + 7))
            }
        case .daily7:
            let fmt = DateFormatter()
            fmt.dateFormat = "EEE"
            for (i, bucket) in buckets.enumerated() where i < rects.count {
                let isToday = cal.isDateInToday(bucket.periodStart)
                let text = isToday ? "Today" : fmt.string(from: bucket.periodStart)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: D.font(10, isToday ? .semibold : .medium),
                    .foregroundColor: (i == activeIdx || isToday) ? D.textPrimary : D.textSecondary,
                ]
                let s = NSAttributedString(string: text, attributes: attrs)
                let sz = s.size()
                let clampedX = min(max(rects[i].midX - sz.width / 2, plotRect.minX), plotRect.maxX - sz.width)
                s.draw(at: NSPoint(x: clampedX, y: baselineY + 7))
            }
        }
    }

    static func topRoundedRect(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
        let r = min(radius, rect.width / 2, rect.height)
        if r <= 0.5 || rect.height <= 2 {
            return NSBezierPath(rect: rect)
        }
        // In flipped coordinates (y grows downward), top is minY, bottom is maxY.
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + r))
        path.appendArc(
            withCenter: NSPoint(x: rect.minX + r, y: rect.minY + r),
            radius: r,
            startAngle: 180,
            endAngle: 270,
            clockwise: false
        )
        path.line(to: NSPoint(x: rect.maxX - r, y: rect.minY))
        path.appendArc(
            withCenter: NSPoint(x: rect.maxX - r, y: rect.minY + r),
            radius: r,
            startAngle: 270,
            endAngle: 360,
            clockwise: false
        )
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        path.close()
        return path
    }
}

// MARK: - Compact 24-bar sparkline for Home Overview card

final class MiniSparklineView: NSView {
    var buckets: [EnergyBucket] = [] { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard !buckets.isEmpty, bounds.width > 10, bounds.height > 6 else { return }
        let count = buckets.count
        let slotW = bounds.width / CGFloat(count)
        let gap: CGFloat = 2.5
        let barW = max(2, slotW - gap)
        let maxWh = buckets.map(\.wh).max() ?? 0
        let highlightIdx = buckets.indices.max(by: { buckets[$0].wh < buckets[$1].wh })

        for (i, bucket) in buckets.enumerated() {
            let ratio = maxWh > 0 ? min(max(bucket.wh / maxWh, 0), 1) : 0
            let barH = (maxWh > 0 && bucket.wh > 0) ? max(3, CGFloat(ratio) * bounds.height) : 2
            let x = slotW * CGFloat(i) + (slotW - barW) / 2
            let rect = NSRect(x: x, y: bounds.height - barH, width: barW, height: barH)
            let color: NSColor
            if maxWh <= 0 || bucket.wh <= 0 {
                color = D.track
            } else if i == highlightIdx || i == count - 1 {
                color = D.statusOk
            } else {
                color = D.barDim
            }
            color.setFill()
            EnergyBarChartView.topRoundedRect(rect, radius: 2).fill()
        }
    }
}

// MARK: - 6px Proportion Bar for By-Plug breakdown

final class ProportionBarView: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }
    var fillColor: NSColor = D.statusOk { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 6).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let trackPath = capsulePath(bounds)
        D.track.setFill()
        trackPath.fill()

        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0.005 else { return }
        let fillW = max(bounds.height, bounds.width * CGFloat(clamped))
        let fillRect = NSRect(x: 0, y: 0, width: fillW, height: bounds.height)
        fillColor.setFill()
        capsulePath(fillRect).fill()
    }
}

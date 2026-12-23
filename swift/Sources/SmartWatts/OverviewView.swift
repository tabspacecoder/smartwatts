import AppKit
import Foundation
import TuyaKit

@MainActor
final class OverviewView: NSView {
    var onOpenEnergy: (() -> Void)?
    var onSelectLight: ((String) -> Void)?
    var onSelectPlug: ((String) -> Void)?
    var onToggleDevice: ((String) -> Void)?
    var onRescan: (() -> Void)?

    private let stackView = NSStackView()
    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let refreshButton = CircularIconButton(symbolName: "arrow.clockwise", accessibilityLabel: "Rescan local network")

    private let energyWattsLabel = NSTextField(labelWithString: "0.0 W")
    private let energyTodayLabel = NSTextField(labelWithString: "0.00 kWh today")
    private let sparkline = MiniSparklineView()

    private let lightsListStack = NSStackView()
    private let plugsListStack = NSStackView()
    private var lightsSection: NSView?
    private var plugsSection: NSView?

    private var lightRows: [String: (swatch: NSView, subtitle: NSTextField, toggle: NSSwitch)] = [:]
    private var plugRows: [String: (dot: NSView, subtitle: NSTextField, toggle: NSSwitch)] = [:]
    private var builtDeviceIDs: [String] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = D.surface.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 16
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: D.padding),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -D.padding),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: D.padding),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -D.padding),
            stackView.widthAnchor.constraint(equalToConstant: D.contentWidth),
        ])

        buildHeader()
        buildEnergyCard()
        buildLightsSection()
        buildPlugsSection()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildHeader() {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        header.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let title = NSTextField(labelWithString: "SmartWatts")
        title.font = D.font(15, .semibold)
        title.textColor = D.textPrimary
        title.translatesAutoresizingMaskIntoConstraints = false

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = D.statusOk.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = D.font(12)
        statusLabel.textColor = D.textSecondary
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        refreshButton.onClick = { [weak self] in self?.onRescan?() }

        header.addSubview(title)
        header.addSubview(statusDot)
        header.addSubview(statusLabel)
        header.addSubview(refreshButton)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: header.topAnchor, constant: 2),
            title.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusDot.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            statusDot.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 5),
            refreshButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            refreshButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        stackView.addArrangedSubview(header)
    }

    private func buildEnergyCard() {
        let card = ClickableCardView(
            backgroundColor: D.previewBg,
            hoverColor: NSColor(hex: 0x151519),
            cornerRadius: 18,
            borderColor: D.hairline,
            borderWidth: 1
        )
        card.onClick = { [weak self] in self?.onOpenEnergy?() }
        card.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        card.heightAnchor.constraint(equalToConstant: 112).isActive = true

        energyWattsLabel.font = D.tabularFont(22, .semibold)
        energyWattsLabel.textColor = D.textPrimary
        energyWattsLabel.translatesAutoresizingMaskIntoConstraints = false

        let allPlugs = NSTextField(labelWithString: "All plugs")
        allPlugs.font = D.font(12, .medium)
        allPlugs.textColor = D.textSecondary
        allPlugs.translatesAutoresizingMaskIntoConstraints = false

        let chev = NSImageView()
        chev.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        chev.contentTintColor = D.textSecondary
        chev.translatesAutoresizingMaskIntoConstraints = false

        energyTodayLabel.font = D.tabularFont(12, .regular)
        energyTodayLabel.textColor = D.textSecondary
        energyTodayLabel.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(energyWattsLabel)
        card.addSubview(allPlugs)
        card.addSubview(chev)
        card.addSubview(energyTodayLabel)
        card.addSubview(sparkline)

        NSLayoutConstraint.activate([
            energyWattsLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            energyWattsLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),

            chev.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            chev.centerYAnchor.constraint(equalTo: energyWattsLabel.centerYAnchor),
            allPlugs.trailingAnchor.constraint(equalTo: chev.leadingAnchor, constant: -4),
            allPlugs.centerYAnchor.constraint(equalTo: energyWattsLabel.centerYAnchor),

            energyTodayLabel.topAnchor.constraint(equalTo: energyWattsLabel.bottomAnchor, constant: 2),
            energyTodayLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),

            sparkline.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            sparkline.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            sparkline.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            sparkline.heightAnchor.constraint(equalToConstant: 32),
        ])

        card.setAccessibilityElement(true)
        card.setAccessibilityRole(.button)
        card.setAccessibilityLabel("Electricity usage summary, open all plugs")

        stackView.addArrangedSubview(card)
    }

    private func buildLightsSection() {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let label = SectionLabel("Lights")
        lightsListStack.orientation = .vertical
        lightsListStack.alignment = .leading
        lightsListStack.spacing = 8
        lightsListStack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(label)
        container.addSubview(lightsListStack)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            lightsListStack.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 8),
            lightsListStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            lightsListStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            lightsListStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        lightsSection = container
        stackView.addArrangedSubview(container)
    }

    private func buildPlugsSection() {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let label = SectionLabel("Smart Plugs")
        plugsListStack.orientation = .vertical
        plugsListStack.alignment = .leading
        plugsListStack.spacing = 8
        plugsListStack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(label)
        container.addSubview(plugsListStack)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            plugsListStack.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 8),
            plugsListStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            plugsListStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            plugsListStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        plugsSection = container
        stackView.addArrangedSubview(container)
    }

    func update(with manager: DeviceManager) {
        let total = manager.entries.count
        let active = manager.activeDeviceCount
        if total == 0 {
            statusDot.layer?.backgroundColor = D.statusWarn.cgColor
            statusLabel.stringValue = "No devices configured"
            refreshButton.setSpinning(false)
        } else if manager.isScanning {
            statusDot.layer?.backgroundColor = D.statusWarn.cgColor
            statusLabel.stringValue = "Scanning local network…"
            refreshButton.setSpinning(true)
        } else if manager.anySearchingOrUnreachable {
            statusDot.layer?.backgroundColor = D.statusWarn.cgColor
            let offlineCount = manager.entries.filter { $0.status == .unreachable }.count
            if offlineCount > 0 {
                statusLabel.stringValue = "\(offlineCount) unreachable"
            } else {
                statusLabel.stringValue = "Searching local network…"
            }
            refreshButton.setSpinning(false)
        } else {
            statusDot.layer?.backgroundColor = D.statusOk.cgColor
            let deviceWord = total == 1 ? "device" : "devices"
            statusLabel.stringValue = "\(total) \(deviceWord) · \(active) active"
            refreshButton.setSpinning(false)
        }

        // Electricity summary card
        energyWattsLabel.stringValue = DeviceManager.formatWatts(manager.totalPlugWatts)
        energyTodayLabel.stringValue = "\(DeviceManager.formatKWh(manager.todayPlugKWh)) today"
        sparkline.buckets = manager.energyStore.hourlyBuckets(deviceIDs: manager.plugIDs, hours: 24)

        // Rebuild device rows only when roster changes
        let ids = manager.entries.map(\.id)
        if ids != builtDeviceIDs {
            rebuildRows(for: manager)
            builtDeviceIDs = ids
        }

        // Update light rows in place
        for entry in manager.lights {
            guard let row = lightRows[entry.id] else { continue }
            let col = lightDisplayColour(entry.lightState)
            row.swatch.layer?.backgroundColor = col.cgColor
            if entry.lightState.isOn {
                row.swatch.layer?.shadowColor = col.cgColor
                row.swatch.layer?.shadowOpacity = 0.6
                row.swatch.layer?.shadowRadius = 7
                row.swatch.layer?.shadowOffset = .zero
            } else {
                row.swatch.layer?.shadowOpacity = 0
            }
            row.subtitle.stringValue = DeviceManager.lightSubtitle(entry.lightState, status: entry.status)
            row.toggle.state = entry.lightState.isOn ? .on : .off
        }

        // Update plug rows in place
        for entry in manager.plugs {
            guard let row = plugRows[entry.id] else { continue }
            let healthy = entry.status == .connected
            let isOn = entry.plugState.effectiveIsOn == true
            row.dot.layer?.backgroundColor = healthy
                ? (isOn ? D.statusOk.cgColor : D.textSecondary.cgColor)
                : D.statusWarn.cgColor
            row.subtitle.stringValue = DeviceManager.plugSubtitle(entry.plugState, status: entry.status)
            row.toggle.state = isOn ? .on : .off
        }
    }

    private func rebuildRows(for manager: DeviceManager) {
        lightsListStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        plugsListStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        lightRows.removeAll()
        plugRows.removeAll()

        let lights = manager.lights
        lightsSection?.isHidden = lights.isEmpty
        for entry in lights {
            let (card, swatch, subtitle, toggle) = makeLightRow(entry: entry)
            lightRows[entry.id] = (swatch, subtitle, toggle)
            lightsListStack.addArrangedSubview(card)
        }

        let plugs = manager.plugs
        plugsSection?.isHidden = plugs.isEmpty
        for entry in plugs {
            let (card, dot, subtitle, toggle) = makePlugRow(entry: entry)
            plugRows[entry.id] = (dot, subtitle, toggle)
            plugsListStack.addArrangedSubview(card)
        }
    }

    private func makeLightRow(entry: DeviceEntry) -> (NSView, NSView, NSTextField, NSSwitch) {
        let card = ClickableCardView(backgroundColor: D.control, cornerRadius: 14)
        let deviceID = entry.id
        card.onClick = { [weak self] in self?.onSelectLight?(deviceID) }
        card.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        card.heightAnchor.constraint(equalToConstant: 60).isActive = true

        let well = NSView()
        well.wantsLayer = true
        well.layer?.cornerRadius = 15
        well.layer?.backgroundColor = D.previewBg.cgColor
        well.layer?.borderWidth = 1
        well.layer?.borderColor = D.hairline.cgColor
        well.translatesAutoresizingMaskIntoConstraints = false

        let swatch = NSView()
        swatch.wantsLayer = true
        swatch.layer?.cornerRadius = 8
        swatch.layer?.masksToBounds = false
        swatch.translatesAutoresizingMaskIntoConstraints = false
        well.addSubview(swatch)

        let name = NSTextField(labelWithString: entry.name)
        name.font = D.font(14, .semibold)
        name.textColor = D.textPrimary
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false

        let subtitle = NSTextField(labelWithString: "")
        subtitle.font = D.tabularFont(11.5)
        subtitle.textColor = D.textSecondary
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.translatesAutoresizingMaskIntoConstraints = false

        let chev = NSImageView()
        chev.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        chev.contentTintColor = D.textSecondary.withAlphaComponent(0.7)
        chev.translatesAutoresizingMaskIntoConstraints = false

        let toggle = NSSwitch()
        toggle.identifier = NSUserInterfaceItemIdentifier(deviceID)
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(switchChanged(_:))
        toggle.setAccessibilityLabel("Toggle \(entry.name)")
        toggle.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(well)
        card.addSubview(name)
        card.addSubview(subtitle)
        card.addSubview(chev)
        card.addSubview(toggle)

        NSLayoutConstraint.activate([
            well.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            well.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            well.widthAnchor.constraint(equalToConstant: 30),
            well.heightAnchor.constraint(equalToConstant: 30),

            swatch.centerXAnchor.constraint(equalTo: well.centerXAnchor),
            swatch.centerYAnchor.constraint(equalTo: well.centerYAnchor),
            swatch.widthAnchor.constraint(equalToConstant: 16),
            swatch.heightAnchor.constraint(equalToConstant: 16),

            name.leadingAnchor.constraint(equalTo: well.trailingAnchor, constant: 11),
            name.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            name.trailingAnchor.constraint(lessThanOrEqualTo: chev.leadingAnchor, constant: -8),

            subtitle.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 2),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: chev.leadingAnchor, constant: -8),

            toggle.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            toggle.centerYAnchor.constraint(equalTo: card.centerYAnchor),

            chev.trailingAnchor.constraint(equalTo: toggle.leadingAnchor, constant: -8),
            chev.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        return (card, swatch, subtitle, toggle)
    }

    private func makePlugRow(entry: DeviceEntry) -> (NSView, NSView, NSTextField, NSSwitch) {
        let card = ClickableCardView(backgroundColor: D.control, cornerRadius: 14)
        let deviceID = entry.id
        card.onClick = { [weak self] in self?.onSelectPlug?(deviceID) }
        card.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        card.heightAnchor.constraint(equalToConstant: 60).isActive = true

        let well = NSView()
        well.wantsLayer = true
        well.layer?.cornerRadius = 9
        well.layer?.backgroundColor = D.previewBg.cgColor
        well.layer?.borderWidth = 1
        well.layer?.borderColor = D.hairline.cgColor
        well.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "powerplug.fill", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        icon.contentTintColor = D.textSecondary
        icon.translatesAutoresizingMaskIntoConstraints = false
        well.addSubview(icon)

        let name = NSTextField(labelWithString: entry.name)
        name.font = D.font(14, .semibold)
        name.textColor = D.textPrimary
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2.5
        dot.layer?.backgroundColor = D.statusOk.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false

        let subtitle = NSTextField(labelWithString: "")
        subtitle.font = D.tabularFont(11.5)
        subtitle.textColor = D.textSecondary
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.translatesAutoresizingMaskIntoConstraints = false

        let chev = NSImageView()
        chev.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        chev.contentTintColor = D.textSecondary.withAlphaComponent(0.7)
        chev.translatesAutoresizingMaskIntoConstraints = false

        let toggle = NSSwitch()
        toggle.identifier = NSUserInterfaceItemIdentifier(deviceID)
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(switchChanged(_:))
        toggle.setAccessibilityLabel("Toggle \(entry.name)")
        toggle.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(well)
        card.addSubview(name)
        card.addSubview(dot)
        card.addSubview(subtitle)
        card.addSubview(chev)
        card.addSubview(toggle)

        NSLayoutConstraint.activate([
            well.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            well.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            well.widthAnchor.constraint(equalToConstant: 30),
            well.heightAnchor.constraint(equalToConstant: 30),

            icon.centerXAnchor.constraint(equalTo: well.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: well.centerYAnchor),

            name.leadingAnchor.constraint(equalTo: well.trailingAnchor, constant: 11),
            name.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            name.trailingAnchor.constraint(lessThanOrEqualTo: chev.leadingAnchor, constant: -8),

            dot.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            dot.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 6),
            dot.widthAnchor.constraint(equalToConstant: 5),
            dot.heightAnchor.constraint(equalToConstant: 5),

            subtitle.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
            subtitle.centerYAnchor.constraint(equalTo: dot.centerYAnchor),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: chev.leadingAnchor, constant: -8),

            toggle.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            toggle.centerYAnchor.constraint(equalTo: card.centerYAnchor),

            chev.trailingAnchor.constraint(equalTo: toggle.leadingAnchor, constant: -8),
            chev.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        return (card, dot, subtitle, toggle)
    }

    @objc private func switchChanged(_ sender: NSSwitch) {
        guard let deviceID = sender.identifier?.rawValue else { return }
        onToggleDevice?(deviceID)
    }

    static func idealHeight(lightCount: Int, plugCount: Int) -> CGFloat {
        // pad 20 + header 44 + gap 16 + energy 112 + pad 20
        var h: CGFloat = 20 + 44 + 16 + 112 + 20
        if lightCount > 0 {
            h += 16 // stack gap
            h += 18 + 8 + CGFloat(lightCount * 60 + max(0, lightCount - 1) * 8)
        }
        if plugCount > 0 {
            h += 16 // stack gap
            h += 18 + 8 + CGFloat(plugCount * 60 + max(0, plugCount - 1) * 8)
        }
        return h
    }
}

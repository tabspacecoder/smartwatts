import AppKit
import Foundation
import TuyaKit

// MARK: - Smart Plug Detail View

@MainActor
final class PlugDetailView: NSView, CapsuleSegmentedDelegate {
    var onBack: (() -> Void)?
    var onTogglePower: ((String, Bool) -> Void)?
    var onSetCountdown: ((String, Int) -> Void)?

    private var currentDeviceID: String?
    private var selectedRange: EnergyRange = .hourly24

    private let stackView = NSStackView()
    private let nameLabel = NSTextField(labelWithString: "Smart Plug")
    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "Connected")
    private let powerSwitch = NSSwitch()

    private let powerValue = NSTextField(labelWithString: "--")
    private let powerActiveDot = NSView()
    private let todayValue = NSTextField(labelWithString: "--")
    private let voltageValue = NSTextField(labelWithString: "--")
    private let currentValue = NSTextField(labelWithString: "--")

    private let readoutLabel = NSTextField(labelWithString: "--")
    private let rangeToggle = CapsuleSegmentedControl()
    private let chartView = EnergyBarChartView()

    private let countdownValueLabel = NSTextField(labelWithString: "Off")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = D.surface.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 14
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: D.padding),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -D.padding),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: D.padding),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -D.padding),
            stackView.widthAnchor.constraint(equalToConstant: D.contentWidth),
        ])

        buildTopNav()
        buildHeader()
        buildTelemetryGrid()
        buildChartSection()
        buildCountdownRow()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildTopNav() {
        let back = BackPillButton(title: "Home") { [weak self] in self?.onBack?() }
        stackView.addArrangedSubview(back)
    }

    private func buildHeader() {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        header.heightAnchor.constraint(equalToConstant: 44).isActive = true

        nameLabel.font = D.font(15, .semibold)
        nameLabel.textColor = D.textPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = D.statusOk.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = D.tabularFont(12)
        statusLabel.textColor = D.textSecondary
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        powerSwitch.target = self
        powerSwitch.action = #selector(powerChanged(_:))
        powerSwitch.setAccessibilityLabel("Plug power")
        powerSwitch.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(nameLabel)
        header.addSubview(statusDot)
        header.addSubview(statusLabel)
        header.addSubview(powerSwitch)

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 2),
            nameLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: powerSwitch.leadingAnchor, constant: -10),
            statusDot.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 5),
            statusDot.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 5),
            powerSwitch.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            powerSwitch.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        stackView.addArrangedSubview(header)
    }

    private func buildTelemetryGrid() {
        let grid = NSView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        grid.heightAnchor.constraint(equalToConstant: 128).isActive = true

        let tileW = (D.contentWidth - 8) / 2
        let powerTile = makeTile(title: "Power", valueField: powerValue, showDot: powerActiveDot)
        let todayTile = makeTile(title: "Today", valueField: todayValue, showDot: nil)
        let voltageTile = makeTile(title: "Voltage", valueField: voltageValue, showDot: nil)
        let currentTile = makeTile(title: "Current", valueField: currentValue, showDot: nil)

        for tile in [powerTile, todayTile, voltageTile, currentTile] {
            grid.addSubview(tile)
        }

        NSLayoutConstraint.activate([
            powerTile.topAnchor.constraint(equalTo: grid.topAnchor),
            powerTile.leadingAnchor.constraint(equalTo: grid.leadingAnchor),
            powerTile.widthAnchor.constraint(equalToConstant: tileW),
            powerTile.heightAnchor.constraint(equalToConstant: 60),

            todayTile.topAnchor.constraint(equalTo: grid.topAnchor),
            todayTile.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            todayTile.widthAnchor.constraint(equalToConstant: tileW),
            todayTile.heightAnchor.constraint(equalToConstant: 60),

            voltageTile.bottomAnchor.constraint(equalTo: grid.bottomAnchor),
            voltageTile.leadingAnchor.constraint(equalTo: grid.leadingAnchor),
            voltageTile.widthAnchor.constraint(equalToConstant: tileW),
            voltageTile.heightAnchor.constraint(equalToConstant: 60),

            currentTile.bottomAnchor.constraint(equalTo: grid.bottomAnchor),
            currentTile.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            currentTile.widthAnchor.constraint(equalToConstant: tileW),
            currentTile.heightAnchor.constraint(equalToConstant: 60),
        ])

        stackView.addArrangedSubview(grid)
    }

    private func makeTile(title: String, valueField: NSTextField, showDot: NSView?) -> NSView {
        let tile = NSView()
        tile.wantsLayer = true
        tile.layer?.backgroundColor = D.previewBg.cgColor
        tile.layer?.cornerRadius = 14
        tile.layer?.borderWidth = 1
        tile.layer?.borderColor = D.hairline.cgColor
        tile.translatesAutoresizingMaskIntoConstraints = false

        let caption = NSTextField(labelWithString: title)
        caption.font = D.font(11.5, .medium)
        caption.textColor = D.textSecondary
        caption.translatesAutoresizingMaskIntoConstraints = false

        valueField.font = D.tabularFont(17, .semibold)
        valueField.textColor = D.textPrimary
        valueField.translatesAutoresizingMaskIntoConstraints = false

        tile.addSubview(caption)
        tile.addSubview(valueField)

        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: tile.topAnchor, constant: 10),
            caption.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 13),
            valueField.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 13),
            valueField.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -10),
        ])

        if let dot = showDot {
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.layer?.backgroundColor = D.statusOk.cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(dot)
            NSLayoutConstraint.activate([
                dot.centerYAnchor.constraint(equalTo: caption.centerYAnchor),
                dot.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -13),
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),
            ])
        }

        return tile
    }

    private func buildChartSection() {
        let section = NSView()
        section.translatesAutoresizingMaskIntoConstraints = false
        section.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let title = SectionLabel("Consumption")
        readoutLabel.font = D.tabularFont(12, .semibold)
        readoutLabel.textColor = D.textPrimary
        readoutLabel.translatesAutoresizingMaskIntoConstraints = false

        rangeToggle.titles = ["24h", "7d"]
        rangeToggle.fontSize = 11.5
        rangeToggle.selectedIndex = 0
        rangeToggle.delegate = self
        rangeToggle.translatesAutoresizingMaskIntoConstraints = false

        chartView.onSelectionChange = { [weak self] text in
            self?.readoutLabel.stringValue = text
        }

        section.addSubview(title)
        section.addSubview(readoutLabel)
        section.addSubview(rangeToggle)
        section.addSubview(chartView)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: section.topAnchor, constant: 2),
            title.leadingAnchor.constraint(equalTo: section.leadingAnchor),

            readoutLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            readoutLabel.leadingAnchor.constraint(equalTo: section.leadingAnchor),
            readoutLabel.trailingAnchor.constraint(lessThanOrEqualTo: rangeToggle.leadingAnchor, constant: -8),

            rangeToggle.trailingAnchor.constraint(equalTo: section.trailingAnchor),
            rangeToggle.centerYAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
            rangeToggle.widthAnchor.constraint(equalToConstant: 84),
            rangeToggle.heightAnchor.constraint(equalToConstant: 30),

            chartView.topAnchor.constraint(equalTo: readoutLabel.bottomAnchor, constant: 10),
            chartView.leadingAnchor.constraint(equalTo: section.leadingAnchor),
            chartView.trailingAnchor.constraint(equalTo: section.trailingAnchor),
            chartView.heightAnchor.constraint(equalToConstant: 168),
            chartView.bottomAnchor.constraint(equalTo: section.bottomAnchor),
        ])

        stackView.addArrangedSubview(section)
    }

    private func buildCountdownRow() {
        let row = ClickableCardView(backgroundColor: D.control, cornerRadius: 14)
        row.onClick = { [weak self, weak row] in
            guard let self, let row else { return }
            self.showCountdownMenu(relativeTo: row)
        }
        row.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        icon.contentTintColor = D.textSecondary
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: "Countdown")
        label.font = D.font(13, .medium)
        label.textColor = D.textSecondary
        label.translatesAutoresizingMaskIntoConstraints = false

        countdownValueLabel.font = D.tabularFont(13, .medium)
        countdownValueLabel.textColor = D.textPrimary
        countdownValueLabel.translatesAutoresizingMaskIntoConstraints = false

        let chev = NSImageView()
        chev.image = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)
        chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        chev.contentTintColor = D.textSecondary
        chev.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(icon)
        row.addSubview(label)
        row.addSubview(countdownValueLabel)
        row.addSubview(chev)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chev.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            chev.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            countdownValueLabel.trailingAnchor.constraint(equalTo: chev.leadingAnchor, constant: -6),
            countdownValueLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        stackView.addArrangedSubview(row)
    }

    func update(entry: DeviceEntry, energyStore: EnergyStore) {
        currentDeviceID = entry.id
        nameLabel.stringValue = entry.name

        let healthy = entry.status == .connected
        statusDot.layer?.backgroundColor = healthy ? D.statusOk.cgColor : D.statusWarn.cgColor
        statusLabel.stringValue = DeviceManager.plugHeaderSubtitle(entry.plugState, status: entry.status)

        let effectiveOn = entry.plugState.effectiveIsOn
        let isOn = effectiveOn == true
        powerSwitch.state = isOn ? .on : .off

        let watts = (effectiveOn != false) ? (entry.plugState.watts ?? 0) : 0
        powerValue.stringValue = entry.plugState.watts == nil && effectiveOn == nil
            ? "--"
            : DeviceManager.formatWatts(watts)
        powerActiveDot.isHidden = !(isOn && watts > 0.5)

        todayValue.stringValue = DeviceManager.formatKWh(energyStore.todayKWh(deviceIDs: [entry.id]))
        voltageValue.stringValue = DeviceManager.formatVolts(entry.plugState.volts)
        currentValue.stringValue = DeviceManager.formatCurrent(milliamps: effectiveOn != false ? entry.plugState.milliamps : 0)

        countdownValueLabel.stringValue = DeviceManager.formatCountdown(seconds: entry.plugState.countdownSeconds)

        rangeToggle.selectedIndex = selectedRange.rawValue
        let buckets = selectedRange == .hourly24
            ? energyStore.hourlyBuckets(deviceID: entry.id, hours: 24)
            : energyStore.dailyBuckets(deviceID: entry.id, days: 7)
        chartView.range = selectedRange
        chartView.buckets = buckets
        readoutLabel.stringValue = chartView.currentSelectionText()
    }

    func setRange(_ range: EnergyRange, entry: DeviceEntry, energyStore: EnergyStore) {
        selectedRange = range
        update(entry: entry, energyStore: energyStore)
    }

    func capsuleSegmented(_ control: CapsuleSegmentedControl, didSelect index: Int) {
        guard let next = EnergyRange(rawValue: index) else { return }
        selectedRange = next
        onRangeChanged?(next)
    }

    var onRangeChanged: ((EnergyRange) -> Void)?

    @objc private func powerChanged(_ sender: NSSwitch) {
        guard let id = currentDeviceID else { return }
        onTogglePower?(id, sender.state == .on)
    }

    private func showCountdownMenu(relativeTo view: NSView) {
        let menu = NSMenu()
        let options: [(String, Int)] = [
            ("Off", 0),
            ("15 min", 15 * 60),
            ("30 min", 30 * 60),
            ("1 hour", 3600),
            ("2 hours", 2 * 3600),
            ("4 hours", 4 * 3600),
        ]
        for (title, secs) in options {
            let item = NSMenuItem(title: title, action: #selector(countdownPicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = secs
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 10, y: view.bounds.height - 6), in: view)
    }

    @objc private func countdownPicked(_ sender: NSMenuItem) {
        guard let id = currentDeviceID, let secs = sender.representedObject as? Int else { return }
        onSetCountdown?(id, secs)
    }

    static func idealHeight() -> CGFloat {
        // pad 20 + back 26 + 14 + header 44 + 14 + grid 128 + 14 + chartSection(34+10+168=212) + 14 + countdown 44 + pad 20
        return 20 + 26 + 14 + 44 + 14 + 128 + 14 + 212 + 14 + 44 + 20
    }
}

// MARK: - All Plugs Combined Electricity View

@MainActor
final class AllEnergyView: NSView, CapsuleSegmentedDelegate {
    var onBack: (() -> Void)?
    var onSelectPlug: ((String) -> Void)?
    var onRangeChanged: ((EnergyRange) -> Void)?

    private var selectedRange: EnergyRange = .hourly24

    private let stackView = NSStackView()
    private let statusDot = NSView()
    private let subtitleLabel = NSTextField(labelWithString: "0 smart plugs")

    private let kpiLiveValue = NSTextField(labelWithString: "0.0 W")
    private let kpiTodayValue = NSTextField(labelWithString: "0.00 kWh")
    private let kpiPeakValue = NSTextField(labelWithString: "--")

    private let readoutLabel = NSTextField(labelWithString: "--")
    private let rangeToggle = CapsuleSegmentedControl()
    private let chartView = EnergyBarChartView()

    private let breakdownStack = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = D.surface.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 14
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: D.padding),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -D.padding),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: D.padding),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -D.padding),
            stackView.widthAnchor.constraint(equalToConstant: D.contentWidth),
        ])

        buildTopNav()
        buildHeader()
        buildKPIStrip()
        buildChartSection()
        buildByPlugSection()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildTopNav() {
        let back = BackPillButton(title: "Home") { [weak self] in self?.onBack?() }
        stackView.addArrangedSubview(back)
    }

    private func buildHeader() {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        header.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let title = NSTextField(labelWithString: "Electricity")
        title.font = D.font(15, .semibold)
        title.textColor = D.textPrimary
        title.translatesAutoresizingMaskIntoConstraints = false

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3
        statusDot.layer?.backgroundColor = D.statusOk.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = D.font(12)
        subtitleLabel.textColor = D.textSecondary
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(title)
        header.addSubview(statusDot)
        header.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: header.topAnchor, constant: 2),
            title.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusDot.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            statusDot.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),
            subtitleLabel.centerYAnchor.constraint(equalTo: statusDot.centerYAnchor),
            subtitleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 5),
        ])

        stackView.addArrangedSubview(header)
    }

    private func buildKPIStrip() {
        let strip = NSView()
        strip.wantsLayer = true
        strip.layer?.backgroundColor = D.previewBg.cgColor
        strip.layer?.cornerRadius = 14
        strip.layer?.borderWidth = 1
        strip.layer?.borderColor = D.hairline.cgColor
        strip.translatesAutoresizingMaskIntoConstraints = false
        strip.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        strip.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let col1 = makeKPIColumn(title: "Live draw", valueField: kpiLiveValue)
        let col2 = makeKPIColumn(title: "Today", valueField: kpiTodayValue)
        let col3 = makeKPIColumn(title: "Peak hour", valueField: kpiPeakValue)

        let div1 = NSView()
        div1.wantsLayer = true
        div1.layer?.backgroundColor = D.hairline.cgColor
        div1.translatesAutoresizingMaskIntoConstraints = false
        let div2 = NSView()
        div2.wantsLayer = true
        div2.layer?.backgroundColor = D.hairline.cgColor
        div2.translatesAutoresizingMaskIntoConstraints = false

        for v in [col1, col2, col3, div1, div2] {
            strip.addSubview(v)
        }

        let colW = (D.contentWidth - 2) / 3
        NSLayoutConstraint.activate([
            col1.leadingAnchor.constraint(equalTo: strip.leadingAnchor),
            col1.topAnchor.constraint(equalTo: strip.topAnchor),
            col1.bottomAnchor.constraint(equalTo: strip.bottomAnchor),
            col1.widthAnchor.constraint(equalToConstant: colW),

            div1.leadingAnchor.constraint(equalTo: col1.trailingAnchor),
            div1.widthAnchor.constraint(equalToConstant: 1),
            div1.topAnchor.constraint(equalTo: strip.topAnchor, constant: 12),
            div1.bottomAnchor.constraint(equalTo: strip.bottomAnchor, constant: -12),

            col2.leadingAnchor.constraint(equalTo: div1.trailingAnchor),
            col2.topAnchor.constraint(equalTo: strip.topAnchor),
            col2.bottomAnchor.constraint(equalTo: strip.bottomAnchor),
            col2.widthAnchor.constraint(equalToConstant: colW),

            div2.leadingAnchor.constraint(equalTo: col2.trailingAnchor),
            div2.widthAnchor.constraint(equalToConstant: 1),
            div2.topAnchor.constraint(equalTo: strip.topAnchor, constant: 12),
            div2.bottomAnchor.constraint(equalTo: strip.bottomAnchor, constant: -12),

            col3.leadingAnchor.constraint(equalTo: div2.trailingAnchor),
            col3.trailingAnchor.constraint(equalTo: strip.trailingAnchor),
            col3.topAnchor.constraint(equalTo: strip.topAnchor),
            col3.bottomAnchor.constraint(equalTo: strip.bottomAnchor),
        ])

        stackView.addArrangedSubview(strip)
    }

    private func makeKPIColumn(title: String, valueField: NSTextField) -> NSView {
        let col = NSView()
        col.translatesAutoresizingMaskIntoConstraints = false

        let caption = NSTextField(labelWithString: title)
        caption.font = D.font(11, .medium)
        caption.textColor = D.textSecondary
        caption.alignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false

        valueField.font = D.tabularFont(15, .semibold)
        valueField.textColor = D.textPrimary
        valueField.alignment = .center
        valueField.translatesAutoresizingMaskIntoConstraints = false

        col.addSubview(caption)
        col.addSubview(valueField)
        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: col.topAnchor, constant: 13),
            caption.centerXAnchor.constraint(equalTo: col.centerXAnchor),
            valueField.bottomAnchor.constraint(equalTo: col.bottomAnchor, constant: -13),
            valueField.centerXAnchor.constraint(equalTo: col.centerXAnchor),
        ])
        return col
    }

    private func buildChartSection() {
        let section = NSView()
        section.translatesAutoresizingMaskIntoConstraints = false
        section.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let title = SectionLabel("Combined Usage")
        readoutLabel.font = D.tabularFont(12, .semibold)
        readoutLabel.textColor = D.textPrimary
        readoutLabel.translatesAutoresizingMaskIntoConstraints = false

        rangeToggle.titles = ["24h", "7d"]
        rangeToggle.fontSize = 11.5
        rangeToggle.selectedIndex = 0
        rangeToggle.delegate = self
        rangeToggle.translatesAutoresizingMaskIntoConstraints = false

        chartView.onSelectionChange = { [weak self] text in
            self?.readoutLabel.stringValue = text
        }

        section.addSubview(title)
        section.addSubview(readoutLabel)
        section.addSubview(rangeToggle)
        section.addSubview(chartView)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: section.topAnchor, constant: 2),
            title.leadingAnchor.constraint(equalTo: section.leadingAnchor),

            readoutLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            readoutLabel.leadingAnchor.constraint(equalTo: section.leadingAnchor),
            readoutLabel.trailingAnchor.constraint(lessThanOrEqualTo: rangeToggle.leadingAnchor, constant: -8),

            rangeToggle.trailingAnchor.constraint(equalTo: section.trailingAnchor),
            rangeToggle.centerYAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
            rangeToggle.widthAnchor.constraint(equalToConstant: 84),
            rangeToggle.heightAnchor.constraint(equalToConstant: 30),

            chartView.topAnchor.constraint(equalTo: readoutLabel.bottomAnchor, constant: 10),
            chartView.leadingAnchor.constraint(equalTo: section.leadingAnchor),
            chartView.trailingAnchor.constraint(equalTo: section.trailingAnchor),
            chartView.heightAnchor.constraint(equalToConstant: 168),
            chartView.bottomAnchor.constraint(equalTo: section.bottomAnchor),
        ])

        stackView.addArrangedSubview(section)
    }

    private func buildByPlugSection() {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let label = SectionLabel("By Plug")
        breakdownStack.orientation = .vertical
        breakdownStack.alignment = .leading
        breakdownStack.spacing = 8
        breakdownStack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(label)
        container.addSubview(breakdownStack)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            breakdownStack.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 8),
            breakdownStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            breakdownStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            breakdownStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        stackView.addArrangedSubview(container)
    }

    func update(with manager: DeviceManager) {
        let plugs = manager.plugs
        let count = plugs.count
        if count == 0 {
            subtitleLabel.stringValue = "No smart plugs configured"
            statusDot.layer?.backgroundColor = D.statusWarn.cgColor
        } else {
            let offline = plugs.filter { $0.status != .connected }.count
            if offline == 0 {
                subtitleLabel.stringValue = "\(count) smart \(count == 1 ? "plug" : "plugs")"
                statusDot.layer?.backgroundColor = D.statusOk.cgColor
            } else {
                subtitleLabel.stringValue = "\(count) smart \(count == 1 ? "plug" : "plugs") · \(offline) offline"
                statusDot.layer?.backgroundColor = D.statusWarn.cgColor
            }
        }

        kpiLiveValue.stringValue = DeviceManager.formatWatts(manager.totalPlugWatts)
        let todayTotalKWh = manager.todayPlugKWh
        kpiTodayValue.stringValue = DeviceManager.formatKWh(todayTotalKWh)

        let hourly = manager.energyStore.hourlyBuckets(deviceIDs: manager.plugIDs, hours: 24)
        if let peakBucket = hourly.max(by: { $0.wh < $1.wh }), peakBucket.wh > 0 {
            let h = Calendar.current.component(.hour, from: peakBucket.periodStart)
            kpiPeakValue.stringValue = String(format: "%02d:00", h)
        } else {
            kpiPeakValue.stringValue = "--"
        }

        rangeToggle.selectedIndex = selectedRange.rawValue
        let buckets = selectedRange == .hourly24
            ? hourly
            : manager.energyStore.dailyBuckets(deviceIDs: manager.plugIDs, days: 7)
        chartView.range = selectedRange
        chartView.buckets = buckets
        readoutLabel.stringValue = chartView.currentSelectionText()

        // Rebuild By Plug rows
        breakdownStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let sorted = plugs.sorted {
            manager.todayKWh(for: $0.id) > manager.todayKWh(for: $1.id)
        }
        for (idx, entry) in sorted.enumerated() {
            let plugKWh = manager.todayKWh(for: entry.id)
            let share = todayTotalKWh > 0 ? min(1, plugKWh / todayTotalKWh) : 0
            let pct = Int((share * 100).rounded())
            let isOn = entry.plugState.effectiveIsOn
            let watts = (isOn != false) ? (entry.plugState.watts ?? 0) : 0
            let fillColor = idx == 0 ? D.statusOk : D.switchOn

            let card = ClickableCardView(backgroundColor: D.control, cornerRadius: 14)
            let deviceID = entry.id
            card.onClick = { [weak self] in self?.onSelectPlug?(deviceID) }
            card.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
            card.heightAnchor.constraint(equalToConstant: 68).isActive = true

            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.layer?.backgroundColor = fillColor.cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false

            let name = NSTextField(labelWithString: entry.name)
            name.font = D.font(13.5, .semibold)
            name.textColor = D.textPrimary
            name.translatesAutoresizingMaskIntoConstraints = false

            let wLabel = NSTextField(labelWithString: DeviceManager.formatWatts(watts))
            wLabel.font = D.tabularFont(13, .semibold)
            wLabel.textColor = D.textPrimary
            wLabel.translatesAutoresizingMaskIntoConstraints = false

            let bar = ProportionBarView()
            bar.fraction = share
            bar.fillColor = fillColor

            let sub = NSTextField(labelWithString: String(format: "%.2f kWh · %d%%", plugKWh, pct))
            sub.font = D.tabularFont(11.5)
            sub.textColor = D.textSecondary
            sub.translatesAutoresizingMaskIntoConstraints = false

            card.addSubview(dot)
            card.addSubview(name)
            card.addSubview(wLabel)
            card.addSubview(bar)
            card.addSubview(sub)

            NSLayoutConstraint.activate([
                dot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                dot.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),

                name.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 7),
                name.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

                wLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
                wLabel.centerYAnchor.constraint(equalTo: dot.centerYAnchor),

                bar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                bar.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
                bar.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 9),

                sub.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                sub.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 6),
            ])

            breakdownStack.addArrangedSubview(card)
        }
    }

    func capsuleSegmented(_ control: CapsuleSegmentedControl, didSelect index: Int) {
        guard let next = EnergyRange(rawValue: index) else { return }
        selectedRange = next
        onRangeChanged?(next)
    }

    static func idealHeight(plugCount: Int) -> CGFloat {
        // pad 20 + back 26 + 14 + header 44 + 14 + kpi 64 + 14 + chartSection(212) + 14 + byPlug(18+8+rows) + pad 20
        let rows = CGFloat(plugCount * 68 + max(0, plugCount - 1) * 8)
        return 20 + 26 + 14 + 44 + 14 + 64 + 14 + 212 + 14 + 26 + rows + 20
    }
}

import AppKit
import Foundation
import TuyaKit

/// SmartWatts - multi-device menu-bar popover built to ui_design/DESIGN.md &
/// ui_design/multi_device/MULTI_DEVICE_DESIGN.md (dark, 360 wide).
/// Pure AppKit (CLT Swift has no SwiftUI macro plugins).
@main
@MainActor
final class SmartWattsApp: NSObject, NSApplicationDelegate {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshots"), i + 1 < args.count {
            let outPath = args[i + 1]
            MainActor.assumeIsolated {
                Snapshot.renderBoth(to: outPath)
            }
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated { SmartWattsApp() }
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var deviceManager: DeviceManager!
    private var controller: PopoverController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SmartWattsShortcuts.updateAppShortcutParameters()
        deviceManager = DeviceManager()
        controller = PopoverController(
            deviceManager: deviceManager,
            statusUpdate: { [weak self] in self?.paintIcon() }
        )
        popover.contentViewController = controller
        popover.delegate = self
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentSize = NSSize(width: D.popoverWidth, height: controller?.idealHeight() ?? 484)

        // .transient is unreliable while our app is background: explicitly close on any
        // click outside our own windows (other apps, desktop, menu bar elsewhere).
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.popover.performClose(nil)
        }

        let button = statusItem.button!
        button.setAccessibilityLabel("SmartWatts")
        installRightClickMenu()
        paintIcon()
        button.target = self
        button.action = #selector(togglePopover(_:))
        deviceManager.start()
    }

    /// Right-click on the menu bar icon → quick toggles for all devices, rescan, open, quit.
    private func installRightClickMenu() {
        _ = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] ev in
            guard let self, let button = self.statusItem.button,
                  let win = button.window, ev.window === win else { return ev }
            let loc = win.convertPoint(fromScreen: NSEvent.mouseLocation)
            guard button.bounds.contains(loc) else { return ev }
            if self.popover.isShown { self.popover.performClose(self) }

            let menu = NSMenu()
            for entry in self.deviceManager.entries {
                let title: String
                let isOn: Bool
                switch entry.kind {
                case .light:
                    title = entry.name
                    isOn = entry.lightState.isOn
                case .plug:
                    isOn = entry.plugState.effectiveIsOn == true
                    if isOn, let w = entry.plugState.watts {
                        title = "\(entry.name) - \(String(format: "%.1f W", w))"
                    } else {
                        title = entry.name
                    }
                }
                let item = NSMenuItem(title: title, action: #selector(self.toggleDeviceFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = entry.id
                item.state = isOn ? .on : .off
                menu.addItem(item)
            }
            if !self.deviceManager.entries.isEmpty {
                menu.addItem(.separator())
            }
            let rescan = NSMenuItem(title: "Rescan Local Network", action: #selector(self.rescanFromMenu), keyEquivalent: "r")
            rescan.target = self
            menu.addItem(rescan)
            let open = NSMenuItem(title: "Open SmartWatts", action: #selector(self.togglePopover(_:)), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
            menu.addItem(.separator())
            let quit = NSMenuItem(title: "Quit SmartWatts", action: #selector(self.quitApp), keyEquivalent: "q")
            quit.target = self
            menu.addItem(quit)
            menu.popUp(positioning: nil, at: NSPoint(x: 2, y: win.frame.height), in: button)
            return nil
        }
    }

    @objc private func toggleDeviceFromMenu(_ sender: NSMenuItem) {
        guard let deviceID = sender.representedObject as? String else { return }
        deviceManager.togglePower(deviceID: deviceID)
        paintIcon()
    }

    @objc private func rescanFromMenu() {
        deviceManager.rescanLAN()
    }

    @objc func quitApp() {
        deviceManager.energyStore.flush()
        NSApp.terminate(nil)
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            controller?.popoverVisible = true
            deviceManager.connectAll()
            controller?.refreshCurrentRoute(animated: false)
        }
        controller?.popoverVisible = popover.isShown
    }

    private func paintIcon() {
        if let syncing = controller?.syncActive, syncing,
           let syncID = controller?.syncingLightID,
           let entry = deviceManager.entry(id: syncID),
           entry.lightState.isOn
        {
            statusItem.button?.image = MenuBarIcon.image(isOn: true, dotColour: nil, syncing: true)
            return
        }
        if let activeLight = deviceManager.lights.first(where: { $0.lightState.isOn }) {
            let dot = lightDisplayColour(activeLight.lightState)
            statusItem.button?.image = MenuBarIcon.image(isOn: true, dotColour: dot, syncing: false)
        } else if deviceManager.anyPlugOn {
            // Subtle green dot when lights are off and at least one plug is on
            statusItem.button?.image = MenuBarIcon.image(isOn: false, dotColour: D.statusOk, syncing: false)
        } else {
            statusItem.button?.image = MenuBarIcon.image(isOn: false, dotColour: nil, syncing: false)
        }
    }
}

// MARK: - Snapshot dev aid (2×2 contact sheet)

@MainActor
enum Snapshot {
    static func renderBoth(to path: String) {
        let preview = DeviceManager.makePreview()
        let lightID = preview.lights.first!.id
        let restPlugID = preview.plugs.first!.id

        func makePanel(_ route: PopoverRoute, configure: ((PopoverController) -> Void)? = nil) -> (NSView, NSSize) {
            let vc = PopoverController(deviceManager: preview, statusUpdate: {}, initialRoute: route)
            _ = vc.view
            configure?(vc)
            let h = vc.idealHeight()
            let size = NSSize(width: D.popoverWidth, height: h)
            vc.view.frame = NSRect(origin: .zero, size: size)
            vc.view.layoutSubtreeIfNeeded()
            return (vc.view, size)
        }

        let panels: [(String, NSView, NSSize)] = [
            ("Home Overview", { let p = makePanel(.overview); return p }()),
            ("Smart Plug Detail (24h)", { let p = makePanel(.plug(deviceID: restPlugID)); return p }()),
            ("All Plugs Electricity", { let p = makePanel(.allEnergy); return p }()),
            ("Light Detail (Color)", {
                let p = makePanel(.light(deviceID: lightID)) { vc in
                    vc.setSnapshotLightMode(.colour)
                }
                return p
            }()),
        ].map { ($0.0, $0.1.0, $0.1.1) }

        func bitmapOf(_ view: NSView, _ size: NSSize) -> NSImage? {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: NSRect(origin: .zero, size: size)) else { return nil }
            view.cacheDisplay(in: NSRect(origin: .zero, size: size), to: rep)
            guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
            return NSImage(data: data)
        }

        let pad: CGFloat = 24
        let labelH: CGFloat = 22
        let colW = D.popoverWidth
        let topRowH = max(panels[0].2.height, panels[1].2.height)
        let botRowH = max(panels[2].2.height, panels[3].2.height)
        let totalW = pad * 3 + colW * 2
        let totalH = pad * 3 + (labelH + topRowH) + (labelH + botRowH)

        let canvas = NSImage(size: NSSize(width: totalW, height: totalH))
        canvas.lockFocus()
        NSColor(hex: 0x070708).setFill()
        NSRect(x: 0, y: 0, width: totalW, height: totalH).fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: D.font(12, .semibold),
            .foregroundColor: D.textSecondary,
        ]

        let slots: [(CGFloat, CGFloat, CGFloat)] = [
            (pad, totalH - pad - labelH - topRowH, topRowH),                       // top-left
            (pad * 2 + colW, totalH - pad - labelH - topRowH, topRowH),            // top-right
            (pad, pad, botRowH),                                                   // bottom-left
            (pad * 2 + colW, pad, botRowH),                                        // bottom-right
        ]

        for (i, panel) in panels.enumerated() {
            let (title, v, size) = panel
            let (x, rowBottomY, rowH) = slots[i]

            // Draw caption above each panel
            let caption = NSAttributedString(string: title, attributes: titleAttrs)
            caption.draw(at: NSPoint(x: x + 4, y: rowBottomY + rowH + 6))

            // Draw panel top-aligned within its row
            let panelY = rowBottomY + (rowH - size.height)
            let rect = NSRect(x: x, y: panelY, width: size.width, height: size.height)
            let border = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
            NSGraphicsContext.current?.saveGraphicsState()
            border.addClip()
            bitmapOf(v, size)?.draw(in: rect)
            NSGraphicsContext.current?.restoreGraphicsState()
            D.hairline.setStroke()
            border.lineWidth = 1
            border.stroke()
        }

        canvas.unlockFocus()
        guard let tiff = canvas.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else { exit(2) }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Routes

enum PopoverRoute: Equatable {
    case overview
    case light(deviceID: String)
    case plug(deviceID: String)
    case allEnergy
}

// MARK: - Popover controller

@MainActor
final class PopoverController: NSViewController, CapsuleSegmentedDelegate, ColourWheelDelegate,
                               TempSliderDelegate, BrightnessDelegate, SceneDelegate {
    let deviceManager: DeviceManager
    private let statusUpdate: () -> Void
    private(set) var route: PopoverRoute

    // Route container views
    private let overviewView = OverviewView()
    private let plugDetailView = PlugDetailView()
    private let allEnergyView = AllEnergyView()
    private let lightDetailContainer = NSView()

    // Light Detail state & controls
    private var activeLightID: String?
    var uiState = LightUIState()
    private var stackView: NSStackView!
    private var lightTitleLabel: NSTextField?
    private var lightSwitcherChevron: NSImageView?
    private var lightTitleRow: NSView?
    private var modeToggle: CapsuleSegmentedControl?
    private var wheel: ColourWheelView?
    private var tempSlider: TempCapsuleSlider?
    private var brightnessSlider: BrightnessSlider?
    private var scenesStack: NSStackView?
    private var scenesContainer: NSView?
    private var wheelContainer: NSView?
    private var tempContainer: NSView?
    private var powerSwitch: NSSwitch?
    private var statusDot: NSView?
    private var statusLabel: NSTextField?
    private var paused = false
    private var cycleTask: Task<Void, Never>?
    private var cycleLightID: String?   // the light the animated scene is running on
    private var musicHeard = false

    // Screen mode
    private let engine = ScreenSyncEngine()
    enum Extraction: String, CaseIterable {
        case dominant, average, boosted
        var title: String { rawValue.capitalized }
        var blurb: String {
            switch self {
            case .dominant: "Picks the most vivid colour on screen."
            case .average: "The mean of all pixels. Stable, but mixed content can look grey."
            case .boosted: "The mean, pushed toward full saturation."
            }
        }
    }
    private(set) var syncActive = false
    private(set) var syncingLightID: String?
    private var extraction: Extraction {
        get { Extraction(rawValue: UserDefaults.standard.string(forKey: "screen.extraction") ?? "") ?? .dominant }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "screen.extraction") }
    }
    private var chosenDisplayID: CGDirectDisplayID? {
        get {
            let raw = UserDefaults.standard.string(forKey: "screen.displayID")
            if let raw, let id = CGDirectDisplayID(raw) { return id }
            return nil
        }
        set {
            if let newValue { UserDefaults.standard.set("\(newValue)", forKey: "screen.displayID") }
            else { UserDefaults.standard.removeObject(forKey: "screen.displayID") }
        }
    }
    private var lastSentRGB: RGB?
    private var screenBlock: NSView?
    private var thumbImageView: NSImageView?
    private var resultCircle: NSView?
    private var hexLabel: NSTextField?
    private var displayValueLabel: NSTextField?
    private var extractionValueLabel: NSTextField?
    private var syncDisplayId: CGDirectDisplayID? { chosenDisplayID }
    private var savedNonScreenState: (hue: Double, sat: Double, kelvin: Int, brightness: Double, sceneID: String?)?
    private var permissionPoller: Timer?
    private var statusLine: String = "Connecting…"

    /// Popover closed ⇒ skip preview bookkeeping (engine keeps syncing the bulb!).
    var popoverVisible = false

    private var activeLightEntry: DeviceEntry? {
        if let id = activeLightID, let entry = deviceManager.entry(id: id), entry.kind == .light {
            return entry
        }
        return deviceManager.lights.first
    }

    private var activeBridge: LightBridge? {
        activeLightEntry?.lightBridge
    }

    private var syncingBridge: LightBridge? {
        if let id = syncingLightID, let entry = deviceManager.entry(id: id) {
            return entry.lightBridge
        }
        return activeBridge
    }

    init(
        deviceManager: DeviceManager,
        statusUpdate: @escaping () -> Void,
        initialRoute: PopoverRoute = .overview
    ) {
        self.deviceManager = deviceManager
        self.statusUpdate = statusUpdate
        self.route = initialRoute
        let resolvedLightID: String?
        if case .light(let id) = initialRoute {
            resolvedLightID = id
        } else {
            resolvedLightID = deviceManager.lights.first?.id
        }
        self.activeLightID = resolvedLightID
        if let entry = deviceManager.lights.first(where: { $0.id == resolvedLightID }) {
            self.uiState = entry.lightState
        }
        super.init(nibName: nil, bundle: nil)

        deviceManager.onChange = { [weak self] in
            guard let self else { return }
            self.refreshCurrentRoute(animated: false)
            self.statusUpdate()
        }
        deviceManager.onLightEcho = { [weak self] deviceID, dps in
            self?.absorbLightEcho(deviceID: deviceID, dps: dps)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = D.surface.cgColor
        root.layer?.masksToBounds = true
        view = root

        // Wire overview callbacks
        overviewView.onOpenEnergy = { [weak self] in self?.navigate(to: .allEnergy) }
        overviewView.onSelectLight = { [weak self] id in self?.navigate(to: .light(deviceID: id)) }
        overviewView.onSelectPlug = { [weak self] id in self?.navigate(to: .plug(deviceID: id)) }
        overviewView.onToggleDevice = { [weak self] id in
            guard let self else { return }
            self.deviceManager.togglePower(deviceID: id)
            if self.syncActive, self.syncingLightID == id,
               let entry = self.deviceManager.entry(id: id), !entry.lightState.isOn
            {
                self.stopScreenSync(reason: "Light off")
            }
            self.statusUpdate()
        }
        overviewView.onRescan = { [weak self] in self?.deviceManager.rescanLAN() }

        // Wire plug detail callbacks
        plugDetailView.onBack = { [weak self] in self?.navigate(to: .overview) }
        plugDetailView.onTogglePower = { [weak self] id, isOn in
            self?.deviceManager.setPlugPower(deviceID: id, isOn: isOn)
        }
        plugDetailView.onSetCountdown = { [weak self] id, secs in
            self?.deviceManager.setPlugCountdown(deviceID: id, seconds: secs)
        }
        plugDetailView.onRangeChanged = { [weak self] _ in
            self?.refreshCurrentRoute(animated: false)
        }

        // Wire all-energy callbacks
        allEnergyView.onBack = { [weak self] in self?.navigate(to: .overview) }
        allEnergyView.onSelectPlug = { [weak self] id in self?.navigate(to: .plug(deviceID: id)) }
        allEnergyView.onRangeChanged = { [weak self] _ in
            self?.refreshCurrentRoute(animated: false)
        }

        // Build light detail view
        buildLightDetailView()

        if let main = NSScreen.main, let persisted = chosenDisplayID {
            let same = NSScreen.screens.first { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == persisted
            }
            displayValueLabel?.stringValue = same?.localizedName ?? main.localizedName
        }

        applyRouteVisibility()
        refreshCurrentRoute(animated: false)
    }

    // MARK: - Navigation

    private var mountedRouteView: NSView?

    func navigate(to next: PopoverRoute, animated: Bool = true) {
        route = next
        if case .light(let id) = next {
            activeLightID = id
            if let entry = deviceManager.entry(id: id) {
                uiState = entry.lightState
            }
        }
        applyRouteVisibility()
        refreshCurrentRoute(animated: animated)
    }

    func setSnapshotLightMode(_ mode: LightMode) {
        uiState.mode = mode
        uiState.isOn = true
        uiState.hue = 28
        uiState.saturation = 0.78
        uiState.brightness = 0.72
        uiState.sceneID = nil
        if let entry = activeLightEntry {
            entry.lightState = uiState
        }
        fillScenes()
        applyLightAll(animated: false)
    }

    private func applyRouteVisibility() {
        let target: NSView
        switch route {
        case .overview: target = overviewView
        case .plug: target = plugDetailView
        case .allEnergy: target = allEnergyView
        case .light: target = lightDetailContainer
        }
        if mountedRouteView === target { return }
        mountedRouteView?.removeFromSuperview()
        target.translatesAutoresizingMaskIntoConstraints = false
        target.isHidden = false
        view.addSubview(target)
        NSLayoutConstraint.activate([
            target.topAnchor.constraint(equalTo: view.topAnchor),
            target.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            target.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            target.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
        mountedRouteView = target
    }

    func refreshCurrentRoute(animated: Bool) {
        switch route {
        case .overview:
            overviewView.update(with: deviceManager)
        case .plug(let id):
            if let entry = deviceManager.entry(id: id) {
                plugDetailView.update(entry: entry, energyStore: deviceManager.energyStore)
            }
        case .allEnergy:
            allEnergyView.update(with: deviceManager)
        case .light(let id):
            if let entry = deviceManager.entry(id: id) {
                activeLightID = id
                uiState = entry.lightState
                lightTitleLabel?.stringValue = entry.name
                lightSwitcherChevron?.isHidden = deviceManager.lights.count <= 1
                updateLightStatusFromEntry(entry)
            }
            fillScenes()
            applyLightAll(animated: false)
        }
        updateSize(animated: animated)
    }

    private func updateLightStatusFromEntry(_ entry: DeviceEntry) {
        if syncActive && syncingLightID == entry.id && uiState.mode == .screen {
            setStatusLine("Following screen")
            return
        }
        switch entry.status {
        case .connected:
            let onMusic = cycleTask != nil && cycleLightID == entry.id && entry.lightState.sceneID == "music"
            setStatusLine(!onMusic ? "Connected" : musicHeard ? "Following music" : "Waiting for music")
        case .connecting: setStatusLine("Connecting…")
        case .searchingLAN: setStatusLine("Searching LAN…")
        case .unreachable: setStatusLine("Unreachable")
        }
    }

    // MARK: - Light echo absorption

    private func absorbLightEcho(deviceID: String, dps: DPS) {
        guard let entry = deviceManager.entry(id: deviceID), entry.kind == .light else { return }
        var s = BulbState()
        s.merge(dps)
        if syncActive && syncingLightID == deviceID && entry.lightState.mode == .screen {
            if let on = s.isOn { entry.lightState.isOn = on }
        } else {
            if let on = s.isOn { entry.lightState.isOn = on }
            if let m = s.mode { entry.lightState.mode = m == .colour ? .colour : .white }
            if let b = s.brightness { entry.lightState.brightness = Double(b) / 1000 }
            if let t = s.temperature { entry.lightState.kelvin = Kelvin.from(temperature: t) }
            if let c = s.colour {
                entry.lightState.hue = Double(c.h)
                entry.lightState.saturation = Double(c.s) / 1000
            }
            deviceManager.persistLightState(for: entry)
        }
        if case .light(let activeID) = route, activeID == deviceID {
            uiState = entry.lightState
            applyLightAll(animated: false)
        }
        statusUpdate()
    }

    // MARK: - Build Light Detail View

    private func buildLightDetailView() {
        lightDetailContainer.wantsLayer = true
        lightDetailContainer.layer?.backgroundColor = D.surface.cgColor
        lightDetailContainer.translatesAutoresizingMaskIntoConstraints = false

        stackView = NSStackView(views: [])
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 14
        stackView.translatesAutoresizingMaskIntoConstraints = false
        lightDetailContainer.addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: lightDetailContainer.topAnchor, constant: D.padding),
            stackView.bottomAnchor.constraint(equalTo: lightDetailContainer.bottomAnchor, constant: -D.padding),
            stackView.leadingAnchor.constraint(equalTo: lightDetailContainer.leadingAnchor, constant: D.padding),
            stackView.trailingAnchor.constraint(equalTo: lightDetailContainer.trailingAnchor, constant: -D.padding),
            stackView.widthAnchor.constraint(equalToConstant: D.contentWidth),
        ])

        let back = BackPillButton(title: "Home") { [weak self] in self?.navigate(to: .overview) }
        stackView.addArrangedSubview(back)

        buildLightHeader()
        buildModeToggle()
        buildModeContent()
        buildBrightness()
        buildScreenTab()
        buildScenes()
    }

    private func buildLightHeader() {
        let header = NSView()
        header.heightAnchor.constraint(equalToConstant: 44).isActive = true
        header.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true

        let titleRow = ClickableCardView(backgroundColor: .clear, hoverColor: .clear, cornerRadius: 6)
        titleRow.onClick = { [weak self] in
            guard let self, self.deviceManager.lights.count > 1, let row = self.lightTitleRow else { return }
            self.showLightSwitcherMenu(relativeTo: row)
        }
        lightTitleRow = titleRow

        let name = NSTextField(labelWithString: activeLightEntry?.name ?? "Light")
        name.font = D.font(15, .semibold)
        name.textColor = D.textPrimary
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false
        lightTitleLabel = name

        let switcher = NSImageView()
        switcher.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Switch light")
        switcher.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        switcher.contentTintColor = D.textSecondary
        switcher.isHidden = deviceManager.lights.count <= 1
        switcher.translatesAutoresizingMaskIntoConstraints = false
        lightSwitcherChevron = switcher

        titleRow.addSubview(name)
        titleRow.addSubview(switcher)
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: titleRow.leadingAnchor),
            name.topAnchor.constraint(equalTo: titleRow.topAnchor),
            name.bottomAnchor.constraint(equalTo: titleRow.bottomAnchor),
            switcher.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 5),
            switcher.centerYAnchor.constraint(equalTo: name.centerYAnchor),
            switcher.trailingAnchor.constraint(equalTo: titleRow.trailingAnchor),
        ])

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = D.statusOk.cgColor
        dot.layer?.cornerRadius = 3
        dot.translatesAutoresizingMaskIntoConstraints = false

        let sl = NSTextField(labelWithString: "Connecting…")
        sl.font = D.font(12)
        sl.textColor = D.textSecondary
        sl.translatesAutoresizingMaskIntoConstraints = false

        let sw = NSSwitch()
        sw.target = self
        sw.action = #selector(powerChanged(_:))
        sw.setAccessibilityLabel("Power")
        sw.translatesAutoresizingMaskIntoConstraints = false

        statusDot = dot
        statusLabel = sl
        powerSwitch = sw

        header.addSubview(titleRow)
        header.addSubview(dot)
        header.addSubview(sl)
        header.addSubview(sw)

        NSLayoutConstraint.activate([
            titleRow.topAnchor.constraint(equalTo: header.topAnchor, constant: 2),
            titleRow.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleRow.trailingAnchor.constraint(lessThanOrEqualTo: sw.leadingAnchor, constant: -10),
            dot.topAnchor.constraint(equalTo: titleRow.bottomAnchor, constant: 5),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            dot.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            sl.centerYAnchor.constraint(equalTo: dot.centerYAnchor),
            sl.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
            sw.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            sw.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        stackView.addArrangedSubview(header)
    }

    private func showLightSwitcherMenu(relativeTo view: NSView) {
        let menu = NSMenu()
        for light in deviceManager.lights {
            let item = NSMenuItem(title: light.name, action: #selector(lightSwitched(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = light.id
            item.state = (light.id == activeLightID) ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    @objc private func lightSwitched(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        navigate(to: .light(deviceID: id))
    }

    private func buildModeToggle() {
        let seg = CapsuleSegmentedControl()
        seg.titles = ["Color", "White", "Screen"]
        seg.delegate = self
        seg.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        seg.heightAnchor.constraint(equalToConstant: 40).isActive = true
        modeToggle = seg
        stackView.addArrangedSubview(seg)
    }

    private func buildModeContent() {
        let wContainer = NSView()
        let wheel = ColourWheelView()
        wheel.delegate = self
        wheel.translatesAutoresizingMaskIntoConstraints = false
        wContainer.addSubview(wheel)
        NSLayoutConstraint.activate([
            wheel.widthAnchor.constraint(equalToConstant: 240),
            wheel.heightAnchor.constraint(equalToConstant: 240),
            wheel.centerXAnchor.constraint(equalTo: wContainer.centerXAnchor),
            wContainer.widthAnchor.constraint(equalToConstant: D.contentWidth),
            wContainer.heightAnchor.constraint(equalToConstant: 240),
        ])
        self.wheel = wheel
        self.wheelContainer = wContainer
        stackView.addArrangedSubview(wContainer)

        let tContainer = NSView()
        let label = SectionLabel("Temperature")
        let sl = TempCapsuleSlider()
        sl.delegate = self
        for v in [label as NSView, sl as NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        tContainer.addSubview(label)
        tContainer.addSubview(sl)
        NSLayoutConstraint.activate([
            tContainer.widthAnchor.constraint(equalToConstant: D.contentWidth),
            label.topAnchor.constraint(equalTo: tContainer.topAnchor),
            label.leadingAnchor.constraint(equalTo: tContainer.leadingAnchor),
            sl.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
            sl.leadingAnchor.constraint(equalTo: tContainer.leadingAnchor),
            sl.trailingAnchor.constraint(equalTo: tContainer.trailingAnchor),
            sl.heightAnchor.constraint(equalToConstant: 84),
            tContainer.heightAnchor.constraint(equalToConstant: 108),
        ])
        self.tempSlider = sl
        self.tempContainer = tContainer
        stackView.addArrangedSubview(tContainer)
    }

    private func buildBrightness() {
        let container = NSView()
        let label = SectionLabel("Brightness")
        let value = ValueLabel()
        value.identifier = NSUserInterfaceItemIdentifier("brightnessValue")
        value.alignment = .right
        let bs = BrightnessSlider()
        bs.delegate = self
        for v in [label as NSView, value as NSView, bs as NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        container.addSubview(label)
        container.addSubview(value)
        container.addSubview(bs)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: D.contentWidth),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            value.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            value.widthAnchor.constraint(equalToConstant: 48),
            value.heightAnchor.constraint(equalToConstant: 16),
            value.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            bs.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
            bs.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bs.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bs.heightAnchor.constraint(equalToConstant: 44),
            container.heightAnchor.constraint(equalToConstant: 66),
        ])
        self.brightnessSlider = bs
        stackView.addArrangedSubview(container)
    }

    private func buildScreenTab() {
        let block = NSView()
        block.translatesAutoresizingMaskIntoConstraints = false
        screenBlock = block

        let preview = NSView()
        preview.wantsLayer = true
        preview.layer?.backgroundColor = D.previewBg.cgColor
        preview.layer?.borderColor = D.hairline.cgColor
        preview.layer?.borderWidth = 1
        preview.layer?.cornerRadius = 18
        preview.translatesAutoresizingMaskIntoConstraints = false
        block.addSubview(preview)

        let thumb = NSImageView()
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.translatesAutoresizingMaskIntoConstraints = false
        thumb.wantsLayer = true
        thumb.layer?.backgroundColor = NSColor(hex: 0x16161A).cgColor
        thumb.layer?.cornerRadius = 8
        thumb.layer?.masksToBounds = true
        preview.addSubview(thumb)
        thumbImageView = thumb

        let arrow = NSImageView()
        arrow.image = NSImage(systemSymbolName: "arrow.right", accessibilityDescription: "becomes")!
        arrow.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        arrow.contentTintColor = D.textSecondary
        arrow.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(arrow)

        let circle = NSView()
        circle.wantsLayer = true
        circle.layer?.cornerRadius = 26
        circle.layer?.backgroundColor = NSColor(white: 0.3, alpha: 1).cgColor
        circle.layer?.borderWidth = 1
        circle.layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        circle.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(circle)
        resultCircle = circle

        let hex = NSTextField(labelWithString: "#000000")
        hex.font = D.tabularFont(13, .medium)
        hex.textColor = D.textPrimary
        hex.alignment = .center
        hex.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(hex)
        hexLabel = hex

        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: block.topAnchor),
            preview.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            preview.heightAnchor.constraint(equalToConstant: 128),

            thumb.topAnchor.constraint(equalTo: preview.topAnchor, constant: 17),
            thumb.bottomAnchor.constraint(equalTo: preview.bottomAnchor, constant: -17),
            thumb.leadingAnchor.constraint(equalTo: preview.leadingAnchor, constant: 20),
            thumb.widthAnchor.constraint(equalToConstant: 150),

            arrow.centerYAnchor.constraint(equalTo: preview.centerYAnchor),
            arrow.centerXAnchor.constraint(equalTo: preview.centerXAnchor),

            circle.trailingAnchor.constraint(equalTo: preview.trailingAnchor, constant: -20),
            circle.centerYAnchor.constraint(equalTo: preview.centerYAnchor, constant: -8),
            circle.widthAnchor.constraint(equalToConstant: 52),
            circle.heightAnchor.constraint(equalToConstant: 52),

            hex.topAnchor.constraint(equalTo: circle.bottomAnchor, constant: 6),
            hex.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
        ])

        let displayRow = Self.makePickerRow(labelText: "Display", valueText: NSScreen.main?.localizedName ?? "Main")
        displayValueLabel = displayRow.value
        let displayRowView = displayRow.view
        displayRowView.translatesAutoresizingMaskIntoConstraints = false
        block.addSubview(displayRowView)
        NSLayoutConstraint.activate([
            displayRowView.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 10),
            displayRowView.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            displayRowView.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            displayRowView.heightAnchor.constraint(equalToConstant: 44),
        ])
        displayRowView.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showDisplayMenu(_:))))

        let modeRow = Self.makePickerRow(labelText: "Mode", valueText: extraction.title)
        extractionValueLabel = modeRow.value
        let modeRowView = modeRow.view
        modeRowView.translatesAutoresizingMaskIntoConstraints = false
        block.addSubview(modeRowView)
        NSLayoutConstraint.activate([
            modeRowView.topAnchor.constraint(equalTo: displayRowView.bottomAnchor, constant: 10),
            modeRowView.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            modeRowView.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            modeRowView.heightAnchor.constraint(equalToConstant: 44),
            modeRowView.bottomAnchor.constraint(equalTo: block.bottomAnchor),
        ])
        modeRowView.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showExtractionMenu(_:))))

        block.widthAnchor.constraint(equalToConstant: D.contentWidth).isActive = true
        stackView.addArrangedSubview(block)
    }

    private static func makePickerRow(labelText: String, valueText: String) -> (view: NSView, value: NSTextField) {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.backgroundColor = D.control.cgColor
        row.layer?.cornerRadius = 14
        let label = NSTextField(labelWithString: labelText)
        label.font = D.font(13)
        label.textColor = D.textSecondary
        let value = NSTextField(labelWithString: valueText)
        value.font = D.font(13, .medium)
        value.textColor = D.textPrimary
        value.lineBreakMode = .byTruncatingTail
        let chevron = NSImageView()
        chevron.image = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)!
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        chevron.contentTintColor = D.textSecondary
        for v in [label as NSView, value as NSView, chevron as NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        row.addSubview(label)
        row.addSubview(value)
        row.addSubview(chevron)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            value.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 8),
            value.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chevron.leadingAnchor.constraint(equalTo: value.trailingAnchor, constant: 6),
            chevron.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        row.setAccessibilityElement(true)
        return (row, value)
    }

    @objc private func showDisplayMenu(_ sender: NSClickGestureRecognizer) {
        let menu = NSMenu()
        let main = NSScreen.main
        var ordered = NSScreen.screens
        ordered.removeAll { $0 == main }
        if let main { ordered.insert(main, at: 0) }
        for (i, screen) in ordered.enumerated() {
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            let item = NSMenuItem(title: screen.localizedName, action: #selector(displayChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id ?? UInt32(i)
            item.state = (id == syncDisplayId || (syncDisplayId == nil && screen == main)) ? .on : .off
            menu.addItem(item)
        }
        guard let view = sender.view else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 10, y: view.bounds.height - 6), in: view)
    }

    @objc private func displayChosen(_ sender: NSMenuItem) {
        chosenDisplayID = sender.representedObject as? CGDirectDisplayID
        displayValueLabel?.stringValue = sender.title
        engine.setDisplay(chosenDisplayID)
        if syncActive { setStatusLine("Following screen") }
    }

    @objc private func showExtractionMenu(_ sender: NSClickGestureRecognizer) {
        let menu = NSMenu()
        for mode in Extraction.allCases {
            let item = NSMenuItem()
            item.attributedTitle = NSAttributedString(
                string: "\(mode.title) - \(mode.blurb)",
                attributes: [
                    .font: D.font(13, extraction == mode ? .semibold : .regular),
                    .foregroundColor: NSColor.textColor,
                ])
            item.target = self
            item.action = #selector(extractionChosen(_:))
            item.representedObject = mode
            item.state = extraction == mode ? .on : .off
            menu.addItem(item)
        }
        guard let view = sender.view else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 10, y: view.bounds.height - 6), in: view)
    }

    @objc private func extractionChosen(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? Extraction else { return }
        extraction = mode
        extractionValueLabel?.stringValue = mode.title
        if syncActive { setStatusLine("Following screen") }
    }

    // MARK: - Screen Sync Lifecycle

    func beginScreenSyncIfPermitted() {
        guard uiState.mode == .screen, uiState.isOn, let entry = activeLightEntry else { return }
        guard engine.preflightPermission() else {
            setStatusLine("Needs Screen Recording permission")
            engine.requestPermission()
            startPermissionPoll()
            return
        }
        permissionPoller?.invalidate()
        permissionPoller = nil
        guard !syncActive else { return }
        syncingLightID = entry.id
        entry.lightBridge.set(BulbCommand.power(true))
        uiState.isOn = true
        entry.lightState.isOn = true
        powerSwitch?.state = .on
        lastSentRGB = nil
        engine.setDisplay(chosenDisplayID)
        engine.onFrame = { [weak self] frame in self?.screenFrameArrived(frame) }
        engine.onStalled = { [weak self] in
            self?.setStatusLine("Restart SmartWatts to activate screen capture")
        }
        engine.start(displayID: chosenDisplayID)
        syncActive = true
        setStatusLine("Following screen")
        statusUpdate()
    }

    private func startPermissionPoll() {
        guard permissionPoller == nil else { return }
        permissionPoller = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.engine.preflightPermission() {
                    self.permissionPoller?.invalidate()
                    self.permissionPoller = nil
                    if self.uiState.mode == .screen, self.uiState.isOn {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    func stopScreenSync(reason: String) {
        guard syncActive else { return }
        engine.stop()
        permissionPoller?.invalidate()
        permissionPoller = nil
        syncActive = false
        syncingLightID = nil
        lastSentRGB = nil
        setStatusLine(reason)
        statusUpdate()
    }

    private func screenFrameArrived(_ frame: ScreenSyncEngine.Frame) {
        guard uiState.mode == .screen, syncActive else { return }

        let rgb: RGB
        if frame.meanBrightness < 0.035 {
            rgb = (14, 14, 16)
        } else {
            let raw: RGB
            switch extraction {
            case .dominant: raw = ScreenSyncEngine.extractDominant(frame.sample)
            case .average:  raw = ScreenSyncEngine.extractAverage(frame.sample)
            case .boosted:  raw = ScreenSyncEngine.extractBoosted(ScreenSyncEngine.extractAverage(frame.sample))
            }
            if let last = lastSentRGB {
                func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * 0.35 }
                rgb = (lerp(last.0, raw.0), lerp(last.1, raw.1), lerp(last.2, raw.2))
            } else {
                rgb = raw
            }
        }

        if let last = lastSentRGB, frame.meanBrightness >= 0.035, rgbDistance(last, rgb) < 2.0 {
            return
        }
        lastSentRGB = rgb
        engine.markActivity()

        // FIX: Send color payload to the bulb even when the popover is closed!
        let v: Int = frame.meanBrightness < 0.035
            ? 30
            : Int(min(1000, uiState.brightness * 1000))
        let hex = HSV(h: Int(hueOf(rgb)), s: Int(satOf(rgb) * 1000), v: v).hex
        let payload: DPS = [
            BulbDP.mode: .string("colour"),
            BulbDP.colour: .string(hex),
        ]
        syncingBridge?.set(payload)

        // Skip unnecessary UI updates while the popover is hidden
        guard popoverVisible, case .light(let activeID) = route, activeID == syncingLightID else { return }
        thumbImageView?.image = frame.thumbnail
        let colour = NSColor(
            calibratedRed: CGFloat(rgb.0 / 255),
            green: CGFloat(rgb.1 / 255),
            blue: CGFloat(rgb.2 / 255),
            alpha: 1
        )
        resultCircle?.layer?.backgroundColor = colour.cgColor
        resultCircle?.layer?.shadowColor = colour.cgColor
        resultCircle?.layer?.shadowOpacity = 0.55
        resultCircle?.layer?.shadowRadius = 14
        resultCircle?.layer?.masksToBounds = false
        hexLabel?.stringValue = String(
            format: "#%02X%02X%02X",
            Int(rgb.0.rounded()), Int(rgb.1.rounded()), Int(rgb.2.rounded())
        )
        hexLabel?.setAccessibilityLabel("Whole screen reduced to one colour, \(hexLabel?.stringValue ?? "")")
        brightnessSlider?.displayColour = colour
    }

    private func hueOf(_ rgb: RGB) -> Double {
        let mx = max(rgb.0, rgb.1, rgb.2), mn = min(rgb.0, rgb.1, rgb.2)
        let delta = mx - mn
        if delta <= 0 { return 0 }
        var h = 0.0
        if mx == rgb.0 { h = 60 * fmod((rgb.1 - rgb.2) / delta, 6) }
        else if mx == rgb.1 { h = 60 * ((rgb.2 - rgb.0) / delta + 2) }
        else { h = 60 * ((rgb.0 - rgb.1) / delta + 4) }
        return h < 0 ? h + 360 : h
    }

    private func satOf(_ rgb: RGB) -> Double {
        let mx = max(rgb.0, rgb.1, rgb.2)
        guard mx > 0 else { return 0 }
        return (mx - min(rgb.0, rgb.1, rgb.2)) / mx
    }

    private func buildScenes() {
        let container = NSView()
        let label = SectionLabel("Scenes")
        let grid = NSStackView(views: [])
        grid.orientation = .horizontal
        grid.alignment = .top
        grid.distribution = .fillEqually
        grid.spacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        container.addSubview(grid)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: D.contentWidth),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            grid.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 12),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            grid.heightAnchor.constraint(equalToConstant: 68),
            container.heightAnchor.constraint(equalToConstant: 98),
        ])
        self.scenesStack = grid
        self.scenesContainer = container
        stackView.addArrangedSubview(container)
        fillScenes()
    }

    private func sceneSet() -> [Scene] { uiState.mode == .colour ? Scene.colourScenes : Scene.whiteScenes }

    private func fillScenes() {
        scenesStack?.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // Six colour scenes only fit at their own widths; the four white ones share the row evenly.
        scenesStack?.distribution = sceneSet().count > 5 ? .equalSpacing : .fillEqually
        scenesStack?.spacing = sceneSet().count > 5 ? 0 : 8
        for scene in sceneSet() {
            let cell = SceneCell(scene: scene)
            cell.delegate = self
            scenesStack?.addArrangedSubview(cell)
        }
    }

    // MARK: - Apply Light State

    private func applyLightAll(animated: Bool) {
        paused = true
        modeToggle?.selectedIndex = uiState.mode.index
        wheelContainer?.isHidden = uiState.mode != .colour
        tempContainer?.isHidden = uiState.mode != .white
        scenesContainer?.isHidden = uiState.mode == .screen
        screenBlock?.isHidden = uiState.mode != .screen
        wheel?.hue = uiState.hue
        wheel?.saturation = uiState.saturation
        tempSlider?.kelvin = uiState.kelvin
        tempSlider?.setEndLabels(minValue: "2000K", maxValue: "6500K")
        brightnessSlider?.brightness = uiState.brightness
        lightDetailContainer.layoutSubtreeIfNeeded()
        brightnessSlider?.displayColour =
            uiState.mode == .screen
            ? (lastSentRGB.map {
                NSColor(calibratedRed: CGFloat($0.0 / 255), green: CGFloat($0.1 / 255), blue: CGFloat($0.2 / 255), alpha: 1)
            } ?? lightDisplayColour(uiState))
            : lightDisplayColour(uiState)
        powerSwitch?.state = uiState.isOn ? .on : .off
        brightnessValueLabel()?.stringValue = "\(Int(round(uiState.brightness * 100)))%"

        for case let cell as SceneCell in scenesStack?.arrangedSubviews ?? [] {
            cell.selected = matches(cell.scene)
        }
        dimControls()
        paused = false

        if let entry = activeLightEntry {
            entry.lightState = uiState
            deviceManager.persistLightState(for: entry)
        }
        updateSize(animated: animated)
        statusUpdate()
    }

    private func updateSize(animated: Bool) {
        let size = NSSize(width: D.popoverWidth, height: idealHeight())
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func commit(_ s: NSSize) {
            preferredContentSize = s
            if let popover = presentingPopover { popover.contentSize = s }
        }
        if animated && !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.allowsImplicitAnimation = true
                commit(size)
                view.layoutSubtreeIfNeeded()
            }
        } else {
            commit(size)
        }
    }

    var presentingPopover: NSPopover? {
        var responder: NSResponder? = view
        while let r = responder {
            if let p = r as? NSPopover { return p }
            responder = r.nextResponder
        }
        return nil
    }

    func idealHeight() -> CGFloat {
        switch route {
        case .overview:
            return OverviewView.idealHeight(
                lightCount: deviceManager.lights.count,
                plugCount: deviceManager.plugs.count
            )
        case .plug:
            return PlugDetailView.idealHeight()
        case .allEnergy:
            return AllEnergyView.idealHeight(plugCount: deviceManager.plugs.count)
        case .light:
            // pad 20 + back 26 + 14 + header 44 + 14 + toggle 40 + 14 + body + 14 + brightness 66 (+ 14 + scenes 98) + pad 20
            let body: CGFloat
            let withScenes: Bool
            switch uiState.mode {
            case .colour: body = 240; withScenes = true
            case .white: body = 108; withScenes = true
            case .screen: body = 128 + 10 + 44 + 10 + 44; withScenes = false
            }
            var total: CGFloat = 20 + 26 + 14 + 44 + 14 + 40 + 14 + body + 14 + 66 + 20
            if withScenes { total += 14 + 98 }
            return total
        }
    }

    private func brightnessValueLabel() -> NSTextField? {
        lightDetailContainer.findView(identifier: NSUserInterfaceItemIdentifier("brightnessValue")) as? NSTextField
    }

    private func setStatusLine(_ text: String) {
        statusLine = text
        statusLabel?.stringValue = text
        let healthy = ["Connected", "Following screen", "Following music"].contains(text)
        statusDot?.layer?.backgroundColor = healthy ? D.statusOk.cgColor : D.statusWarn.cgColor
    }

    private func dimControls() {
        // Keep back pill (index 0) and header (index 1) at full opacity
        stackView.arrangedSubviews.dropFirst(2).forEach {
            $0.alphaValue = uiState.isOn ? 1 : 0.4
        }
    }

    // MARK: - Light Actions

    @objc private func powerChanged(_ sender: NSSwitch) {
        uiState.isOn = sender.state == .on
        if let entry = activeLightEntry {
            entry.lightState.isOn = uiState.isOn
            deviceManager.persistLightState(for: entry)
            if !uiState.isOn, cycleLightID == entry.id { stopCycle() }
        }
        if uiState.mode == .screen {
            if uiState.isOn { beginScreenSyncIfPermitted() }
            else { stopScreenSync(reason: "Light off") }
        }
        activeBridge?.set(BulbCommand.power(uiState.isOn))
        applyLightAll(animated: true)
    }

    func capsuleSegmented(_ control: CapsuleSegmentedControl, didSelect index: Int) {
        stopCycle()
        let newMode: LightMode = (index == 0) ? .colour : (index == 1) ? .white : .screen
        guard newMode != uiState.mode else { return }

        if newMode == .screen {
            savedNonScreenState = (uiState.hue, uiState.saturation, uiState.kelvin, uiState.brightness, uiState.sceneID)
            uiState.mode = .screen
            fillScenes()
            applyLightAll(animated: true)
            beginScreenSyncIfPermitted()
            return
        }

        if uiState.mode == .screen {
            stopScreenSync(reason: "Connected")
            if let saved = savedNonScreenState {
                uiState.hue = saved.hue
                uiState.saturation = saved.sat
                uiState.kelvin = saved.kelvin
                uiState.brightness = saved.brightness
                uiState.sceneID = saved.sceneID
            }
        }
        uiState.mode = newMode
        sendModePayload()
        fillScenes()
        applyLightAll(animated: true)
    }

    private func sendModePayload() {
        if uiState.mode == .screen { return }
        if uiState.mode == .white {
            activeBridge?.set(BulbCommand.white(
                brightness: Int(uiState.brightness * 1000),
                temperature: Kelvin.toTemperature(uiState.kelvin)
            ))
        } else {
            activeBridge?.set(BulbCommand.colour(HSV(
                h: Int(uiState.hue),
                s: Int(uiState.saturation * 1000),
                v: Int(uiState.brightness * 1000)
            )))
        }
    }

    func colourWheel(_ wheel: ColourWheelView, didChangeHue hue: Double, saturation sat: Double) {
        uiState.hue = hue
        uiState.saturation = sat
        ensureOn()
        activeBridge?.sendCoalesced(BulbCommand.colour(HSV(
            h: Int(hue), s: Int(sat * 1000), v: Int(uiState.brightness * 1000)
        )))
        afterManualEdit()
    }

    func colourWheelDidEndDragging(_ wheel: ColourWheelView) { sendModePayload(); afterManualEdit() }

    func tempSlider(_ slider: TempCapsuleSlider, didChangeKelvin kelvin: Int) {
        uiState.kelvin = kelvin
        ensureOn()
        activeBridge?.sendCoalesced(BulbCommand.white(
            brightness: Int(uiState.brightness * 1000),
            temperature: Kelvin.toTemperature(kelvin)
        ))
        afterManualEdit()
    }

    func tempSliderDidEndDragging(_ slider: TempCapsuleSlider) {
        activeBridge?.set(BulbCommand.white(
            brightness: Int(uiState.brightness * 1000),
            temperature: Kelvin.toTemperature(uiState.kelvin)
        ))
        afterManualEdit()
    }

    func brightnessSlider(_ slider: BrightnessSlider, didChange brightness: Double) {
        uiState.brightness = brightness
        ensureOn()
        if uiState.mode == .screen {
            activeBridge?.set([BulbDP.brightness: .int(Int(brightness * 1000))])
        } else if uiState.mode == .white {
            activeBridge?.sendCoalesced([BulbDP.brightness: .int(Int(brightness * 1000))])
        } else {
            activeBridge?.sendCoalesced([
                BulbDP.colour: .string(HSV(h: Int(uiState.hue), s: Int(uiState.saturation * 1000), v: Int(brightness * 1000)).hex),
            ])
        }
        afterManualEdit()
    }

    func brightnessSliderDidEndDragging(_ slider: BrightnessSlider) { afterManualEdit() }

    private func startCycleIfSelected(_ scene: Scene) {
        cycleTask?.cancel()
        cycleTask = nil
        guard scene.cycle, uiState.sceneID == scene.id, uiState.isOn, uiState.mode == .colour else { return }
        if scene.id != "party" { startBeats(scene); return }
        cycleLightID = activeLightEntry?.id
        cycleTask = Task { [weak self] in
            var hue: Double = 0
            while !Task.isCancelled {
                guard let self,
                      self.uiState.sceneID == scene.id, self.uiState.isOn, self.uiState.mode == .colour
                else { return }
                self.activeBridge?.set(BulbCommand.colour(
                    HSV(h: Int(hue), s: 1000, v: Int(self.uiState.brightness * 1000))
                ))
                hue = hue.truncatingRemainder(dividingBy: 360) + 6
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    /// Disco keeps a steady beat; Music changes on the beat of whatever the Mac is playing and
    /// holds its colour when nothing is. Stays with the light it was started on, whichever page
    /// is open. Sends the colour datapoint only (the tap already set power and mode), so a beat
    /// that lands late can't switch the light back on.
    private func startBeats(_ scene: Scene) {
        guard let entry = activeLightEntry else { return }
        musicHeard = false
        cycleLightID = entry.id
        cycleTask = Task { [weak self] in
            // Without this, App Nap slows the loop once the popover closes.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: scene.name)
            let music = scene.id == "music" ? MusicListener() : nil
            music?.start()
            defer { music?.stop(); ProcessInfo.processInfo.endActivity(activity) }

            var disco = Disco()
            var lastChange = ContinuousClock.now
            while true {
                try? await Task.sleep(for: music == nil ? Disco.beat : .milliseconds(15))
                guard !Task.isCancelled, let self else { return }
                let light = entry.lightState
                guard light.sceneID == scene.id, light.isOn, light.mode == .colour else {
                    self.stopCycle() // switched off or changed from elsewhere
                    return
                }
                if let music {
                    let beat = music.takeBeat()
                    if music.hearsMusic != self.musicHeard {
                        self.musicHeard.toggle()
                        self.refreshLightStatus()
                    }
                    guard beat, lastChange.duration(to: .now) >= .seconds(BeatDetector.minGap) else { continue }
                    lastChange = .now
                }
                let colour = disco.next(brightness: Int(light.brightness * 1000))
                entry.lightBridge.set([BulbDP.colour: .string(colour.hex)])
            }
        }
    }

    private func stopCycle() {
        cycleTask?.cancel()
        cycleTask = nil
        cycleLightID = nil
        refreshLightStatus()
    }

    private func refreshLightStatus() {
        guard uiState.mode != .screen, let entry = activeLightEntry else { return }
        updateLightStatusFromEntry(entry)
    }

    func sceneWasTapped(_ scene: Scene) {
        uiState.mode = scene.mode
        uiState.hue = scene.hue
        uiState.saturation = scene.saturation
        uiState.kelvin = scene.kelvin
        uiState.brightness = scene.brightness
        uiState.sceneID = scene.id
        ensureOn()
        if uiState.mode == .white {
            activeBridge?.set(BulbCommand.white(
                brightness: Int(scene.brightness * 1000),
                temperature: Kelvin.toTemperature(scene.kelvin)
            ))
        } else {
            activeBridge?.set(BulbCommand.colour(HSV(
                h: Int(scene.hue), s: Int(scene.saturation * 1000), v: Int(scene.brightness * 1000)
            )))
        }
        if let entry = activeLightEntry { entry.lightState = uiState }
        startCycleIfSelected(scene) // before applying, so an animated scene shows as selected
        applyLightAll(animated: true)
        refreshLightStatus()
    }

    private func ensureOn() {
        guard !uiState.isOn else { return }
        uiState.isOn = true
        activeBridge?.set(BulbCommand.power(true))
        powerSwitch?.state = .on
        dimControls()
    }

    private func afterManualEdit() {
        cycleTask?.cancel()
        cycleTask = nil
        uiState.sceneID = matching()?.id
        for case let cell as SceneCell in scenesStack?.arrangedSubviews ?? [] {
            cell.selected = cell.scene.id == uiState.sceneID
        }
        brightnessSlider?.displayColour = lightDisplayColour(uiState)
        brightnessValueLabel()?.stringValue = "\(Int(round(uiState.brightness * 100)))%"
        if let entry = activeLightEntry {
            entry.lightState = uiState
            deviceManager.persistLightState(for: entry)
            if uiState.mode != .screen {
                updateLightStatusFromEntry(entry)
            }
        }
        statusUpdate()
        dimControls()
    }

    private func matching() -> Scene? {
        for scene in sceneSet() where !scene.cycle { // animated scenes have no fixed colour
            if scene.mode == .colour {
                if abs(uiState.hue - scene.hue) <= 6, abs(uiState.saturation - scene.saturation) <= 0.08 {
                    return scene
                }
            } else if abs(uiState.kelvin - scene.kelvin) <= 60, abs(uiState.brightness - scene.brightness) <= 0.03 {
                return scene
            }
        }
        return nil
    }

    private func matches(_ scene: Scene) -> Bool {
        guard scene.id == uiState.sceneID else { return false }
        return scene.cycle ? cycleTask != nil && cycleLightID == activeLightEntry?.id : matching()?.id == scene.id
    }
}

// MARK: - Small helpers

enum AutoLayoutForce {
    static func forceLayout(_ view: NSView, height: CGFloat) {
        view.frame = NSRect(origin: .zero, size: NSSize(width: D.popoverWidth, height: height))
        view.layoutSubtreeIfNeeded()
    }
}

extension NSView {
    func findView(identifier: NSUserInterfaceItemIdentifier) -> NSView? {
        if self.identifier == identifier { return self }
        for sub in subviews {
            if let found = sub.findView(identifier: identifier) { return found }
        }
        return nil
    }
}

extension SmartWattsApp: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        controller?.popoverVisible = false
    }
}

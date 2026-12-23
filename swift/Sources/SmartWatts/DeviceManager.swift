import AppKit
import Foundation
import TuyaKit

// MARK: - Connection status

enum DeviceConnectionStatus: Equatable {
    case connecting
    case connected
    case searchingLAN
    case unreachable

    var isHealthy: Bool { self == .connected }
}

// MARK: - Device bridge (throttled light commands)

final class LightBridge {
    private(set) var connection: TuyaConnection?
    private var lastSend = Date.distantPast
    private var pending: DPS?
    private var pendingTask: Task<Void, Never>?

    init(connection: TuyaConnection? = nil) {
        self.connection = connection
    }

    func updateConnection(_ newConnection: TuyaConnection?) {
        connection = newConnection
    }

    /// Drag-path sends: at most ~8/s (bulbs choke when flooded); final value on drag end.
    func sendCoalesced(_ dps: DPS, maxInterval: TimeInterval = 0.12) {
        pending = dps
        let elapsed = Date().timeIntervalSince(lastSend)
        if elapsed >= maxInterval {
            flushPending()
        } else if pendingTask == nil {
            let wait = maxInterval - elapsed
            pendingTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                await MainActor.run { [weak self] in
                    self?.flushPending()
                }
            }
        }
    }

    private func flushPending() {
        pendingTask?.cancel()
        pendingTask = nil
        guard let dps = pending else { return }
        pending = nil
        lastSend = Date()
        set(dps)
    }

    func set(_ dps: DPS) {
        guard let connection else { return }
        Task {
            do {
                try await connection.set(dps)
            } catch {
                try? await connection.connect()
                do { try await connection.set(dps) } catch {}
            }
        }
    }
}

// MARK: - Per-device runtime entry

@MainActor
final class DeviceEntry {
    var record: DeviceRecord
    var status: DeviceConnectionStatus
    var connection: TuyaConnection?
    var listenerTask: Task<Void, Never>?
    var lastUpdated: Date?

    // Light state & bridge
    var lightState: LightUIState
    let lightBridge: LightBridge

    // Plug state
    var plugState: PlugState

    init(
        record: DeviceRecord,
        status: DeviceConnectionStatus = .connecting,
        connection: TuyaConnection? = nil,
        lightState: LightUIState = LightUIState(),
        plugState: PlugState = PlugState()
    ) {
        self.record = record
        self.status = status
        self.connection = connection
        self.lightState = lightState
        self.lightBridge = LightBridge(connection: connection)
        self.plugState = plugState
    }

    var id: String { record.id }
    var name: String { record.name }
    var kind: DeviceKind { record.kind }
}

// MARK: - Device manager

@MainActor
final class DeviceManager {
    let energyStore: EnergyStore
    let isPreview: Bool
    private(set) var entries: [DeviceEntry] = []
    private(set) var isScanning = false

    /// Fired whenever any device's state, connection status, or energy samples update.
    var onChange: (() -> Void)?
    /// Optional hook for Screen Sync controller to filter echo overwrites on a specific light.
    var onLightEcho: ((_ deviceID: String, _ dps: DPS) -> Void)?

    private var started = false
    private var pollTask: Task<Void, Never>?
    private var discoveryLoopTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?

    init(records: [DeviceRecord]? = nil, energyStore: EnergyStore? = nil, isPreview: Bool = false) {
        self.isPreview = isPreview
        self.energyStore = energyStore ?? (isPreview ? EnergyStore(url: nil) : EnergyStore())
        let loaded = records ?? DeviceCatalog.load()
        let snapshotMode = isPreview || ProcessInfo.processInfo.arguments.contains("--snapshots")

        var seenLight = false
        self.entries = loaded.map { record in
            let initialStatus: DeviceConnectionStatus
            let conn: TuyaConnection?
            if snapshotMode {
                initialStatus = .connected
                conn = nil
            } else if let ip = record.ip, DeviceCatalog.isLANIPv4(ip) {
                conn = try? record.makeConnection()
                initialStatus = conn == nil ? .searchingLAN : .connecting
            } else {
                conn = nil
                initialStatus = .searchingLAN
            }

            let lightState: LightUIState
            if record.kind == .light {
                lightState = Self.loadLightState(for: record.id, isFirstLight: !seenLight, ignoreDefaults: snapshotMode)
                seenLight = true
            } else {
                lightState = LightUIState()
            }

            return DeviceEntry(
                record: record,
                status: initialStatus,
                connection: conn,
                lightState: lightState,
                plugState: PlugState()
            )
        }
    }

    // MARK: - Preview / Snapshot factory

    static func makePreview() -> DeviceManager {
        let lightRec = DeviceRecord(
            id: "preview-light-1",
            name: "Wipro Bulb 12.5W",
            key: "",
            category: "dj",
            productName: "Wipro Smart Bulb",
            ip: nil,
            version: "3.5",
            kind: .light
        )
        let restRec = DeviceRecord(
            id: "preview-plug-rest",
            name: "Rest all",
            key: "",
            category: "cz",
            productName: "Smart Plug 16A",
            ip: nil,
            version: "3.5",
            kind: .plug
        )
        let heaterRec = DeviceRecord(
            id: "preview-plug-heater",
            name: "Heater",
            key: "",
            category: "cz",
            productName: "Smart Plug 16A",
            ip: nil,
            version: "3.5",
            kind: .plug
        )
        let store = EnergyStore.makePreviewStore(plugIDs: [restRec.id, heaterRec.id])
        let mgr = DeviceManager(records: [lightRec, restRec, heaterRec], energyStore: store, isPreview: true)

        if let light = mgr.entry(id: lightRec.id) {
            light.status = .connected
            light.lightState = LightUIState(
                isOn: true,
                mode: .white,
                hue: 28,
                saturation: 0.78,
                kelvin: 6350,
                brightness: 0.90,
                sceneID: "focus"
            )
        }
        if let rest = mgr.entry(id: restRec.id) {
            rest.status = .connected
            rest.plugState = PlugState(
                isOn: true,
                watts: 77.7,
                volts: 235.0,
                milliamps: 515,
                countdownSeconds: 0,
                addEleWh: 840,
                fault: 0
            )
            rest.lastUpdated = Date()
        }
        if let heater = mgr.entry(id: heaterRec.id) {
            heater.status = .connected
            heater.plugState = PlugState(
                isOn: false,
                watts: 0.0,
                volts: 240.3,
                milliamps: 0,
                countdownSeconds: 0,
                addEleWh: 580,
                fault: 0
            )
            heater.lastUpdated = Date()
        }
        return mgr
    }

    // MARK: - Queries

    var lights: [DeviceEntry] { entries.filter { $0.kind == .light } }
    var plugs: [DeviceEntry] { entries.filter { $0.kind == .plug } }
    var plugIDs: [String] { plugs.map(\.id) }

    func entry(id: String) -> DeviceEntry? {
        entries.first { $0.id == id }
    }

    var totalPlugWatts: Double {
        plugs.reduce(0) { sum, entry in
            guard entry.plugState.isOn != false else { return sum }
            return sum + (entry.plugState.watts ?? 0)
        }
    }

    var todayPlugKWh: Double {
        energyStore.todayKWh(deviceIDs: plugIDs)
    }

    func todayKWh(for plugID: String) -> Double {
        energyStore.todayKWh(deviceIDs: [plugID])
    }

    var activeDeviceCount: Int {
        entries.reduce(0) { count, entry in
            switch entry.kind {
            case .light: return count + (entry.lightState.isOn ? 1 : 0)
            case .plug: return count + (entry.plugState.effectiveIsOn == true ? 1 : 0)
            }
        }
    }

    var anyLightOn: Bool {
        lights.contains { $0.lightState.isOn }
    }

    var anyPlugOn: Bool {
        plugs.contains { $0.plugState.effectiveIsOn == true }
    }

    var anySearchingOrUnreachable: Bool {
        entries.contains { $0.status == .searchingLAN || $0.status == .unreachable }
    }

    var allConnected: Bool {
        !entries.isEmpty && entries.allSatisfy { $0.status == .connected }
    }

    // MARK: - Persistence (per-device + legacy ui.* fallback for first light)

    private static func loadLightState(for deviceID: String, isFirstLight: Bool, ignoreDefaults: Bool) -> LightUIState {
        var state = LightUIState()
        guard !ignoreDefaults else { return state }
        let d = UserDefaults.standard
        let prefix = "ui.\(deviceID)."

        func string(_ key: String) -> String? {
            if let v = d.string(forKey: prefix + key) { return v }
            return isFirstLight ? d.string(forKey: "ui.\(key)") : nil
        }
        func double(_ key: String) -> Double? {
            if let v = d.object(forKey: prefix + key) as? Double { return v }
            return isFirstLight ? d.object(forKey: "ui.\(key)") as? Double : nil
        }
        func int(_ key: String) -> Int? {
            if let v = d.object(forKey: prefix + key) as? Int { return v }
            return isFirstLight ? d.object(forKey: "ui.\(key)") as? Int : nil
        }
        func bool(_ key: String) -> Bool? {
            if let v = d.object(forKey: prefix + key) as? Bool { return v }
            return isFirstLight ? d.object(forKey: "ui.\(key)") as? Bool : nil
        }

        if let raw = string("mode"), let mode = LightMode(rawValue: raw) {
            state.mode = mode
        }
        if let h = double("hue") { state.hue = h }
        if let s = double("sat") { state.saturation = s }
        if let k = int("kelvin") { state.kelvin = k }
        if let b = double("brightness") { state.brightness = b }
        if let on = bool("isOn") { state.isOn = on }
        return state
    }

    func persistLightState(for entry: DeviceEntry) {
        guard !isPreview, !ProcessInfo.processInfo.arguments.contains("--snapshots") else { return }
        guard entry.kind == .light else { return }
        let d = UserDefaults.standard
        let s = entry.lightState
        let prefix = "ui.\(entry.id)."
        d.set(s.mode.rawValue, forKey: prefix + "mode")
        d.set(s.hue, forKey: prefix + "hue")
        d.set(s.saturation, forKey: prefix + "sat")
        d.set(s.kelvin, forKey: prefix + "kelvin")
        d.set(s.brightness, forKey: prefix + "brightness")
        d.set(s.isOn, forKey: prefix + "isOn")

        // Mirror the first light to legacy ui.* keys for backward compatibility.
        if lights.first?.id == entry.id {
            d.set(s.mode.rawValue, forKey: "ui.mode")
            d.set(s.hue, forKey: "ui.hue")
            d.set(s.saturation, forKey: "ui.sat")
            d.set(s.kelvin, forKey: "ui.kelvin")
            d.set(s.brightness, forKey: "ui.brightness")
            d.set(s.isOn, forKey: "ui.isOn")
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        guard !isPreview, !ProcessInfo.processInfo.arguments.contains("--snapshots") else { return }

        installFlushObservers()
        connectAll()
        rescanLAN()
        startPlugPoller()
        startDiscoveryRetryLoop()
    }

    private func installFlushObservers() {
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.energyStore.flush()
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.energyStore.flush()
        }
    }

    func connectAll() {
        guard !isPreview, !ProcessInfo.processInfo.arguments.contains("--snapshots") else { return }
        for entry in entries {
            guard entry.connection != nil else { continue }
            connectAndQuery(entry)
        }
    }

    func connectAndQuery(_ entry: DeviceEntry) {
        guard !isPreview, !ProcessInfo.processInfo.arguments.contains("--snapshots") else { return }
        guard let conn = entry.connection else {
            entry.status = .searchingLAN
            onChange?()
            return
        }
        installListener(for: entry, connection: conn)
        Task { [weak self, weak entry] in
            guard let self, let entry else { return }
            do {
                try await conn.connect()
                try await conn.query()
                if entry.kind == .plug {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    try? await conn.updateDPS(PlugDP.allStatusIDs)
                }
                entry.status = .connected
                self.onChange?()
            } catch {
                // Retry once after a short cold-launch delay
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                do {
                    try await conn.connect()
                    try await conn.query()
                    if entry.kind == .plug {
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        try? await conn.updateDPS(PlugDP.allStatusIDs)
                    }
                    entry.status = .connected
                } catch {
                    if entry.status != .connected {
                        entry.status = entry.record.ip == nil ? .searchingLAN : .unreachable
                    }
                }
                self.onChange?()
            }
        }
    }

    private func installListener(for entry: DeviceEntry, connection: TuyaConnection) {
        entry.listenerTask?.cancel()
        entry.listenerTask = Task { [weak self, weak entry] in
            for await dps in connection.updates {
                guard let self, let entry else { return }
                guard !dps.isEmpty else { continue }
                self.absorb(dps: dps, for: entry)
            }
        }
    }

    private func absorb(dps: DPS, for entry: DeviceEntry) {
        entry.status = .connected
        entry.lastUpdated = Date()
        switch entry.kind {
        case .light:
            if let onLightEcho {
                onLightEcho(entry.id, dps)
            } else {
                var s = BulbState()
                s.merge(dps)
                if let on = s.isOn { entry.lightState.isOn = on }
                if let m = s.mode { entry.lightState.mode = m == .colour ? .colour : .white }
                if let b = s.brightness { entry.lightState.brightness = Double(b) / 1000.0 }
                if let t = s.temperature { entry.lightState.kelvin = Kelvin.from(temperature: t) }
                if let c = s.colour {
                    entry.lightState.hue = Double(c.h)
                    entry.lightState.saturation = Double(c.s) / 1000.0
                }
                persistLightState(for: entry)
            }
        case .plug:
            entry.plugState.merge(dps)
            if entry.plugState.isOn == false {
                energyStore.recordPowerSample(deviceID: entry.id, watts: 0)
            } else if let w = entry.plugState.watts {
                energyStore.recordPowerSample(deviceID: entry.id, watts: w)
            }
        }
        onChange?()
    }

    // MARK: - LAN Discovery

    func rescanLAN() {
        guard !isPreview, !ProcessInfo.processInfo.arguments.contains("--snapshots") else { return }
        guard !isScanning else { return }
        isScanning = true
        onChange?()

        Task { [weak self] in
            guard let self else { return }
            let knownIDs = Set(self.entries.map(\.id))
            _ = await TuyaDiscovery.scan(duration: 3.0) { discovered in
                guard knownIDs.contains(discovered.id) else { return }
                Task { @MainActor [weak self] in
                    self?.handleDiscovered(discovered)
                }
            }
            self.isScanning = false
            // Also retry any unreachable devices that already had a LAN IP
            for entry in self.entries where entry.status == .unreachable && entry.connection != nil {
                self.connectAndQuery(entry)
            }
            self.onChange?()
        }
    }

    private func handleDiscovered(_ discovered: DiscoveredDevice) {
        guard let entry = entry(id: discovered.id) else { return }
        guard DeviceCatalog.isLANIPv4(discovered.ip) else { return }
        let ipChanged = entry.record.ip != discovered.ip
        guard ipChanged || entry.connection == nil || entry.status != .connected else { return }

        entry.record.ip = discovered.ip
        DeviceCatalog.saveLANIP(discovered.ip, for: entry.id)

        if ipChanged || entry.connection == nil {
            entry.listenerTask?.cancel()
            entry.listenerTask = nil
            if let oldConn = entry.connection {
                Task { await oldConn.disconnect() }
            }
            entry.connection = try? entry.record.makeConnection()
            entry.lightBridge.updateConnection(entry.connection)
        }
        entry.status = .connecting
        onChange?()
        connectAndQuery(entry)
    }

    private func startDiscoveryRetryLoop() {
        discoveryLoopTask?.cancel()
        discoveryLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard let self else { return }
                if self.anySearchingOrUnreachable {
                    self.rescanLAN()
                }
            }
        }
    }

    // MARK: - 15-second Plug Energy Poller

    private func startPlugPoller() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self else { return }
                for entry in self.plugs where entry.status == .connected {
                    guard let conn = entry.connection else { continue }
                    Task {
                        try? await conn.updateDPS(PlugDP.allStatusIDs)
                    }
                }
            }
        }
    }

    // MARK: - Commands

    func setLightPower(deviceID: String, isOn: Bool) {
        guard let entry = entry(id: deviceID), entry.kind == .light else { return }
        entry.lightState.isOn = isOn
        persistLightState(for: entry)
        entry.lightBridge.set(BulbCommand.power(isOn))
        onChange?()
    }

    func setPlugPower(deviceID: String, isOn: Bool) {
        guard let entry = entry(id: deviceID), entry.kind == .plug else { return }
        entry.plugState.isOn = isOn
        if !isOn {
            entry.plugState.watts = 0
            energyStore.recordPowerSample(deviceID: entry.id, watts: 0)
        }
        onChange?()
        guard let conn = entry.connection else { return }
        Task {
            do {
                try await conn.set(PlugCommand.power(isOn))
                try? await Task.sleep(nanoseconds: 150_000_000)
                try? await conn.updateDPS(PlugDP.allStatusIDs)
            } catch {
                try? await conn.connect()
                try? await conn.set(PlugCommand.power(isOn))
            }
        }
    }

    func setPlugCountdown(deviceID: String, seconds: Int) {
        guard let entry = entry(id: deviceID), entry.kind == .plug else { return }
        let clamped = min(max(seconds, 0), 86400)
        entry.plugState.countdownSeconds = clamped
        onChange?()
        guard let conn = entry.connection else { return }
        Task {
            do {
                try await conn.set(PlugCommand.countdown(seconds: clamped))
            } catch {
                try? await conn.connect()
                try? await conn.set(PlugCommand.countdown(seconds: clamped))
            }
        }
    }

    func togglePower(deviceID: String) {
        guard let entry = entry(id: deviceID) else { return }
        switch entry.kind {
        case .light:
            setLightPower(deviceID: deviceID, isOn: !entry.lightState.isOn)
        case .plug:
            let next = !(entry.plugState.effectiveIsOn ?? false)
            setPlugPower(deviceID: deviceID, isOn: next)
        }
    }

    // MARK: - Formatting helpers

    static func formatWatts(_ watts: Double?) -> String {
        guard let watts else { return "--" }
        return String(format: "%.1f W", watts)
    }

    static func formatVolts(_ volts: Double?) -> String {
        guard let volts else { return "--" }
        return String(format: "%.1f V", volts)
    }

    static func formatKWh(_ kwh: Double) -> String {
        String(format: "%.2f kWh", kwh)
    }

    static func formatCurrent(milliamps: Int?) -> String {
        guard let ma = milliamps else { return "--" }
        if ma >= 1000 {
            return String(format: "%.2f A", Double(ma) / 1000.0)
        }
        return "\(ma) mA"
    }

    static func formatCountdown(seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "Off" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 && minutes > 0 {
            return "\(hours)h \(minutes)m left"
        } else if hours > 0 {
            return "\(hours)h left"
        } else {
            return "\(max(1, minutes))m left"
        }
    }

    static func lightSubtitle(_ state: LightUIState, status: DeviceConnectionStatus) -> String {
        if status == .searchingLAN { return "Searching LAN…" }
        if status == .unreachable { return "Unreachable" }
        guard state.isOn else { return "Off" }
        let pct = Int((state.brightness * 100).rounded())
        switch state.mode {
        case .white:
            return "White · \(pct)% · \(state.kelvin)K"
        case .colour:
            return "Color · \(pct)%"
        case .screen:
            return "Screen Sync · \(pct)%"
        }
    }

    static func plugSubtitle(_ state: PlugState, status: DeviceConnectionStatus) -> String {
        if status == .searchingLAN { return "Searching LAN…" }
        if status == .unreachable { return "Unreachable" }
        guard let effectiveOn = state.effectiveIsOn else {
            if let v = state.volts {
                return "Syncing… · \(String(format: "%.1f V", v))"
            }
            return status == .connecting ? "Connecting…" : "Syncing…"
        }
        guard effectiveOn else {
            if let v = state.volts {
                return "Off · \(String(format: "%.1f V", v))"
            }
            return "Off"
        }
        let w = state.watts ?? 0
        if w < 0.5 {
            return "Standby · \(String(format: "%.1f W", w))"
        }
        if let v = state.volts {
            return "\(String(format: "%.1f W", w)) · \(String(format: "%.1f V", v))"
        }
        return String(format: "%.1f W", w)
    }

    static func plugHeaderSubtitle(_ state: PlugState, status: DeviceConnectionStatus) -> String {
        switch status {
        case .searchingLAN: return "Searching LAN…"
        case .unreachable: return "Unreachable"
        case .connecting: return "Connecting…"
        case .connected:
            if let v = state.volts {
                return "Connected · \(String(format: "%.1f V", v))"
            }
            return "Connected"
        }
    }
}

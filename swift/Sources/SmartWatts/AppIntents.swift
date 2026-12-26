import AppIntents
import Foundation
import TuyaKit

// MARK: - Siri / Shortcuts support (macOS 14+ App Intents)
//
// Each intent is a one-shot LAN command through TuyaKit, so Siri works even when the
// menu-bar app isn't running. The app's persistent listener picks the new state up on
// its next open/query (the device is the source of truth).

@available(macOS 14, *)
private func resolveFirstLight() throws -> DeviceRecord {
    let devices = DeviceCatalog.load()
    if let light = devices.first(where: { $0.kind == .light }) {
        return light
    }
    if let cfg = try? BulbConfig.load() {
        return DeviceRecord(
            id: cfg.id,
            name: cfg.name,
            key: cfg.key,
            category: "dj",
            ip: cfg.ip,
            version: cfg.version ?? "3.5",
            kind: .light
        )
    }
    throw IntentError("No light configured - add devices to ~/.config/lightctl/devices.json or bulb.json")
}

@available(macOS 14, *)
private func withBulb(_ mutate: (TuyaConnection) async throws -> Void) async throws {
    let device = try resolveFirstLight()
    let conn = try device.makeConnection()
    defer { Task { await conn.disconnect() } }
    try await conn.connect()
    try await mutate(conn)
}

@available(macOS 14, *)
private func resolvePlug(named name: String) throws -> DeviceRecord {
    let plugs = DeviceCatalog.load().filter { $0.kind == .plug }
    guard !plugs.isEmpty else {
        throw IntentError("No smart plugs configured in ~/.config/lightctl/devices.json")
    }
    let query = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if query.isEmpty {
        return plugs[0]
    }
    if let exact = plugs.first(where: { $0.name.lowercased() == query }) {
        return exact
    }
    if let partial = plugs.first(where: { $0.name.lowercased().contains(query) }) {
        return partial
    }
    let names = plugs.map(\.name).joined(separator: ", ")
    throw IntentError("No smart plug named '\(name)'. Available plugs: \(names)")
}

@available(macOS 14, *)
private func withPlug(named name: String, _ mutate: (DeviceRecord, TuyaConnection) async throws -> Void) async throws {
    let plug = try resolvePlug(named: name)
    let conn = try plug.makeConnection()
    defer { Task { await conn.disconnect() } }
    try await conn.connect()
    try await mutate(plug, conn)
}

@available(macOS 14, *)
struct IntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: message) }
}

// MARK: - Light Intents

@available(macOS 14, *)
struct TurnOnLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On Light"
    static let description = IntentDescription("Turns your smart light on.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await withBulb { try await $0.set(BulbCommand.power(true)) }
        return .result(dialog: "Light is on")
    }
}

@available(macOS 14, *)
struct TurnOffLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Off Light"
    static let description = IntentDescription("Turns your smart light off.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await withBulb { try await $0.set(BulbCommand.power(false)) }
        return .result(dialog: "Light is off")
    }
}

@available(macOS 14, *)
struct ToggleLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Light"
    static let description = IntentDescription("Toggles your smart light.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let on = UserDefaults.standard.bool(forKey: "ui.isOn")
        try await withBulb { try await $0.set(BulbCommand.power(!on)) }
        return .result(dialog: !on ? IntentDialog("Light is on") : IntentDialog("Light is off"))
    }
}

@available(macOS 14, *)
struct SetLightBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Light Brightness"
    static let description = IntentDescription("Sets your smart light's brightness.")

    @Parameter(title: "Percent", inclusiveRange: (0, 100))
    var percent: Int

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await withBulb { try await $0.set([BulbDP.brightness: .int(percent * 10)]) }
        return .result(dialog: "Brightness set to \(percent)%")
    }
}

@available(macOS 14, *)
struct SetLightColourIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Light Colour"
    static let description = IntentDescription("Sets your smart light to a colour, e.g. red, warm, or a hex code.")

    @Parameter(title: "Colour")
    var colour: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let hex = try Self.resolve(colour)
        try await withBulb {
            try await $0.set([BulbDP.mode: .string("colour"), BulbDP.colour: .string(hex)])
        }
        return .result(dialog: "Light set to \(colour)")
    }

    static func resolve(_ input: String) throws -> String {
        let named: [String: (Int, Double, Double)] = [
            "red": (0, 1.0, 1.0), "green": (120, 1.0, 1.0), "blue": (230, 1.0, 1.0),
            "yellow": (55, 1.0, 1.0), "orange": (30, 1.0, 1.0), "pink": (330, 0.9, 1.0),
            "purple": (280, 0.9, 1.0), "cyan": (185, 1.0, 1.0), "teal": (170, 0.9, 0.9),
            "sky": (200, 0.8, 1.0), "warm": (36, 0.55, 1.0), "cool": (220, 0.35, 1.0),
            "deep blue": (240, 1.0, 0.85), "romantic": (349, 0.80, 0.75),
        ]
        let key = input.trimmingCharacters(in: .whitespaces).lowercased()
        if let hit = named[key] {
            return HSV(h: hit.0, s: Int(hit.1 * 1000), v: Int(hit.2 * 1000)).hex
        }
        if key.hasPrefix("#"), key.count == 7 {
            var value: UInt64 = 0
            Scanner(string: String(key.dropFirst())).scanHexInt64(&value)
            let rgb = HSV(r: Double((value >> 16) & 0xFF), g: Double((value >> 8) & 0xFF),
                          b: Double(value & 0xFF), brightness: 1000)
            return rgb.hex
        }
        throw IntentError("I don't know the colour \(input) - try red, green, blue, warm, or a #hex code")
    }
}

// MARK: - Smart Plug & Energy Intents

@available(macOS 14, *)
struct TurnOnPlugIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On Smart Plug"
    static let description = IntentDescription("Turns a configured smart plug on by name.")

    @Parameter(title: "Plug Name")
    var plugName: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var resolvedName = plugName
        try await withPlug(named: plugName) { plug, conn in
            resolvedName = plug.name
            try await conn.set(PlugCommand.power(true))
        }
        return .result(dialog: "\(resolvedName) is on")
    }
}

@available(macOS 14, *)
struct TurnOffPlugIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Off Smart Plug"
    static let description = IntentDescription("Turns a configured smart plug off by name.")

    @Parameter(title: "Plug Name")
    var plugName: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var resolvedName = plugName
        try await withPlug(named: plugName) { plug, conn in
            resolvedName = plug.name
            try await conn.set(PlugCommand.power(false))
        }
        return .result(dialog: "\(resolvedName) is off")
    }
}

@available(macOS 14, *)
struct GetElectricityUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Electricity Usage"
    static let description = IntentDescription("Reports today's recorded electricity usage across your smart plugs.")

    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let plugIDs = DeviceCatalog.load().filter { $0.kind == .plug }.map(\.id)
        let store = EnergyStore()
        let kwh = store.todayKWh(deviceIDs: plugIDs)
        let formatted = String(format: "%.2f kWh", kwh)
        return .result(value: kwh, dialog: "Today's usage across smart plugs is \(formatted).")
    }
}

// MARK: - Shortcuts Registration

@available(macOS 14, *)
struct SmartWattsShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TurnOnLightIntent(),
                    phrases: ["Turn on the \(.applicationName) light", "Turn on \(.applicationName) light"],
                    shortTitle: "Light On", systemImageName: "lightbulb")
        AppShortcut(intent: TurnOffLightIntent(),
                    phrases: ["Turn off the \(.applicationName) light", "Turn off \(.applicationName) light"],
                    shortTitle: "Light Off", systemImageName: "lightbulb.slash")
        AppShortcut(intent: ToggleLightIntent(),
                    phrases: ["Toggle the \(.applicationName) light"],
                    shortTitle: "Toggle Light", systemImageName: "switch.2")
        AppShortcut(intent: SetLightBrightnessIntent(),
                    phrases: ["Set \(.applicationName) light brightness"],
                    shortTitle: "Brightness", systemImageName: "sun.max")
        AppShortcut(intent: SetLightColourIntent(),
                    phrases: ["Set \(.applicationName) light colour"],
                    shortTitle: "Light Colour", systemImageName: "paintpalette")
        AppShortcut(intent: TurnOnPlugIntent(),
                    phrases: ["Turn on a \(.applicationName) plug"],
                    shortTitle: "Plug On", systemImageName: "powerplug.fill")
        AppShortcut(intent: TurnOffPlugIntent(),
                    phrases: ["Turn off a \(.applicationName) plug"],
                    shortTitle: "Plug Off", systemImageName: "powerplug")
        AppShortcut(intent: GetElectricityUsageIntent(),
                    phrases: ["Check \(.applicationName) electricity usage", "How much power did \(.applicationName) use today"],
                    shortTitle: "Electricity Usage", systemImageName: "bolt.fill")
    }
}

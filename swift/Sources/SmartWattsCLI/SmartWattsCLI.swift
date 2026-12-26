import Foundation
import TuyaKit

let usage = """
swctl: control Tuya lights & smart plugs over the LAN
(config: ~/.config/lightctl/devices.json, ~/Documents/Projects/lightctl/devices.json, or bulb.json)

  swctl devices                                      list configured lights & plugs
  swctl discover | rescan                            scan LAN (UDP) and cache device IPs

  swctl status [-d <name|id>]                        print light power, mode, brightness, warmth, colour
  swctl on | off | toggle [-d <name|id>]
  smartwatts warm | cool [-d <name|id>]                   warm (2800 K) / cool (6500 K) white at full brightness
  swctl white <kelvin|0-1000> [%] [-d <name|id>]     e.g. swctl white 3000K 70
  swctl colour <name|#rrggbb> [%] [-d <name|id>]     e.g. swctl colour red, swctl colour #ff6600 40
  swctl disco [seconds] [-d <name|id>]               jump between colours (default 30 s), then restore the light
  swctl natural [-d <name|id>]                       apply the Natural Light white for the current time
  swctl colours                                      list colour names

  swctl plug <name|id> [status | on | off | toggle]  read/control a smart plug with live W/V/mA
  swctl plug <name|id> countdown <minutes|off>       set or clear the plug countdown timer

  swctl energy [name|all] [--7d]                     show Today kWh and 24h (or 7d) energy chart
"""

let named: [String: Int] = [
    "red": 0, "coral": 10, "orange": 25, "amber": 40, "yellow": 55, "lime": 90, "green": 120,
    "mint": 150, "teal": 170, "cyan": 185, "sky": 200, "blue": 230, "indigo": 255, "purple": 275,
    "magenta": 300, "pink": 325, "rose": 345,
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func percent(_ s: String?) -> Int? {
    guard let s, let p = Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "%"))) else { return nil }
    return min(max(p, 1), 100) * 10
}

func describe(_ s: BulbState) -> String {
    var parts = ["power=\(s.isOn.map { $0 ? "on" : "off" } ?? "?")", "mode=\(s.mode?.rawValue ?? "?")"]
    if let b = s.brightness, let t = s.temperature {
        parts.append("white=\(Kelvin.from(temperature: t))K/\(b / 10)%")
    }
    if let c = s.colour { parts.append("colour=h\(c.h) s\(c.s / 10)% v\(c.v / 10)%") }
    return parts.joined(separator: "  ")
}

func formatCountdown(_ seconds: Int) -> String {
    if seconds <= 0 { return "off" }
    if seconds % 60 == 0 { return "\(seconds / 60)m" }
    if seconds > 60 { return "\(seconds / 60)m\(seconds % 60)s" }
    return "\(seconds)s"
}

func describe(_ s: PlugState) -> String {
    var parts = ["power=\(s.isOn.map { $0 ? "on" : "off" } ?? "?")"]
    if let w = s.watts { parts.append(String(format: "%.1fW", w)) }
    if let v = s.volts { parts.append(String(format: "%.1fV", v)) }
    if let ma = s.milliamps { parts.append("\(ma)mA") }
    if let c = s.countdownSeconds { parts.append("countdown=\(formatCountdown(c))") }
    if let e = s.addEleWh { parts.append(String(format: "addEle=%.0fWh", e)) }
    if let f = s.fault, f != 0 { parts.append("fault=\(f)") }
    return parts.joined(separator: "  ")
}

func extractDeviceFlag(from args: inout [String]) -> String? {
    var selected: String?
    var kept: [String] = []
    var i = 0
    while i < args.count {
        let arg = args[i]
        if arg == "--device" || arg == "-d" {
            guard i + 1 < args.count else { fail("missing value for \(arg)") }
            selected = args[i + 1]
            i += 2
            continue
        }
        if arg.hasPrefix("--device=") {
            selected = String(arg.dropFirst("--device=".count))
            i += 1
            continue
        }
        kept.append(arg)
        i += 1
    }
    args = kept
    return selected
}

func matchDevice(_ query: String, in devices: [DeviceRecord]) -> DeviceRecord? {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !q.isEmpty else { return nil }
    if let exactID = devices.first(where: { $0.id.lowercased() == q }) { return exactID }
    if let exactName = devices.first(where: { $0.name.lowercased() == q }) { return exactName }
    return devices.first(where: {
        $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q)
    })
}

func printDevices() {
    let devices = DeviceCatalog.load()
    if devices.isEmpty {
        print("No devices configured.")
        return
    }
    let nameWidth = max(4, devices.map(\.name.count).max() ?? 4)
    let idWidth = max(2, devices.map(\.id.count).max() ?? 2)
    for d in devices {
        let paddedName = d.name.padding(toLength: nameWidth, withPad: " ", startingAt: 0)
        let paddedKind = d.kind.rawValue.padding(toLength: 5, withPad: " ", startingAt: 0)
        let paddedID = d.id.padding(toLength: idWidth, withPad: " ", startingAt: 0)
        let ipText = d.ip ?? "searching-lan"
        print("\(paddedName)  \(paddedKind)  \(paddedID)  \(ipText)")
    }
}

func runDiscover() async {
    let configured = DeviceCatalog.load()
    let byID = Dictionary(uniqueKeysWithValues: configured.map { ($0.id, $0) })
    print("Scanning LAN for Tuya devices (3.5s)...")
    let found = await TuyaDiscovery.scan(duration: 3.5)
    if found.isEmpty {
        print("No Tuya devices discovered.")
        return
    }
    for dev in found.values.sorted(by: { $0.ip < $1.ip || ($0.ip == $1.ip && $0.id < $1.id) }) {
        DeviceCatalog.saveLANIP(dev.ip, for: dev.id)
        let matched = byID[dev.id]?.name ?? "unconfigured"
        print("\(dev.id)  \(dev.ip)  v\(dev.version)  \(matched)")
    }
}

func runPlug(args: [String]) async {
    guard let query = args.first else {
        fail("usage: swctl plug <name|id> [status | on | off | toggle | countdown <minutes|off>]")
    }
    let plugs = DeviceCatalog.load().filter { $0.kind == .plug }
    guard let plug = matchDevice(query, in: plugs) else {
        fail("No smart plug matching '\(query)'. Try: swctl devices")
    }

    let action = args.count > 1 ? args[1].lowercased() : "status"
    let conn: TuyaConnection
    do {
        conn = try plug.makeConnection()
    } catch {
        fail("swctl: cannot connect to plug '\(plug.name)' (\(plug.ip ?? "searching-lan")): \(error)")
    }

    do {
        var command: DPS?
        switch action {
        case "status":
            break
        case "on":
            command = PlugCommand.power(true)
        case "off":
            command = PlugCommand.power(false)
        case "toggle":
            var s = PlugState()
            s.merge(try await conn.status())
            command = PlugCommand.power(!(s.isOn ?? false))
        case "countdown":
            guard args.count > 2 else {
                fail("usage: swctl plug <name|id> countdown <minutes|off>")
            }
            let raw = args[2].lowercased()
            let seconds: Int
            if raw == "off" || raw == "0" {
                seconds = 0
            } else if let minutes = Int(raw), minutes >= 0 {
                seconds = min(minutes * 60, 86400)
            } else {
                fail("invalid countdown '\(args[2])'; use whole minutes or 'off'")
            }
            command = PlugCommand.countdown(seconds: seconds)
        default:
            fail("usage: swctl plug <name|id> [status | on | off | toggle | countdown <minutes|off>]")
        }

        if let command {
            try await conn.set(command)
        }
        try? await conn.updateDPS(PlugDP.allStatusIDs)
        var state = PlugState()
        state.merge(try await conn.status())
        print("\(plug.name)  \(describe(state))")
        await conn.disconnect()
    } catch {
        await conn.disconnect()
        fail("swctl: \(error)")
    }
}

func runEnergy(args: [String]) {
    let sevenDay = args.contains("--7d")
    let targetArg = args.first(where: { $0 != "--7d" })

    let plugs = DeviceCatalog.load().filter { $0.kind == .plug }
    let title: String
    let deviceIDs: [String]

    if let targetArg, targetArg.lowercased() != "all" {
        guard let plug = matchDevice(targetArg, in: plugs) else {
            fail("No smart plug matching '\(targetArg)'. Try: swctl devices")
        }
        title = plug.name
        deviceIDs = [plug.id]
    } else {
        title = "All Plugs"
        deviceIDs = plugs.map(\.id)
    }

    let store = EnergyStore()
    let todayKWh = store.todayKWh(deviceIDs: deviceIDs)
    print(String(format: "%@ - Today: %.2f kWh", title, todayKWh))

    let buckets = sevenDay
        ? store.dailyBuckets(deviceIDs: deviceIDs, days: 7)
        : store.hourlyBuckets(deviceIDs: deviceIDs, hours: 24)

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = sevenDay ? "EEE dd" : "HH:00"

    let maxWh = buckets.map(\.wh).max() ?? 0
    let barWidth = 24
    for bucket in buckets {
        let label = formatter.string(from: bucket.periodStart)
        let filled = maxWh > 0 ? Int(((bucket.wh / maxWh) * Double(barWidth)).rounded()) : 0
        let bar: String
        if filled > 0 {
            bar = String(repeating: "█", count: min(filled, barWidth))
                + String(repeating: " ", count: max(0, barWidth - filled))
        } else {
            bar = "·" + String(repeating: " ", count: barWidth - 1)
        }
        print(String(format: "%@  %@  %.3f kWh", label, bar, bucket.kwh))
    }
}

func resolveLightConnection(deviceQuery: String?) throws -> TuyaConnection {
    let devices = DeviceCatalog.load()
    if !devices.isEmpty {
        let lights = devices.filter { $0.kind == .light }
        if let deviceQuery {
            guard let chosen = matchDevice(deviceQuery, in: lights) else {
                fail("No light matching '\(deviceQuery)'. Try: swctl devices")
            }
            return try chosen.makeConnection()
        }
        if let firstLight = lights.first {
            return try firstLight.makeConnection()
        }
        fail("No lights found in device catalog. Try: swctl devices")
    }

    let config: BulbConfig
    do { config = try BulbConfig.load() } catch {
        fail("No bulb config at \(BulbConfig.defaultURL.path).")
    }
    return try config.makeConnection()
}

@main
struct SmartWattsCLI {
    static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        let deviceQuery = extractDeviceFlag(from: &args)
        guard let verb = args.first?.lowercased() else { print(usage); return }
        args.removeFirst()
        if verb == "colours" || verb == "colors" {
            print(named.sorted { $0.value < $1.value }.map(\.key).joined(separator: " ")); return
        }
        if ["-h", "--help", "help"].contains(verb) { print(usage); return }

        switch verb {
        case "devices":
            printDevices()
            return
        case "discover", "rescan":
            await runDiscover()
            return
        case "plug":
            await runPlug(args: args)
            return
        case "energy":
            runEnergy(args: args)
            return
        default:
            break
        }

        do {
            let bulb = try resolveLightConnection(deviceQuery: deviceQuery)
            var command: DPS?
            switch verb {
            case "status": break
            case "on": command = BulbCommand.power(true)
            case "off": command = BulbCommand.power(false)
            case "toggle":
                var s = BulbState(); s.merge(try await bulb.status())
                command = BulbCommand.power(!(s.isOn ?? false))
            case "warm":
                command = BulbCommand.white(brightness: 1000, temperature: Kelvin.toTemperature(2800))
            case "cool":
                command = BulbCommand.white(brightness: 1000, temperature: Kelvin.toTemperature(6500))
            case "white":
                guard let raw = args.first?.uppercased() else { fail("usage: swctl white <kelvin|0-1000> [%]") }
                let temp = raw.hasSuffix("K") ? Kelvin.toTemperature(Int(raw.dropLast()) ?? 3000) : (Int(raw) ?? 100)
                command = BulbCommand.white(brightness: percent(args.dropFirst().first) ?? 1000, temperature: temp)
            case "colour", "color":
                guard let raw = args.first?.lowercased() else { fail("usage: swctl colour <name|#rrggbb> [%]") }
                let v = percent(args.dropFirst().first) ?? 1000
                let hsv: HSV
                if let h = named[raw] {
                    hsv = HSV(h: h, s: 1000, v: v)
                } else if raw.hasPrefix("#"), raw.count == 7, let n = Int(raw.dropFirst(), radix: 16) {
                    hsv = HSV(r: Double(n >> 16 & 0xFF), g: Double(n >> 8 & 0xFF), b: Double(n & 0xFF), brightness: v)
                } else {
                    fail("unknown colour '\(raw)'; try: swctl colours")
                }
                command = BulbCommand.colour(hsv)
            case "disco":
                let seconds = args.first.map { Int($0) ?? 0 } ?? 30
                guard (1...3600).contains(seconds) else {
                    fail("usage: swctl disco [seconds]")
                }
                var before = BulbState(); before.merge(try await bulb.status())
                var disco = Disco()
                try await bulb.set(BulbCommand.colour(disco.next(brightness: 1000)))
                for _ in 1..<(seconds * 2) {
                    try await Task.sleep(for: Disco.beat)
                    try await bulb.set([BulbDP.colour: .string(disco.next(brightness: 1000).hex)])
                }
                try await Task.sleep(for: Disco.beat)
                // Put back the colour, then the white values, mode and power it had before.
                var restore: DPS = [:]
                if let c = before.colour { restore[BulbDP.colour] = .string(c.hex) }
                if let b = before.brightness { restore[BulbDP.brightness] = .int(b) }
                if let t = before.temperature { restore[BulbDP.temperature] = .int(t) }
                if let m = before.mode { restore[BulbDP.mode] = .string(m.rawValue) }
                if let on = before.isOn { restore[BulbDP.power] = .bool(on) }
                command = restore
            case "natural":
                let t = NaturalLight.target()
                print("Natural Light: \(t.phase) · \(t.kelvin) K · \(t.brightness / 10)%")
                command = BulbCommand.white(brightness: t.brightness, temperature: t.temperature)
            default:
                fail(usage)
            }

            if let command { try await bulb.set(command) }
            var state = BulbState()
            state.merge(try await bulb.status())
            print(describe(state))
            await bulb.disconnect()
        } catch {
            fail("swctl: \(error)")
        }
    }
}

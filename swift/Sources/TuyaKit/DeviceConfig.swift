import Darwin
import Foundation

public enum DeviceKind: String, Codable, Sendable {
    case light
    case plug
}

/// Optional metadata from a Tuya `local_strategy` entry (resilient to heterogeneous/missing fields).
public struct DPStrategyEntry: Codable, Sendable, Equatable {
    public var statusCode: String?
    public var valueDesc: String?

    public init(statusCode: String? = nil, valueDesc: String? = nil) {
        self.statusCode = statusCode
        self.valueDesc = valueDesc
    }

    private enum CodingKeys: String, CodingKey {
        case statusCode = "status_code"
        case statusCodeCamel = "statusCode"
        case configItem = "config_item"
        case valueDesc
    }

    private struct ConfigItem: Codable {
        var valueDesc: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            valueDesc = try? c.decodeIfPresent(String.self, forKey: .valueDesc)
        }

        private enum CodingKeys: String, CodingKey {
            case valueDesc
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        statusCode = (try? c.decodeIfPresent(String.self, forKey: .statusCode))
            ?? (try? c.decodeIfPresent(String.self, forKey: .statusCodeCamel))
        if let config = try? c.decodeIfPresent(ConfigItem.self, forKey: .configItem),
           let desc = config.valueDesc
        {
            valueDesc = desc
        } else {
            valueDesc = try? c.decodeIfPresent(String.self, forKey: .valueDesc)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusCode, forKey: .statusCode)
        if let valueDesc {
            var config = c.nestedContainer(keyedBy: ConfigItemKeys.self, forKey: .configItem)
            try config.encode(valueDesc, forKey: .valueDesc)
        }
    }

    private enum ConfigItemKeys: String, CodingKey {
        case valueDesc
    }
}

public struct DeviceRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var key: String
    public var category: String
    public var productName: String?
    public var ip: String?
    public var version: String
    public var kind: DeviceKind
    public var localStrategy: [String: DPStrategyEntry]?

    public init(
        id: String,
        name: String,
        key: String,
        category: String,
        productName: String? = nil,
        ip: String? = nil,
        version: String = "3.5",
        kind: DeviceKind? = nil,
        localStrategy: [String: DPStrategyEntry]? = nil
    ) {
        self.id = id
        self.name = name
        self.key = key
        self.category = category
        self.productName = productName
        self.ip = ip.flatMap { DeviceCatalog.isLANIPv4($0) ? $0 : nil }
        self.version = version.isEmpty ? "3.5" : version
        self.localStrategy = localStrategy
        self.kind = kind ?? Self.inferKind(category: category, localStrategy: localStrategy)
    }

    private static let plugCategories: Set<String> = ["cz", "pc", "kg", "tdq", "dlq"]
    private static let plugStatusCodes: Set<String> = ["cur_power", "switch_1"]

    static func inferKind(category: String, localStrategy: [String: DPStrategyEntry]?) -> DeviceKind {
        if plugCategories.contains(category.lowercased()) {
            return .plug
        }
        if let localStrategy, localStrategy.values.contains(where: { entry in
            guard let code = entry.statusCode else { return false }
            return plugStatusCodes.contains(code)
        }) {
            return .plug
        }
        return .light
    }

    public func makeConnection() throws -> TuyaConnection {
        guard let ip, !ip.isEmpty, DeviceCatalog.isLANIPv4(ip) else {
            throw TuyaError.missingAddress
        }
        return try TuyaConnection(host: ip, deviceID: id, localKey: key)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case key
        case localKey = "local_key"
        case category
        case productName = "product_name"
        case productNameCamel = "productName"
        case ip
        case version
        case kind
        case localStrategy = "local_strategy"
        case localStrategyCamel = "localStrategy"
    }

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }

    private struct IgnoredValue: Decodable {}

    private static func decodeStrategy(from c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> [String: DPStrategyEntry]? {
        guard let nested = try? c.nestedContainer(keyedBy: DynamicKey.self, forKey: key) else {
            return nil
        }
        var result: [String: DPStrategyEntry] = [:]
        for k in nested.allKeys {
            if let entry = try? nested.decode(DPStrategyEntry.self, forKey: k) {
                result[k.stringValue] = entry
            } else {
                _ = try? nested.decode(IgnoredValue.self, forKey: k)
            }
        }
        return result.isEmpty ? nil : result
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        let key = (try? c.decodeIfPresent(String.self, forKey: .key))
            ?? (try? c.decodeIfPresent(String.self, forKey: .localKey))
            ?? ""
        let category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        let productName = (try? c.decodeIfPresent(String.self, forKey: .productName))
            ?? (try? c.decodeIfPresent(String.self, forKey: .productNameCamel))
        let rawIP = try? c.decodeIfPresent(String.self, forKey: .ip)
        let version: String
        if let v = try? c.decodeIfPresent(String.self, forKey: .version), !v.isEmpty {
            version = v
        } else if let v = try? c.decodeIfPresent(Double.self, forKey: .version) {
            version = String(v)
        } else {
            version = "3.5"
        }
        let explicitKind = try? c.decodeIfPresent(DeviceKind.self, forKey: .kind)
        let strategy = Self.decodeStrategy(from: c, forKey: .localStrategy)
            ?? Self.decodeStrategy(from: c, forKey: .localStrategyCamel)

        self.init(
            id: id,
            name: name,
            key: key,
            category: category,
            productName: productName,
            ip: rawIP,
            version: version,
            kind: explicitKind,
            localStrategy: strategy
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(key, forKey: .key)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(productName, forKey: .productName)
        try c.encodeIfPresent(ip, forKey: .ip)
        try c.encode(version, forKey: .version)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(localStrategy, forKey: .localStrategy)
    }
}

public enum DeviceCatalog {
    /// Returns true ONLY for valid IPv4 literals in RFC1918, link-local, or loopback ranges:
    /// `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `127.0.0.0/8`.
    public static func isLANIPv4(_ ip: String) -> Bool {
        var addr = in_addr()
        let result = ip.withCString { inet_pton(AF_INET, $0, &addr) }
        guard result == 1 else { return false }
        let value = UInt32(bigEndian: addr.s_addr)
        if (value & 0xFF00_0000) == 0x0A00_0000 { return true } // 10.0.0.0/8
        if (value & 0xFFF0_0000) == 0xAC10_0000 { return true } // 172.16.0.0/12
        if (value & 0xFFFF_0000) == 0xC0A8_0000 { return true } // 192.168.0.0/16
        if (value & 0xFFFF_0000) == 0xA9FE_0000 { return true } // 169.254.0.0/16
        if (value & 0xFF00_0000) == 0x7F00_0000 { return true } // 127.0.0.0/8
        return false
    }

    /// Lookup order: `$LIGHTCTL_DEVICES` > `~/.config/lightctl/devices.json` > `~/Documents/Projects/lightctl/devices.json`.
    public static var defaultDevicesURL: URL {
        if let override = ProcessInfo.processInfo.environment["LIGHTCTL_DEVICES"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let standard = home.appendingPathComponent(".config/lightctl/devices.json")
        if FileManager.default.fileExists(atPath: standard.path) { return standard }
        let project = home.appendingPathComponent("Documents/Projects/lightctl/devices.json")
        if FileManager.default.fileExists(atPath: project.path) { return project }
        return standard
    }

    /// Lookup order: `$LIGHTCTL_LAN_IPS` > `~/.config/lightctl/lan-ips.json`.
    public static var defaultLANIPsURL: URL {
        if let override = ProcessInfo.processInfo.environment["LIGHTCTL_LAN_IPS"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/lightctl/lan-ips.json")
    }

    public static func load() -> [DeviceRecord] {
        load(devicesURL: defaultDevicesURL, bulbURL: BulbConfig.defaultURL, lanIPsURL: defaultLANIPsURL)
    }

    public static func load(devicesURL: URL?, bulbURL: URL?, lanIPsURL: URL?) -> [DeviceRecord] {
        let lanIPs: [String: String] = {
            guard let lanIPsURL,
                  let data = try? Data(contentsOf: lanIPsURL),
                  let decoded = try? JSONDecoder().decode([String: String].self, from: data)
            else { return [:] }
            return decoded.filter { isLANIPv4($0.value) }
        }()

        let bulb: BulbConfig? = bulbURL.flatMap { try? BulbConfig.load(from: $0) }

        if let devicesURL,
           let data = try? Data(contentsOf: devicesURL),
           let decoded = try? JSONDecoder().decode([DeviceRecord].self, from: data)
        {
            return decoded.map { record in
                var r = record
                if let ip = r.ip, !isLANIPv4(ip) {
                    r.ip = nil
                }
                if let bulb, bulb.id == r.id, isLANIPv4(bulb.ip) {
                    r.ip = bulb.ip
                }
                if let cachedIP = lanIPs[r.id], isLANIPv4(cachedIP) {
                    r.ip = cachedIP
                }
                return r
            }
        }

        if let bulb {
            let ip: String?
            if let cachedIP = lanIPs[bulb.id], isLANIPv4(cachedIP) {
                ip = cachedIP
            } else if isLANIPv4(bulb.ip) {
                ip = bulb.ip
            } else {
                ip = nil
            }
            return [
                DeviceRecord(
                    id: bulb.id,
                    name: bulb.name,
                    key: bulb.key,
                    category: "dj",
                    productName: nil,
                    ip: ip,
                    version: bulb.version ?? "3.5",
                    kind: .light
                ),
            ]
        }

        return []
    }

    public static func saveLANIP(_ ip: String, for deviceID: String) {
        saveLANIP(ip, for: deviceID, to: defaultLANIPsURL)
    }

    public static func saveLANIP(_ ip: String, for deviceID: String, to url: URL) {
        guard isLANIPv4(ip) else { return }
        let fm = FileManager.default
        var map: [String: String] = [:]
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONDecoder().decode([String: String].self, from: data)
        {
            map = existing.filter { isLANIPv4($0.value) }
        }
        map[deviceID] = ip

        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(map) else { return }
        do {
            try data.write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Best-effort cache write
        }
    }
}

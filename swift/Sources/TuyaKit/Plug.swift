import Foundation

/// Datapoint ids of a Tuya smart plug (category `cz`, e.g. ANTELA Smart Plug).
public enum PlugDP {
    public static let power = "1"         // switch_1: bool
    public static let countdown = "9"     // countdown_1: 0...86400 seconds
    public static let addEle = "17"       // add_ele: int, scale 3 kWh (1 unit = 1 Wh)
    public static let currentMA = "18"    // cur_current: int, mA
    public static let powerDeciW = "19"   // cur_power: int, 0.1 W
    public static let voltageDeciV = "20" // cur_voltage: int, 0.1 V
    public static let fault = "26"        // fault: int bitmap (0 = normal)

    /// Full set of plug DPs to request with `updateDPS` so power and countdown stay in sync.
    public static let allStatusIDs: [Int] = [1, 9, 17, 18, 19, 20]
}

/// What a smart plug is doing and measuring, assembled from datapoint updates.
public struct PlugState: Sendable, Equatable {
    public var isOn: Bool?
    public var watts: Double?
    public var volts: Double?
    public var milliamps: Int?
    public var countdownSeconds: Int?
    public var addEleWh: Double?
    public var fault: Int?

    public var amps: Double? {
        milliamps.map { Double($0) / 1000.0 }
    }

    /// Reported relay state when DP 1 is known; otherwise infers `true` if live power draw is active.
    public var effectiveIsOn: Bool? {
        if let isOn { return isOn }
        if let watts, watts > 0.5 { return true }
        return nil
    }

    public init(
        isOn: Bool? = nil,
        watts: Double? = nil,
        volts: Double? = nil,
        milliamps: Int? = nil,
        countdownSeconds: Int? = nil,
        addEleWh: Double? = nil,
        fault: Int? = nil
    ) {
        self.isOn = isOn
        self.watts = watts
        self.volts = volts
        self.milliamps = milliamps
        self.countdownSeconds = countdownSeconds
        self.addEleWh = addEleWh
        self.fault = fault
    }

    public mutating func merge(_ dps: DPS) {
        if case .bool(let b)? = dps[PlugDP.power] { isOn = b }
        if case .int(let c)? = dps[PlugDP.countdown] { countdownSeconds = c }
        if case .int(let e)? = dps[PlugDP.addEle] { addEleWh = Double(e) }
        if case .int(let ma)? = dps[PlugDP.currentMA] { milliamps = ma }
        if case .int(let dw)? = dps[PlugDP.powerDeciW] { watts = Double(dw) / 10.0 }
        if case .int(let dv)? = dps[PlugDP.voltageDeciV] { volts = Double(dv) / 10.0 }
        if case .int(let f)? = dps[PlugDP.fault] { fault = f }
    }
}

/// Datapoint payloads for common smart plug actions.
public enum PlugCommand {
    public static func power(_ on: Bool) -> DPS {
        [PlugDP.power: .bool(on)]
    }

    public static func countdown(seconds: Int) -> DPS {
        [PlugDP.countdown: .int(min(max(seconds, 0), 86400))]
    }
}

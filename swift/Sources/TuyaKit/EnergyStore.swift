import Foundation

public struct EnergyBucket: Sendable, Equatable, Codable {
    public var periodStart: Date
    public var wh: Double
    public var kwh: Double { wh / 1000.0 }

    public init(periodStart: Date, wh: Double) {
        self.periodStart = periodStart
        self.wh = wh
    }
}

/// Thread-safe local store that integrates instantaneous power samples (W) into hour buckets (Wh).
public final class EnergyStore: @unchecked Sendable {
    public static var defaultURL: URL {
        if let override = ProcessInfo.processInfo.environment["LIGHTCTL_ENERGY_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/lightctl/energy.json")
    }

    private struct PersistedStore: Codable {
        /// deviceID -> (hourStartEpochSecondsString -> Wh)
        var buckets: [String: [String: Double]]
    }

    private let url: URL?
    private let lock = NSLock()
    private var buckets: [String: [Int: Double]] = [:]
    private var lastSample: [String: (timestamp: Date, watts: Double)] = [:]
    private var isDirty = false
    private var lastFlush = Date.distantPast

    public init(url: URL? = defaultURL) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(PersistedStore.self, from: data)
        {
            var loaded: [String: [Int: Double]] = [:]
            for (deviceID, deviceBuckets) in decoded.buckets {
                var parsed: [Int: Double] = [:]
                for (key, wh) in deviceBuckets {
                    if let epoch = Int(key), wh > 0 {
                        parsed[epoch] = wh
                    }
                }
                if !parsed.isEmpty {
                    loaded[deviceID] = parsed
                }
            }
            self.buckets = loaded
            self.lastFlush = Date()
        }
    }

    /// Integrates power samples using the trapezoidal rule, splitting across hour boundaries in `calendar`.
    /// Gaps longer than `maxGap` seconds are skipped so machine sleep does not create phantom usage.
    public func recordPowerSample(
        deviceID: String,
        watts: Double,
        at timestamp: Date = Date(),
        maxGap: TimeInterval = 300,
        calendar: Calendar = .current
    ) {
        let clampedW = max(0, watts)
        lock.lock()
        let prev = lastSample[deviceID]
        lastSample[deviceID] = (timestamp, clampedW)

        if let prev {
            let totalDt = timestamp.timeIntervalSince(prev.timestamp)
            if totalDt > 0, totalDt <= maxGap {
                var segStart = prev.timestamp
                var segW0 = prev.watts
                while segStart < timestamp {
                    let interval = calendar.dateInterval(of: .hour, for: segStart)
                    let hourStart = interval?.start ?? segStart
                    let nextHour = interval?.end ?? timestamp
                    let segEnd = min(nextHour, timestamp)
                    let dt = segEnd.timeIntervalSince(segStart)
                    if dt <= 0 { break }
                    let fracEnd = segEnd.timeIntervalSince(prev.timestamp) / totalDt
                    let segW1 = prev.watts + (clampedW - prev.watts) * fracEnd
                    let segWh = ((segW0 + segW1) * 0.5) * dt / 3600.0
                    if segWh > 0 {
                        let key = Int(hourStart.timeIntervalSince1970.rounded())
                        buckets[deviceID, default: [:]][key, default: 0] += segWh
                        isDirty = true
                    }
                    segStart = segEnd
                    segW0 = segW1
                }
            }
        }
        let shouldFlush = shouldFlushLocked(now: timestamp)
        lock.unlock()

        if shouldFlush {
            flush()
        }
    }

    private func shouldFlushLocked(now: Date) -> Bool {
        guard isDirty, url != nil else { return false }
        return now.timeIntervalSince(lastFlush) >= 60
    }

    /// Prunes buckets older than 35 days and atomically writes the store with `0600` permissions.
    public func flush() {
        flush(now: Date())
    }

    func flush(now: Date) {
        lock.lock()
        let cutoff = Int(now.addingTimeInterval(-35 * 86400).timeIntervalSince1970)
        for deviceID in Array(buckets.keys) {
            buckets[deviceID] = buckets[deviceID]?.filter { $0.key >= cutoff }
            if buckets[deviceID]?.isEmpty == true {
                buckets.removeValue(forKey: deviceID)
            }
        }
        guard let url else {
            isDirty = false
            lastFlush = now
            lock.unlock()
            return
        }
        var serializable: [String: [String: Double]] = [:]
        for (deviceID, map) in buckets {
            var strMap: [String: Double] = [:]
            for (epoch, wh) in map {
                strMap[String(epoch)] = wh
            }
            serializable[deviceID] = strMap
        }
        let snapshot = PersistedStore(buckets: serializable)
        isDirty = false
        lastFlush = now
        lock.unlock()

        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        do {
            try data.write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            lock.lock()
            isDirty = true
            lock.unlock()
        }
    }

    public func hourlyBuckets(
        deviceID: String?,
        hours: Int = 24,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EnergyBucket] {
        let ids: [String]
        if let deviceID {
            ids = [deviceID]
        } else {
            lock.lock()
            ids = Array(buckets.keys)
            lock.unlock()
        }
        return hourlyBuckets(deviceIDs: ids, hours: hours, now: now, calendar: calendar)
    }

    public func hourlyBuckets(
        deviceIDs: [String],
        hours: Int = 24,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EnergyBucket] {
        guard hours > 0 else { return [] }
        let currentHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        var starts: [Date] = []
        starts.reserveCapacity(hours)
        var cursor = currentHour
        starts.append(cursor)
        for _ in 1 ..< hours {
            let prev = cursor.addingTimeInterval(-1)
            cursor = calendar.dateInterval(of: .hour, for: prev)?.start ?? cursor.addingTimeInterval(-3600)
            starts.append(cursor)
        }
        starts.reverse()

        lock.lock()
        var totals: [Int: Double] = [:]
        for id in deviceIDs {
            guard let map = buckets[id] else { continue }
            for (epoch, wh) in map {
                let d = Date(timeIntervalSince1970: TimeInterval(epoch))
                let aligned = calendar.dateInterval(of: .hour, for: d)?.start ?? d
                let key = Int(aligned.timeIntervalSince1970.rounded())
                totals[key, default: 0] += wh
            }
        }
        lock.unlock()

        return starts.map { start in
            let key = Int(start.timeIntervalSince1970.rounded())
            return EnergyBucket(periodStart: start, wh: totals[key] ?? 0)
        }
    }

    public func dailyBuckets(
        deviceID: String?,
        days: Int = 7,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EnergyBucket] {
        let ids: [String]
        if let deviceID {
            ids = [deviceID]
        } else {
            lock.lock()
            ids = Array(buckets.keys)
            lock.unlock()
        }
        return dailyBuckets(deviceIDs: ids, days: days, now: now, calendar: calendar)
    }

    public func dailyBuckets(
        deviceIDs: [String],
        days: Int = 7,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EnergyBucket] {
        guard days > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        var starts: [Date] = []
        starts.reserveCapacity(days)
        for offset in stride(from: days - 1, through: 0, by: -1) {
            if let day = calendar.date(byAdding: .day, value: -offset, to: today) {
                starts.append(calendar.startOfDay(for: day))
            }
        }

        lock.lock()
        var totals: [Int: Double] = [:]
        for id in deviceIDs {
            guard let map = buckets[id] else { continue }
            for (epoch, wh) in map {
                let d = Date(timeIntervalSince1970: TimeInterval(epoch))
                let dayStart = calendar.startOfDay(for: d)
                let key = Int(dayStart.timeIntervalSince1970.rounded())
                totals[key, default: 0] += wh
            }
        }
        lock.unlock()

        return starts.map { start in
            let key = Int(start.timeIntervalSince1970.rounded())
            return EnergyBucket(periodStart: start, wh: totals[key] ?? 0)
        }
    }

    public func todayWh(deviceIDs: [String], now: Date = Date(), calendar: Calendar = .current) -> Double {
        dailyBuckets(deviceIDs: deviceIDs, days: 1, now: now, calendar: calendar).first?.wh ?? 0
    }

    public func todayKWh(deviceIDs: [String], now: Date = Date(), calendar: Calendar = .current) -> Double {
        todayWh(deviceIDs: deviceIDs, now: now, calendar: calendar) / 1000.0
    }

    /// Creates an in-memory store pre-populated with realistic 7-day / 24-hour energy curves for previews/snapshots.
    public static func makePreviewStore(
        plugIDs: [String],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> EnergyStore {
        let store = EnergyStore(url: nil)
        guard !plugIDs.isEmpty else { return store }

        let currentHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let today = calendar.startOfDay(for: now)

        // Realistic hourly curve (morning & evening heater peaks + steady background load).
        let hourlyProfile: [Double] = [
            18, 16, 15, 14, 15, 22,
            68, 195, 240, 145, 72, 58,
            64, 52, 48, 62, 110, 215,
            310, 285, 240, 165, 88, 34,
        ]
        let dayWeights: [Double] = [0.84, 1.02, 0.91, 1.15, 0.96, 1.24, 1.0]

        store.lock.lock()
        for (plugIndex, id) in plugIDs.enumerated() {
            let scale = plugIndex == 0 ? 1.0 : max(0.32, 0.58 - Double(plugIndex - 1) * 0.1)
            var map: [Int: Double] = [:]

            // Populate prior 6 days (all 24 hours).
            for dayOffset in 1 ..< 7 {
                guard let dayStart = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
                let dayWeight = dayWeights[6 - dayOffset]
                for hour in 0 ..< 24 {
                    guard let hDate = calendar.date(byAdding: .hour, value: hour, to: dayStart) else { continue }
                    let aligned = calendar.dateInterval(of: .hour, for: hDate)?.start ?? hDate
                    let key = Int(aligned.timeIntervalSince1970.rounded())
                    let base = plugIndex == 0 ? hourlyProfile[hour] : (35.0 + hourlyProfile[hour] * 0.25)
                    let wobble = 0.92 + 0.16 * sin(Double(dayOffset * 7 + hour + plugIndex * 3))
                    map[key] = base * scale * dayWeight * wobble
                }
            }

            // Populate today up to currentHour.
            var cursor = today
            while cursor <= currentHour {
                let hour = calendar.component(.hour, from: cursor)
                let key = Int(cursor.timeIntervalSince1970.rounded())
                let base = plugIndex == 0 ? hourlyProfile[hour] : (35.0 + hourlyProfile[hour] * 0.25)
                let factor = cursor == currentHour ? 0.65 : 1.0
                map[key] = base * scale * factor
                guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor), next > cursor else { break }
                cursor = calendar.dateInterval(of: .hour, for: next)?.start ?? next
            }

            store.buckets[id] = map
        }
        store.lock.unlock()
        return store
    }
}

import CommonCrypto
import CryptoKit
import Foundation
import XCTest
@testable import TuyaKit

final class TuyaKitTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tuyakit-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - DeviceCatalog.isLANIPv4

    func testIsLANIPv4() {
        // Valid LAN / loopback / link-local ranges
        XCTAssertTrue(DeviceCatalog.isLANIPv4("192.168.1.2"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("192.168.0.0"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("192.168.255.254"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("10.0.0.5"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("10.255.255.1"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("172.16.0.1"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("172.20.1.4"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("172.31.255.255"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("169.254.1.2"))
        XCTAssertTrue(DeviceCatalog.isLANIPv4("127.0.0.1"))

        // Reject public WAN IPs (including real WAN IPs from devices.json)
        XCTAssertFalse(DeviceCatalog.isLANIPv4("78.152.208.61"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("51.37.172.200"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("172.15.255.255"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("172.32.0.1"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("8.8.8.8"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("1.1.1.1"))

        // Reject malformed inputs
        XCTAssertFalse(DeviceCatalog.isLANIPv4(""))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("not-an-ip"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("192.168.1.256"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("192.168.1.2:6668"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4(" 192.168.1.2"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("192.168.1"))
        XCTAssertFalse(DeviceCatalog.isLANIPv4("::1"))
    }

    // MARK: - DeviceCatalog.load & saveLANIP

    func testDeviceCatalogLoadsMergesAndStripsWANIPs() throws {
        let dir = try makeTempDir()
        let devicesURL = dir.appendingPathComponent("devices.json")
        let bulbURL = dir.appendingPathComponent("bulb.json")
        let lanIPsURL = dir.appendingPathComponent("lan-ips.json")

        let devicesJSON = """
        [
          {
            "id": "dev-light",
            "name": "Light",
            "key": "0123456789abcdef",
            "category": "dj",
            "product_name": "Smart Bulb 12.5W",
            "ip": "78.152.208.61",
            "version": "3.5",
            "local_strategy": {
              "20": { "status_code": "switch_led", "config_item": { "valueDesc": "{}" } }
            }
          },
          {
            "id": "dev-heater",
            "name": "Heater",
            "local_key": "fedcba9876543210",
            "category": "cz",
            "productName": "ANTELA SMRAT PLUG",
            "ip": "51.37.172.200",
            "version": "3.5",
            "local_strategy": {
              "1": { "status_code": "switch_1", "config_item": { "valueDesc": "{}" } },
              "19": { "status_code": "cur_power", "config_item": { "valueDesc": "{\\"scale\\":1}" } },
              "99": "heterogeneous-entry"
            }
          },
          {
            "id": "dev-inferred-plug",
            "name": "Mystery Plug",
            "key": "aaaabbbbccccdddd",
            "category": "unknown",
            "local_strategy": {
              "19": { "status_code": "cur_power" }
            }
          }
        ]
        """
        try devicesJSON.write(to: devicesURL, atomically: true, encoding: .utf8)

        let bulbJSON = """
        {
          "id": "dev-light",
          "name": "Wipro Bulb",
          "ip": "192.168.1.2",
          "key": "0123456789abcdef",
          "version": "3.5"
        }
        """
        try bulbJSON.write(to: bulbURL, atomically: true, encoding: .utf8)

        // Save LAN IP for heater and a bogus WAN IP that must be ignored.
        DeviceCatalog.saveLANIP("192.168.1.42", for: "dev-heater", to: lanIPsURL)
        DeviceCatalog.saveLANIP("51.37.172.200", for: "dev-inferred-plug", to: lanIPsURL)

        let attrs = try FileManager.default.attributesOfItem(atPath: lanIPsURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(perms, 0o600)

        let records = DeviceCatalog.load(devicesURL: devicesURL, bulbURL: bulbURL, lanIPsURL: lanIPsURL)
        XCTAssertEqual(records.count, 3)

        let light = records[0]
        XCTAssertEqual(light.kind, .light)
        XCTAssertEqual(light.ip, "192.168.1.2")
        XCTAssertEqual(light.productName, "Smart Bulb 12.5W")
        XCTAssertNoThrow(try light.makeConnection())

        let heater = records[1]
        XCTAssertEqual(heater.kind, .plug)
        XCTAssertEqual(heater.ip, "192.168.1.42")
        XCTAssertEqual(heater.productName, "ANTELA SMRAT PLUG")
        XCTAssertEqual(heater.key, "fedcba9876543210")
        XCTAssertNoThrow(try heater.makeConnection())

        let inferred = records[2]
        XCTAssertEqual(inferred.kind, .plug)
        XCTAssertNil(inferred.ip)
        XCTAssertThrowsError(try inferred.makeConnection()) { error in
            XCTAssertEqual(error as? TuyaError, .missingAddress)
        }

        // Verify lan-ips.json takes precedence over bulb.json when both exist.
        DeviceCatalog.saveLANIP("192.168.1.99", for: "dev-light", to: lanIPsURL)
        let overridden = DeviceCatalog.load(devicesURL: devicesURL, bulbURL: bulbURL, lanIPsURL: lanIPsURL)
        XCTAssertEqual(overridden[0].ip, "192.168.1.99")
    }

    func testDeviceCatalogFallsBackToBulbJSONWhenDevicesMissing() throws {
        let dir = try makeTempDir()
        let missingDevices = dir.appendingPathComponent("does-not-exist.json")
        let bulbURL = dir.appendingPathComponent("bulb.json")
        let bulbJSON = """
        {
          "id": "dev-bulb-only",
          "name": "Solo Bulb",
          "ip": "192.168.1.2",
          "key": "0123456789abcdef",
          "version": "3.5"
        }
        """
        try bulbJSON.write(to: bulbURL, atomically: true, encoding: .utf8)

        let records = DeviceCatalog.load(devicesURL: missingDevices, bulbURL: bulbURL, lanIPsURL: nil)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].id, "dev-bulb-only")
        XCTAssertEqual(records[0].category, "dj")
        XCTAssertEqual(records[0].kind, .light)
        XCTAssertEqual(records[0].ip, "192.168.1.2")
    }

    // MARK: - PlugState & PlugCommand

    func testPlugStateMergeScalingAndCommands() {
        var state = PlugState()
        state.merge([
            PlugDP.power: .bool(true),
            PlugDP.countdown: .int(1800),
            PlugDP.addEle: .int(52),
            PlugDP.currentMA: .int(515),
            PlugDP.powerDeciW: .int(777),
            PlugDP.voltageDeciV: .int(2350),
            PlugDP.fault: .int(0),
        ])

        XCTAssertEqual(state.isOn, true)
        XCTAssertEqual(state.countdownSeconds, 1800)
        XCTAssertEqual(state.addEleWh, 52.0)
        XCTAssertEqual(state.milliamps, 515)
        XCTAssertEqual(state.amps ?? -1, 0.515, accuracy: 0.0001)
        XCTAssertEqual(state.watts ?? -1, 77.7, accuracy: 0.0001)
        XCTAssertEqual(state.volts ?? -1, 235.0, accuracy: 0.0001)
        XCTAssertEqual(state.fault, 0)

        XCTAssertEqual(PlugCommand.power(false), ["1": .bool(false)])
        XCTAssertEqual(PlugCommand.countdown(seconds: -5), ["9": .int(0)])
        XCTAssertTrue(PlugDP.allStatusIDs.contains(1))
        XCTAssertTrue(PlugDP.allStatusIDs.contains(9))

        var inferred = PlugState()
        inferred.merge([PlugDP.powerDeciW: .int(777), PlugDP.voltageDeciV: .int(2350)])
        XCTAssertNil(inferred.isOn)
        XCTAssertEqual(inferred.effectiveIsOn, true)

        var standbyUnknown = PlugState()
        standbyUnknown.merge([PlugDP.powerDeciW: .int(0), PlugDP.voltageDeciV: .int(2403)])
        XCTAssertNil(standbyUnknown.effectiveIsOn)

        inferred.merge([PlugDP.power: .bool(false)])
        XCTAssertEqual(inferred.effectiveIsOn, false)
        XCTAssertEqual(PlugCommand.countdown(seconds: 100_000), ["9": .int(86400)])
    }

    // MARK: - EnergyStore

    func testEnergyStoreTrapezoidalAcrossISTBoundaryAndSleepGap() throws {
        var ist = Calendar(identifier: .gregorian)
        ist.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 5 * 3600 + 1800))

        // 2026-12-22 14:58:00 IST == 2026-12-22 09:28:00 UTC
        // 2026-12-22 15:02:00 IST == 2026-12-22 09:32:00 UTC
        let before = try XCTUnwrap(ist.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 14, minute: 58, second: 0)))
        let after = try XCTUnwrap(ist.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 15, minute: 2, second: 0)))
        let afterGap = after.addingTimeInterval(301) // > maxGap (300s), should not add phantom energy
        let afterGapSample = afterGap.addingTimeInterval(60) // 60s at constant 60W = 1.0 Wh

        let dir = try makeTempDir()
        let storeURL = dir.appendingPathComponent("energy.json")
        let store = EnergyStore(url: storeURL)

        // Ramp linearly from 0W at 14:58 to 120W at 15:02 (240s total):
        // At boundary 15:00 IST (midpoint): 60W.
        // 14:00 bucket: avg(0, 60) * 120 / 3600 = 1.0 Wh
        // 15:00 bucket: avg(60, 120) * 120 / 3600 = 3.0 Wh
        // Total = 4.0 Wh
        store.recordPowerSample(deviceID: "plug-a", watts: 0, at: before, calendar: ist)
        store.recordPowerSample(deviceID: "plug-a", watts: 120, at: after, calendar: ist)
        // Sleep gap (> 300s): skipped
        store.recordPowerSample(deviceID: "plug-a", watts: 60, at: afterGap, calendar: ist)
        // 60s @ 60W = 1.0 Wh in 15:00 bucket
        store.recordPowerSample(deviceID: "plug-a", watts: 60, at: afterGapSample, calendar: ist)
        // Second plug in 15:00 bucket: 120s @ 300W = 10.0 Wh
        store.recordPowerSample(deviceID: "plug-b", watts: 300, at: after, calendar: ist)
        store.recordPowerSample(deviceID: "plug-b", watts: 300, at: after.addingTimeInterval(120), calendar: ist)

        store.flush(now: afterGapSample)

        // Verify persistence round-trip and file permissions.
        let attrs = try FileManager.default.attributesOfItem(atPath: storeURL.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        let reloaded = EnergyStore(url: storeURL)
        let hourlyA = reloaded.hourlyBuckets(deviceID: "plug-a", hours: 24, now: afterGapSample, calendar: ist)
        XCTAssertEqual(hourlyA.count, 24)
        XCTAssertEqual(hourlyA[22].wh, 1.0, accuracy: 1e-6)
        XCTAssertEqual(hourlyA[23].wh, 4.0, accuracy: 1e-6)

        // Confirm hour starts align to IST :00 (UTC :30).
        XCTAssertEqual(ist.component(.hour, from: hourlyA[22].periodStart), 14)
        XCTAssertEqual(ist.component(.minute, from: hourlyA[22].periodStart), 0)
        XCTAssertEqual(ist.component(.hour, from: hourlyA[23].periodStart), 15)
        XCTAssertEqual(ist.component(.minute, from: hourlyA[23].periodStart), 0)

        let hourlyBoth = reloaded.hourlyBuckets(deviceIDs: ["plug-a", "plug-b"], hours: 24, now: afterGapSample, calendar: ist)
        XCTAssertEqual(hourlyBoth[22].wh, 1.0, accuracy: 1e-6)
        XCTAssertEqual(hourlyBoth[23].wh, 14.0, accuracy: 1e-6)

        let dailyBoth = reloaded.dailyBuckets(deviceIDs: ["plug-a", "plug-b"], days: 7, now: afterGapSample, calendar: ist)
        XCTAssertEqual(dailyBoth.count, 7)
        XCTAssertEqual(dailyBoth.last?.wh ?? -1, 15.0, accuracy: 1e-6)
        XCTAssertEqual(reloaded.todayWh(deviceIDs: ["plug-a", "plug-b"], now: afterGapSample, calendar: ist), 15.0, accuracy: 1e-6)
        XCTAssertEqual(reloaded.todayKWh(deviceIDs: ["plug-a", "plug-b"], now: afterGapSample, calendar: ist), 0.015, accuracy: 1e-9)

        let preview = EnergyStore.makePreviewStore(plugIDs: ["plug-a", "plug-b"], now: afterGapSample, calendar: ist)
        XCTAssertGreaterThan(preview.todayWh(deviceIDs: ["plug-a", "plug-b"], now: afterGapSample, calendar: ist), 0)
        XCTAssertEqual(preview.dailyBuckets(deviceIDs: ["plug-a", "plug-b"], days: 7, now: afterGapSample, calendar: ist).count, 7)
    }

    // MARK: - TuyaDiscovery

    func testDiscoveryDecodeDatagramV35RoundTrip() throws {
        let payload = Array(#"{"ip":"192.168.1.55","gwId":"plug-123","active":2,"ablilty":0,"encrypt":true,"productKey":"0mowk2uxxz6kokyk","version":"3.5"}"#.utf8)
        let packet = try TuyaCodec.encode(
            cmd: 0x13,
            seq: 1,
            payload: payload,
            key: SymmetricKey(data: TuyaDiscovery.udpKey)
        )

        let decoded = TuyaDiscovery.decodeDatagram(packet)
        XCTAssertEqual(
            decoded,
            DiscoveredDevice(id: "plug-123", ip: "192.168.1.55", version: "3.5", productKey: "0mowk2uxxz6kokyk")
        )

        // With a return code prepended inside the 0x6699 payload (as some firmware does)
        let packetWithRetCode = try TuyaCodec.encode(
            cmd: 0x13,
            seq: 2,
            payload: [0, 0, 0, 0] + payload,
            key: SymmetricKey(data: TuyaDiscovery.udpKey)
        )
        XCTAssertEqual(TuyaDiscovery.decodeDatagram(packetWithRetCode)?.id, "plug-123")

        // Fallback IP used when advertised IP is WAN
        let wanPayload = Array(#"{"ip":"51.37.172.200","gwId":"plug-wan","version":"3.5"}"#.utf8)
        let wanPacket = try TuyaCodec.encode(
            cmd: 0x13,
            seq: 3,
            payload: wanPayload,
            key: SymmetricKey(data: TuyaDiscovery.udpKey)
        )
        XCTAssertNil(TuyaDiscovery.decodeDatagram(wanPacket))
        XCTAssertEqual(TuyaDiscovery.decodeDatagram(wanPacket, fallbackIP: "192.168.1.77")?.ip, "192.168.1.77")
    }

    func testDiscoveryDecodeLegacyAES128ECB() throws {
        let json = Array(#"{"gwId":"legacy-1","ip":"192.168.1.88","version":"3.3","productKey":"abc"}"#.utf8)
        var cipher = [UInt8](repeating: 0, count: json.count + kCCBlockSizeAES128)
        var outLen = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
            TuyaDiscovery.udpKey, TuyaDiscovery.udpKey.count,
            nil,
            json, json.count,
            &cipher, cipher.count,
            &outLen
        )
        XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
        let encrypted = Array(cipher.prefix(outLen))

        // Build 0x55AA frame with 20-byte header + encrypted payload + 8-byte footer
        var frame: [UInt8] = []
        frame.appendBE(UInt32(0x0000_55AA))
        frame.appendBE(UInt32(1))
        frame.appendBE(UInt32(0x13))
        frame.appendBE(UInt32(encrypted.count + 12))
        frame.appendBE(UInt32(0)) // retcode
        frame += encrypted
        frame.appendBE(UInt32(0)) // crc placeholder
        frame.appendBE(UInt32(0x0000_AA55))

        let decoded = TuyaDiscovery.decodeDatagram(frame)
        XCTAssertEqual(
            decoded,
            DiscoveredDevice(id: "legacy-1", ip: "192.168.1.88", version: "3.3", productKey: "abc")
        )
    }

    func testModeCommandsCanLeavePowerAlone() {
        let red = HSV(h: 0, s: 1000, v: 1000)
        XCTAssertEqual(BulbCommand.white(brightness: 720, temperature: 311)[BulbDP.power], .bool(true))
        XCTAssertEqual(BulbCommand.colour(red)[BulbDP.power], .bool(true))

        XCTAssertEqual(
            BulbCommand.white(brightness: 720, temperature: 311, turnOn: false),
            [BulbDP.mode: .string("white"), BulbDP.brightness: .int(720), BulbDP.temperature: .int(311)]
        )
        XCTAssertEqual(
            BulbCommand.colour(red, turnOn: false),
            [BulbDP.mode: .string("colour"), BulbDP.colour: .string("000003e803e8")]
        )
    }

    func testTuyaCommandFlags() {
        XCTAssertEqual(TuyaCommand.updateDPS.rawValue, 18)
        XCTAssertEqual(TuyaCommand.reqDevInfo.rawValue, 37)
        XCTAssertTrue(TuyaCommand.updateDPS.omitsVersionHeader)
        XCTAssertTrue(TuyaCommand.reqDevInfo.omitsVersionHeader)
    }
}

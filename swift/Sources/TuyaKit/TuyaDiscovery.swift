import CommonCrypto
import CryptoKit
import Darwin
import Foundation

public struct DiscoveredDevice: Sendable, Equatable {
    public var id: String
    public var ip: String
    public var version: String
    public var productKey: String?

    public init(id: String, ip: String, version: String, productKey: String? = nil) {
        self.id = id
        self.ip = ip
        self.version = version
        self.productKey = productKey
    }
}

/// Pure Swift LAN discovery scanner for Tuya devices broadcasting on UDP 6666/6667/7000.
public enum TuyaDiscovery {
    public static let udpKey: [UInt8] = Array(Insecure.MD5.hash(data: Data("yGAdlopoPVldABfn".utf8)))

    private static let legacyPrefix: UInt32 = 0x0000_55AA
    private static let v35Prefix: UInt32 = 0x0000_6699

    /// Decodes a Tuya UDP discovery datagram (0x6699 v3.5, 0x55AA legacy, or raw ECB ciphertext).
    public static func decodeDatagram(_ bytes: [UInt8], fallbackIP: String = "") -> DiscoveredDevice? {
        guard !bytes.isEmpty else { return nil }

        let payloadBytes: [UInt8]
        if bytes.count >= TuyaCodec.headerLength + 4, bytes.readBE32(at: 0) == v35Prefix {
            guard let frame = try? TuyaCodec.decode(bytes, key: SymmetricKey(data: udpKey), stripReturnCode: false) else {
                return nil
            }
            payloadBytes = frame.payload
        } else if bytes.count >= 28, bytes.readBE32(at: 0) == legacyPrefix {
            // Try 20-byte header (16B header + 4B return code) + 8-byte footer first, then 16-byte header.
            let body20 = Array(bytes[20 ..< (bytes.count - 8)])
            let body16 = Array(bytes[16 ..< (bytes.count - 8)])
            if let decoded = decodeLegacyPayload(body20) {
                payloadBytes = decoded
            } else if let decoded = decodeLegacyPayload(body16) {
                payloadBytes = decoded
            } else {
                return nil
            }
        } else {
            guard let decoded = decodeLegacyPayload(bytes) else { return nil }
            payloadBytes = decoded
        }

        guard let start = payloadBytes.firstIndex(of: UInt8(ascii: "{")),
              let end = payloadBytes.lastIndex(of: UInt8(ascii: "}")),
              start <= end,
              let obj = try? JSONSerialization.jsonObject(with: Data(payloadBytes[start ... end])) as? [String: Any]
        else { return nil }

        guard let id = (obj["gwId"] as? String) ?? (obj["id"] as? String), !id.isEmpty else {
            return nil
        }

        let advertisedIP = (obj["ip"] as? String) ?? ""
        let ip: String
        if DeviceCatalog.isLANIPv4(advertisedIP) {
            ip = advertisedIP
        } else if DeviceCatalog.isLANIPv4(fallbackIP) {
            ip = fallbackIP
        } else {
            return nil
        }

        let version: String
        if let v = obj["version"] as? String, !v.isEmpty {
            version = v
        } else if let v = obj["version"] {
            version = "\(v)"
        } else {
            version = "3.5"
        }

        let productKey = obj["productKey"] as? String
        return DiscoveredDevice(id: id, ip: ip, version: version, productKey: productKey)
    }

    private static func decodeLegacyPayload(_ body: [UInt8]) -> [UInt8]? {
        if body.first == UInt8(ascii: "{") {
            return body
        }
        guard let decrypted = aes128ECBDecrypt(body, key: udpKey),
              decrypted.firstIndex(of: UInt8(ascii: "{")) != nil
        else { return nil }
        return decrypted
    }

    private static func aes128ECBDecrypt(_ data: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard !data.isEmpty, key.count == kCCKeySizeAES128 else { return nil }
        let outCapacity = data.count + kCCBlockSizeAES128
        var out = [UInt8](repeating: 0, count: outCapacity)
        var outLength = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
            key, key.count,
            nil,
            data, data.count,
            &out, outCapacity,
            &outLength
        )
        guard status == kCCSuccess else { return nil }
        return Array(out.prefix(outLength))
    }

    private struct InterfaceAddress {
        var localIP: String
        var broadcastIP: String
    }

    private static func activeIPv4Interfaces() -> [InterfaceAddress] {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return [] }
        defer { freeifaddrs(ifaddrPtr) }

        var results: [InterfaceAddress] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  (flags & IFF_BROADCAST) != 0,
                  let addr = ptr.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  let dst = ptr.pointee.ifa_dstaddr,
                  dst.pointee.sa_family == UInt8(AF_INET)
            else { continue }

            let localIP = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { ipv4String(from: $0.pointee.sin_addr) }
            let bcastIP = dst.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { ipv4String(from: $0.pointee.sin_addr) }
            if let localIP, let bcastIP {
                results.append(InterfaceAddress(localIP: localIP, broadcastIP: bcastIP))
            }
        }
        return results
    }

    private static func ipv4String(from addr: in_addr) -> String? {
        var a = addr
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buf)
    }

    private static func openBoundUDPSocket(port: UInt16) -> Int32? {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }

        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian

        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }

    private static func openBroadcastSender() -> Int32? {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    private static func sendDiscoveryProbes(senderFD: Int32, interfaces: [InterfaceAddress]) {
        let key = SymmetricKey(data: udpKey)
        for iface in interfaces {
            let payload = Array(#"{"from":"app","ip":"\#(iface.localIP)"}"#.utf8)
            guard let packet = try? TuyaCodec.encode(cmd: TuyaCommand.reqDevInfo.rawValue, seq: 0, payload: payload, key: key) else {
                continue
            }
            var dest = sockaddr_in()
            dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            dest.sin_family = sa_family_t(AF_INET)
            dest.sin_port = UInt16(7000).bigEndian
            guard iface.broadcastIP.withCString({ inet_pton(AF_INET, $0, &dest.sin_addr) }) == 1 else {
                continue
            }
            packet.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                withUnsafePointer(to: &dest) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        _ = Darwin.sendto(senderFD, base, raw.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    /// Scans the local network for Tuya devices for `duration` seconds and persists valid LAN IPs.
    public static func scan(
        duration: TimeInterval = 2.5,
        onFound: (@Sendable (DiscoveredDevice) -> Void)? = nil
    ) async -> [String: DiscoveredDevice] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let ports: [UInt16] = [6666, 6667, 7000]
                var listeners: [Int32] = []
                for port in ports {
                    if let fd = openBoundUDPSocket(port: port) {
                        listeners.append(fd)
                    }
                }
                defer {
                    for fd in listeners { Darwin.close(fd) }
                }

                let senderFD = openBroadcastSender()
                defer {
                    if let senderFD { Darwin.close(senderFD) }
                }

                let interfaces = activeIPv4Interfaces()
                var found: [String: DiscoveredDevice] = [:]
                let start = Date()
                let deadline = start.addingTimeInterval(max(0.1, duration))
                var nextProbe = start

                var buf = [UInt8](repeating: 0, count: 4096)
                var pollFDs = listeners.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }

                while Date() < deadline {
                    if let senderFD, !interfaces.isEmpty, Date() >= nextProbe {
                        sendDiscoveryProbes(senderFD: senderFD, interfaces: interfaces)
                        nextProbe = Date().addingTimeInterval(0.8)
                    }

                    guard !pollFDs.isEmpty else {
                        Thread.sleep(forTimeInterval: 0.05)
                        continue
                    }

                    for i in pollFDs.indices { pollFDs[i].revents = 0 }
                    let remainingMs = max(1, min(100, Int32(deadline.timeIntervalSinceNow * 1000)))
                    let ready = pollFDs.withUnsafeMutableBufferPointer { bufPtr in
                        Darwin.poll(bufPtr.baseAddress, nfds_t(bufPtr.count), remainingMs)
                    }
                    guard ready > 0 else { continue }

                    for pfd in pollFDs where (pfd.revents & Int16(POLLIN)) != 0 {
                        while true {
                            var src = sockaddr_in()
                            var srcLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                            let n = withUnsafeMutablePointer(to: &src) {
                                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                                    Darwin.recvfrom(pfd.fd, &buf, buf.count, 0, $0, &srcLen)
                                }
                            }
                            if n <= 0 { break }
                            let fallbackIP = ipv4String(from: src.sin_addr) ?? ""
                            let datagram = Array(buf.prefix(n))
                            if let dev = decodeDatagram(datagram, fallbackIP: fallbackIP) {
                                let previous = found[dev.id]
                                found[dev.id] = dev
                                if previous != dev {
                                    DeviceCatalog.saveLANIP(dev.ip, for: dev.id)
                                    onFound?(dev)
                                }
                            }
                        }
                    }
                }

                continuation.resume(returning: found)
            }
        }
    }
}

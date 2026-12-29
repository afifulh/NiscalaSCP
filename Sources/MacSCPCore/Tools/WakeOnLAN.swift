import Darwin
import Foundation

public enum WakeOnLANError: LocalizedError, Equatable, Sendable {
    case invalidMACAddress(String)
    case invalidBroadcastAddress(String)
    case socketFailure(String)

    public var errorDescription: String? {
        switch self {
        case .invalidMACAddress(let mac):
            return "Invalid MAC address '\(mac)'. Use AA:BB:CC:DD:EE:FF, AA-BB-CC-DD-EE-FF, or AABB.CCDD.EEFF."
        case .invalidBroadcastAddress(let ip):
            return "Invalid IPv4 broadcast address '\(ip)'."
        case .socketFailure(let msg):
            return "Wake-on-LAN socket error: \(msg)"
        }
    }
}

public enum WakeOnLAN {
    /// Parses a MAC address in colon, hyphen, Cisco dotted, or bare 12-hex format into 6 raw bytes.
    public static func parseMAC(_ raw: String) -> [UInt8]? {
        let stripped = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ".", with: "")
        guard stripped.count == 12 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        var idx = stripped.startIndex
        for _ in 0..<6 {
            let next = stripped.index(idx, offsetBy: 2)
            guard let b = UInt8(stripped[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        return bytes
    }

    public static func formatMAC(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Builds a standard 102-byte Wake-on-LAN Magic Packet (6x 0xFF followed by 16x MAC).
    public static func buildMagicPacket(mac: String) throws -> Data {
        guard let macBytes = parseMAC(mac) else {
            throw WakeOnLANError.invalidMACAddress(mac)
        }
        var packet = Data(capacity: 102)
        packet.append(contentsOf: [UInt8](repeating: 0xFF, count: 6))
        for _ in 0..<16 {
            packet.append(contentsOf: macBytes)
        }
        return packet
    }

    /// Sends a Wake-on-LAN Magic Packet over UDP broadcast (default 255.255.255.255:9).
    public static func send(
        mac: String,
        broadcastAddress: String = "255.255.255.255",
        port: UInt16 = 9
    ) throws {
        let packet = try buildMagicPacket(mac: mac)
        guard SubnetCalculator.parseIPv4(broadcastAddress) != nil else {
            throw WakeOnLANError.invalidBroadcastAddress(broadcastAddress)
        }

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw WakeOnLANError.socketFailure(String(cString: strerror(errno)))
        }
        defer { Darwin.close(fd) }

        var broadcastEnable: Int32 = 1
        guard Darwin.setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcastEnable, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw WakeOnLANError.socketFailure(String(cString: strerror(errno)))
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, broadcastAddress, &addr.sin_addr) == 1 else {
            throw WakeOnLANError.invalidBroadcastAddress(broadcastAddress)
        }

        let sent: Int = packet.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return -1 }
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.sendto(fd, base, packet.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else {
            throw WakeOnLANError.socketFailure(String(cString: strerror(errno)))
        }
    }
}

import Foundation

public struct SubnetCalculation: Equatable, Sendable {
    public let inputIP: String
    public let prefixLength: Int
    public let networkAddress: String
    public let broadcastAddress: String
    public let firstUsableIP: String
    public let lastUsableIP: String
    public let subnetMask: String
    public let wildcardMask: String
    public let totalAddresses: UInt64
    public let usableHosts: UInt64
    public let ipClass: String
    public let isPrivate: Bool
    public let binaryMask: String
    public let cidrNotation: String
}

public struct SubnetSplitEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let cidr: String
    public let range: String
    public let broadcast: String
}

public enum SubnetCalculator {
    public static func calculate(cidr: String) -> SubnetCalculation? {
        let trimmed = cidr.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", maxSplits: 1).map(String.init)
        guard !parts.isEmpty else { return nil }

        guard let ip = parseIPv4(parts[0]) else { return nil }
        let prefix: Int
        if parts.count == 2 {
            guard let p = Int(parts[1]), (0...32).contains(p) else { return nil }
            prefix = p
        } else {
            prefix = 24
        }
        return calculate(ip: ip, prefixLength: prefix)
    }

    public static func calculate(ip: UInt32, prefixLength: Int) -> SubnetCalculation? {
        guard (0...32).contains(prefixLength) else { return nil }
        let mask: UInt32 = prefixLength == 0 ? 0 : (~UInt32(0) << UInt32(32 - prefixLength))
        let wildcard: UInt32 = ~mask
        let network: UInt32 = ip & mask
        let broadcast: UInt32 = network | wildcard
        let total: UInt64 = UInt64(1) << UInt64(32 - prefixLength)

        let firstUsable: UInt32
        let lastUsable: UInt32
        let usable: UInt64

        switch prefixLength {
        case 32:
            firstUsable = network
            lastUsable = network
            usable = 1
        case 31:
            // RFC 3021 point-to-point link
            firstUsable = network
            lastUsable = broadcast
            usable = 2
        default:
            firstUsable = network &+ 1
            lastUsable = broadcast &- 1
            usable = total >= 2 ? (total - 2) : 0
        }

        let firstOctet = (ip >> 24) & 0xFF
        let ipClass: String
        switch firstOctet {
        case 0...127: ipClass = "Class A"
        case 128...191: ipClass = "Class B"
        case 192...223: ipClass = "Class C"
        case 224...239: ipClass = "Class D (Multicast)"
        default: ipClass = "Class E (Reserved)"
        }

        let isPrivate = isRFC1918OrLocal(network)
        let binaryMask = formatBinaryIPv4(mask)

        return SubnetCalculation(
            inputIP: formatIPv4(ip),
            prefixLength: prefixLength,
            networkAddress: formatIPv4(network),
            broadcastAddress: formatIPv4(broadcast),
            firstUsableIP: formatIPv4(firstUsable),
            lastUsableIP: formatIPv4(lastUsable),
            subnetMask: formatIPv4(mask),
            wildcardMask: formatIPv4(wildcard),
            totalAddresses: total,
            usableHosts: usable,
            ipClass: ipClass,
            isPrivate: isPrivate,
            binaryMask: binaryMask,
            cidrNotation: "\(formatIPv4(network))/\(prefixLength)"
        )
    }

    /// Splits a subnet into equal child subnets of `targetPrefix` (capped at 64 rows for UI safety).
    public static func split(cidr: String, intoPrefix targetPrefix: Int, maxResults: Int = 64) -> [SubnetSplitEntry] {
        guard let base = calculate(cidr: cidr),
              let baseNet = parseIPv4(base.networkAddress),
              targetPrefix > base.prefixLength,
              targetPrefix <= 32 else { return [] }

        let shift = targetPrefix - base.prefixLength
        let count = shift >= 16 ? maxResults : min(1 << shift, maxResults)
        let step: UInt64 = UInt64(1) << UInt64(32 - targetPrefix)
        var results: [SubnetSplitEntry] = []
        results.reserveCapacity(count)

        for i in 0..<count {
            let childNet = UInt32(truncatingIfNeeded: UInt64(baseNet) + UInt64(i) * step)
            guard let calc = calculate(ip: childNet, prefixLength: targetPrefix) else { continue }
            results.append(SubnetSplitEntry(
                id: calc.cidrNotation,
                cidr: calc.cidrNotation,
                range: "\(calc.firstUsableIP) – \(calc.lastUsableIP)",
                broadcast: calc.broadcastAddress
            ))
        }
        return results
    }

    public static func parseIPv4(_ string: String) -> UInt32? {
        let octets = string.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in octets {
            guard !part.isEmpty, part.count <= 3, let val = UInt8(part) else { return nil }
            result = (result << 8) | UInt32(val)
        }
        return result
    }

    public static func formatIPv4(_ ip: UInt32) -> String {
        "\((ip >> 24) & 0xFF).\((ip >> 16) & 0xFF).\((ip >> 8) & 0xFF).\(ip & 0xFF)"
    }

    private static func formatBinaryIPv4(_ ip: UInt32) -> String {
        (0..<4).map { idx in
            let byte = (ip >> UInt32((3 - idx) * 8)) & 0xFF
            let bin = String(byte, radix: 2)
            return String(repeating: "0", count: max(0, 8 - bin.count)) + bin
        }.joined(separator: ".")
    }

    private static func isRFC1918OrLocal(_ ip: UInt32) -> Bool {
        let a = (ip >> 24) & 0xFF
        let b = (ip >> 16) & 0xFF
        if a == 10 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 127 { return true }
        if a == 169 && b == 254 { return true }
        if a == 100 && (64...127).contains(b) { return true } // CGNAT / Tailscale
        return false
    }
}

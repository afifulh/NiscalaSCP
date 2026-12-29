import Foundation

public enum DHCPMessageType: UInt8, Codable, Sendable {
    case discover = 1
    case offer = 2
    case request = 3
    case decline = 4
    case ack = 5
    case nak = 6
    case release = 7
    case inform = 8

    public var displayName: String {
        switch self {
        case .discover: return "DISCOVER"
        case .offer: return "OFFER"
        case .request: return "REQUEST"
        case .decline: return "DECLINE"
        case .ack: return "ACK"
        case .nak: return "NAK"
        case .release: return "RELEASE"
        case .inform: return "INFORM"
        }
    }
}

public struct DHCPPacket: Equatable, Sendable {
    public static let magicCookie: [UInt8] = [0x63, 0x82, 0x53, 0x63]
    public static let minHeaderSize = 240 // 236 BOOTP + 4-byte magic cookie
    public static let maxPacketSize = 1500

    public var op: UInt8 // 1 = BOOTREQUEST, 2 = BOOTREPLY
    public var htype: UInt8 // 1 = Ethernet
    public var hlen: UInt8 // 6 = Ethernet MAC
    public var hops: UInt8
    public var xid: UInt32
    public var secs: UInt16
    public var flags: UInt16
    public var ciaddr: UInt32
    public var yiaddr: UInt32
    public var siaddr: UInt32
    public var giaddr: UInt32
    public var chaddr: [UInt8] // 6 bytes for Ethernet
    public var sname: String
    public var file: String

    // Decoded / encoded DHCP options
    public var messageType: DHCPMessageType?
    public var requestedIP: UInt32?
    public var serverIdentifier: UInt32?
    public var subnetMask: UInt32?
    public var router: UInt32?
    public var dnsServers: [UInt32]
    public var leaseTime: UInt32?
    public var hostname: String?
    public var tftpServerName: String? // Option 66
    public var bootfileName: String?   // Option 67

    public init(
        op: UInt8 = 1,
        htype: UInt8 = 1,
        hlen: UInt8 = 6,
        hops: UInt8 = 0,
        xid: UInt32 = 0,
        secs: UInt16 = 0,
        flags: UInt16 = 0,
        ciaddr: UInt32 = 0,
        yiaddr: UInt32 = 0,
        siaddr: UInt32 = 0,
        giaddr: UInt32 = 0,
        chaddr: [UInt8] = [0, 0, 0, 0, 0, 0],
        sname: String = "",
        file: String = "",
        messageType: DHCPMessageType? = nil,
        requestedIP: UInt32? = nil,
        serverIdentifier: UInt32? = nil,
        subnetMask: UInt32? = nil,
        router: UInt32? = nil,
        dnsServers: [UInt32] = [],
        leaseTime: UInt32? = nil,
        hostname: String? = nil,
        tftpServerName: String? = nil,
        bootfileName: String? = nil
    ) {
        self.op = op
        self.htype = htype
        self.hlen = hlen
        self.hops = hops
        self.xid = xid
        self.secs = secs
        self.flags = flags
        self.ciaddr = ciaddr
        self.yiaddr = yiaddr
        self.siaddr = siaddr
        self.giaddr = giaddr
        self.chaddr = Array(chaddr.prefix(6))
        self.sname = sname
        self.file = file
        self.messageType = messageType
        self.requestedIP = requestedIP
        self.serverIdentifier = serverIdentifier
        self.subnetMask = subnetMask
        self.router = router
        self.dnsServers = dnsServers
        self.leaseTime = leaseTime
        self.hostname = hostname
        self.tftpServerName = tftpServerName
        self.bootfileName = bootfileName
    }

    public var macAddressString: String {
        WakeOnLAN.formatMAC(chaddr)
    }

    public var isBroadcastFlagSet: Bool {
        (flags & 0x8000) != 0
    }

    public static func decode(from data: Data) -> DHCPPacket? {
        guard data.count >= minHeaderSize, data.count <= maxPacketSize else { return nil }
        let bytes = [UInt8](data)

        // Verify DHCP magic cookie at offset 236..239
        guard bytes[236] == magicCookie[0],
              bytes[237] == magicCookie[1],
              bytes[238] == magicCookie[2],
              bytes[239] == magicCookie[3] else {
            return nil
        }

        let op = bytes[0]
        let htype = bytes[1]
        let hlen = bytes[2]
        let hops = bytes[3]
        guard hlen >= 1 && hlen <= 16 else { return nil }

        let xid = readUInt32BE(bytes, 4)
        let secs = readUInt16BE(bytes, 8)
        let flags = readUInt16BE(bytes, 10)
        let ciaddr = readUInt32BE(bytes, 12)
        let yiaddr = readUInt32BE(bytes, 16)
        let siaddr = readUInt32BE(bytes, 20)
        let giaddr = readUInt32BE(bytes, 24)
        let macLen = min(Int(hlen), 6)
        let chaddr = Array(bytes[28..<(28 + macLen)])
        let sname = readNullTerminatedASCII(bytes, offset: 44, maxLength: 64)
        let file = readNullTerminatedASCII(bytes, offset: 108, maxLength: 128)

        var packet = DHCPPacket(
            op: op,
            htype: htype,
            hlen: hlen,
            hops: hops,
            xid: xid,
            secs: secs,
            flags: flags,
            ciaddr: ciaddr,
            yiaddr: yiaddr,
            siaddr: siaddr,
            giaddr: giaddr,
            chaddr: chaddr,
            sname: sname,
            file: file
        )

        // Parse TLV options starting at offset 240 with strict bounds checking
        var idx = 240
        while idx < bytes.count {
            let code = bytes[idx]
            idx += 1
            if code == 0 { continue } // Pad
            if code == 255 { break }  // End
            guard idx < bytes.count else { break }
            let len = Int(bytes[idx])
            idx += 1
            guard idx + len <= bytes.count else { break }
            let slice = Array(bytes[idx..<(idx + len)])
            idx += len

            switch code {
            case 53 where len == 1:
                packet.messageType = DHCPMessageType(rawValue: slice[0])
            case 50 where len == 4:
                packet.requestedIP = readUInt32BE(slice, 0)
            case 54 where len == 4:
                packet.serverIdentifier = readUInt32BE(slice, 0)
            case 1 where len == 4:
                packet.subnetMask = readUInt32BE(slice, 0)
            case 3 where len >= 4:
                packet.router = readUInt32BE(slice, 0)
            case 6 where len >= 4 && len % 4 == 0:
                var dns: [UInt32] = []
                for offset in stride(from: 0, to: len, by: 4) {
                    dns.append(readUInt32BE(slice, offset))
                }
                packet.dnsServers = dns
            case 51 where len == 4:
                packet.leaseTime = readUInt32BE(slice, 0)
            case 12 where len > 0:
                packet.hostname = sanitizeControlChars(String(bytes: slice, encoding: .utf8) ?? "")
            case 66 where len > 0:
                packet.tftpServerName = sanitizeControlChars(String(bytes: slice, encoding: .utf8) ?? "")
            case 67 where len > 0:
                packet.bootfileName = sanitizeControlChars(String(bytes: slice, encoding: .utf8) ?? "")
            default:
                break
            }
        }

        return packet
    }

    public func encode() -> Data {
        var bytes = [UInt8](repeating: 0, count: 240)
        bytes[0] = op
        bytes[1] = htype
        bytes[2] = hlen
        bytes[3] = hops
        writeUInt32BE(&bytes, 4, xid)
        writeUInt16BE(&bytes, 8, secs)
        writeUInt16BE(&bytes, 10, flags)
        writeUInt32BE(&bytes, 12, ciaddr)
        writeUInt32BE(&bytes, 16, yiaddr)
        writeUInt32BE(&bytes, 20, siaddr)
        writeUInt32BE(&bytes, 24, giaddr)
        for (i, b) in chaddr.prefix(16).enumerated() {
            bytes[28 + i] = b
        }
        writeFixedASCII(&bytes, offset: 44, maxLength: 64, string: sname)
        writeFixedASCII(&bytes, offset: 108, maxLength: 128, string: file)

        bytes[236] = Self.magicCookie[0]
        bytes[237] = Self.magicCookie[1]
        bytes[238] = Self.magicCookie[2]
        bytes[239] = Self.magicCookie[3]

        var options: [UInt8] = []
        if let msg = messageType {
            options.append(contentsOf: [53, 1, msg.rawValue])
        }
        if let sid = serverIdentifier {
            options.append(contentsOf: [54, 4])
            appendUInt32BE(&options, sid)
        }
        if let lease = leaseTime {
            options.append(contentsOf: [51, 4])
            appendUInt32BE(&options, lease)
        }
        if let mask = subnetMask {
            options.append(contentsOf: [1, 4])
            appendUInt32BE(&options, mask)
        }
        if let rtr = router {
            options.append(contentsOf: [3, 4])
            appendUInt32BE(&options, rtr)
        }
        if !dnsServers.isEmpty {
            let capped = Array(dnsServers.prefix(4))
            options.append(contentsOf: [6, UInt8(capped.count * 4)])
            for dns in capped {
                appendUInt32BE(&options, dns)
            }
        }
        if let req = requestedIP {
            options.append(contentsOf: [50, 4])
            appendUInt32BE(&options, req)
        }
        if let host = hostname, !host.isEmpty {
            let raw = Array(host.utf8.prefix(253))
            options.append(contentsOf: [12, UInt8(raw.count)])
            options.append(contentsOf: raw)
        }
        if let tftp = tftpServerName, !tftp.isEmpty {
            let raw = Array(tftp.utf8.prefix(253))
            options.append(contentsOf: [66, UInt8(raw.count)])
            options.append(contentsOf: raw)
        }
        if let boot = bootfileName, !boot.isEmpty {
            let raw = Array(boot.utf8.prefix(253))
            options.append(contentsOf: [67, UInt8(raw.count)])
            options.append(contentsOf: raw)
        }
        options.append(255) // End option

        var data = Data(bytes)
        data.append(contentsOf: options)
        // RFC 2131 minimum BOOTP/DHCP payload is 300 bytes
        if data.count < 300 {
            data.append(Data(repeating: 0, count: 300 - data.count))
        }
        return data
    }

    private static func readUInt16BE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
    }

    private static func readUInt32BE(_ b: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(b[offset]) << 24)
            | (UInt32(b[offset + 1]) << 16)
            | (UInt32(b[offset + 2]) << 8)
            | UInt32(b[offset + 3])
    }

    private func writeUInt16BE(_ b: inout [UInt8], _ offset: Int, _ value: UInt16) {
        b[offset] = UInt8((value >> 8) & 0xFF)
        b[offset + 1] = UInt8(value & 0xFF)
    }

    private func writeUInt32BE(_ b: inout [UInt8], _ offset: Int, _ value: UInt32) {
        b[offset] = UInt8((value >> 24) & 0xFF)
        b[offset + 1] = UInt8((value >> 16) & 0xFF)
        b[offset + 2] = UInt8((value >> 8) & 0xFF)
        b[offset + 3] = UInt8(value & 0xFF)
    }

    private func appendUInt32BE(_ out: inout [UInt8], _ value: UInt32) {
        out.append(UInt8((value >> 24) & 0xFF))
        out.append(UInt8((value >> 16) & 0xFF))
        out.append(UInt8((value >> 8) & 0xFF))
        out.append(UInt8(value & 0xFF))
    }

    private static func readNullTerminatedASCII(_ b: [UInt8], offset: Int, maxLength: Int) -> String {
        var slice: [UInt8] = []
        for i in offset..<(offset + maxLength) {
            if b[i] == 0 { break }
            slice.append(b[i])
        }
        return sanitizeControlChars(String(bytes: slice, encoding: .utf8) ?? "")
    }

    private func writeFixedASCII(_ b: inout [UInt8], offset: Int, maxLength: Int, string: String) {
        let raw = Array(string.utf8.prefix(maxLength - 1))
        for (i, ch) in raw.enumerated() {
            b[offset + i] = ch
        }
    }

    private static func sanitizeControlChars(_ input: String) -> String {
        String(input.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F })
    }
}

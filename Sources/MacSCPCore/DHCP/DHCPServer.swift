import Darwin
import Foundation

public struct DHCPStaticReservation: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var macAddress: String
    public var ipAddress: String
    public var label: String

    public init(id: UUID = UUID(), macAddress: String, ipAddress: String, label: String = "") {
        self.id = id
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.label = label
    }
}

public struct DHCPLease: Identifiable, Equatable, Sendable {
    public var id: String { macAddress }
    public let macAddress: String
    public let ipAddress: String
    public let hostname: String
    public let expiresAt: Date
    public let isStatic: Bool

    public init(macAddress: String, ipAddress: String, hostname: String, expiresAt: Date, isStatic: Bool) {
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.hostname = hostname
        self.expiresAt = expiresAt
        self.isStatic = isStatic
    }
}

public struct DHCPServerEvent: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let messageType: String
    public let macAddress: String
    public let ipAddress: String
    public let detail: String

    public init(messageType: String, macAddress: String, ipAddress: String, detail: String) {
        self.messageType = messageType
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.detail = detail
    }
}

public struct DHCPServerConfig: Sendable {
    public let serverIP: String
    public let listenPort: UInt16
    public let replyPort: UInt16
    public let replyHostOverride: String? // Used for loopback testing
    public let poolStart: String
    public let poolEnd: String
    public let subnetMask: String
    public let router: String
    public let dnsServers: [String]
    public let leaseSeconds: UInt32
    public let bootServer: String?
    public let bootFilename: String?
    public let staticReservations: [DHCPStaticReservation]

    public init(
        serverIP: String,
        listenPort: UInt16 = 67,
        replyPort: UInt16 = 68,
        replyHostOverride: String? = nil,
        poolStart: String,
        poolEnd: String,
        subnetMask: String = "255.255.255.0",
        router: String = "",
        dnsServers: [String] = ["1.1.1.1", "8.8.8.8"],
        leaseSeconds: UInt32 = 3600,
        bootServer: String? = nil,
        bootFilename: String? = nil,
        staticReservations: [DHCPStaticReservation] = []
    ) {
        self.serverIP = serverIP
        self.listenPort = listenPort
        self.replyPort = replyPort
        self.replyHostOverride = replyHostOverride
        self.poolStart = poolStart
        self.poolEnd = poolEnd
        self.subnetMask = subnetMask
        self.router = router
        self.dnsServers = dnsServers
        self.leaseSeconds = leaseSeconds
        self.bootServer = bootServer
        self.bootFilename = bootFilename
        self.staticReservations = staticReservations
    }
}

public enum DHCPServerError: LocalizedError, Sendable {
    case invalidConfiguration(String)
    case bindFailed(port: UInt16, reason: String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let msg):
            return "Invalid DHCP configuration: \(msg)"
        case .bindFailed(let port, let reason):
            if port < 1024 {
                return "Unable to bind UDP port \(port) (\(reason)). Port 67 requires root privileges on macOS, or use an unprivileged port (e.g. 1067) for testing."
            }
            return "Unable to bind UDP port \(port): \(reason)"
        }
    }
}

public final class DHCPServer: @unchecked Sendable {
    private static let maxLeases = 4096

    private let lock = NSLock()
    private var socketFD: Int32 = -1
    private var running = false
    private var config: DHCPServerConfig?
    private var leases: [String: DHCPLease] = [:] // keyed by normalized MAC
    private var onUpdate: (@Sendable (DHCPServerEvent, [DHCPLease]) -> Void)?

    public private(set) var boundPort: UInt16 = 0

    public init() {}

    deinit {
        stop()
    }

    public func start(
        config: DHCPServerConfig,
        onUpdate: @escaping @Sendable (DHCPServerEvent, [DHCPLease]) -> Void
    ) throws {
        stop()

        guard let serverIPVal = SubnetCalculator.parseIPv4(config.serverIP) else {
            throw DHCPServerError.invalidConfiguration("Server IP '\(config.serverIP)' is not valid IPv4.")
        }
        guard let startIP = SubnetCalculator.parseIPv4(config.poolStart),
              let endIP = SubnetCalculator.parseIPv4(config.poolEnd),
              startIP <= endIP else {
            throw DHCPServerError.invalidConfiguration("Pool start must be <= pool end and valid IPv4.")
        }
        guard SubnetCalculator.parseIPv4(config.subnetMask) != nil else {
            throw DHCPServerError.invalidConfiguration("Subnet mask '\(config.subnetMask)' is not valid IPv4.")
        }
        if endIP - startIP > UInt32(Self.maxLeases) {
            throw DHCPServerError.invalidConfiguration("Pool range exceeds maximum supported size (\(Self.maxLeases) addresses).")
        }
        _ = serverIPVal

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw DHCPServerError.bindFailed(port: config.listenPort, reason: String(cString: strerror(errno)))
        }

        var yes: Int32 = 1
        Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        Darwin.setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 0, tv_usec: 250_000)
        Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = config.listenPort.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY)

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(fd)
            throw DHCPServerError.bindFailed(port: config.listenPort, reason: reason)
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let gotName = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLen)
            }
        }
        let actualPort = gotName == 0 ? UInt16(bigEndian: boundAddr.sin_port) : config.listenPort

        lock.lock()
        self.socketFD = fd
        self.running = true
        self.config = config
        self.boundPort = actualPort
        self.leases.removeAll()
        self.onUpdate = onUpdate
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.receiveLoop(fd: fd)
        }
    }

    public func stop() {
        lock.lock()
        let fd = socketFD
        running = false
        socketFD = -1
        boundPort = 0
        lock.unlock()

        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    public func currentLeases() -> [DHCPLease] {
        lock.lock()
        defer { lock.unlock() }
        pruneExpiredLocked()
        return Array(leases.values).sorted { $0.ipAddress < $1.ipAddress }
    }

    private func receiveLoop(fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: DHCPPacket.maxPacketSize)
        while true {
            lock.lock()
            let stillRunning = running && socketFD == fd
            lock.unlock()
            if !stillRunning { break }

            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &sender) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.recvfrom(fd, &buffer, buffer.count, 0, sockPtr, &senderLen)
                }
            }
            if n <= 0 { continue }

            let data = Data(buffer[0..<n])
            guard let request = DHCPPacket.decode(from: data), request.op == 1 else { continue }
            handleRequest(request, fd: fd, sender: sender)
        }
    }

    private func handleRequest(_ req: DHCPPacket, fd: Int32, sender: sockaddr_in) {
        lock.lock()
        guard let cfg = config else {
            lock.unlock()
            return
        }
        pruneExpiredLocked()

        guard let msgType = req.messageType else {
            lock.unlock()
            return
        }

        let mac = req.macAddressString
        let serverIP = SubnetCalculator.parseIPv4(cfg.serverIP) ?? 0
        let subnetMask = SubnetCalculator.parseIPv4(cfg.subnetMask) ?? 0xFFFFFF00
        let routerIP = SubnetCalculator.parseIPv4(cfg.router)
        let dnsIPs = cfg.dnsServers.compactMap { SubnetCalculator.parseIPv4($0) }

        var reply: DHCPPacket?
        var event: DHCPServerEvent?

        switch msgType {
        case .discover:
            if let assignedIP = allocateIP(forMAC: mac, requested: req.requestedIP, cfg: cfg) {
                let ipStr = SubnetCalculator.formatIPv4(assignedIP.ip)
                reply = buildReply(
                    for: req,
                    type: .offer,
                    yiaddr: assignedIP.ip,
                    serverIP: serverIP,
                    subnetMask: subnetMask,
                    router: routerIP,
                    dns: dnsIPs,
                    cfg: cfg
                )
                event = DHCPServerEvent(
                    messageType: "OFFER",
                    macAddress: mac,
                    ipAddress: ipStr,
                    detail: "Offered \(ipStr) to \(req.hostname ?? mac)"
                )
            } else {
                event = DHCPServerEvent(
                    messageType: "DISCOVER",
                    macAddress: mac,
                    ipAddress: "—",
                    detail: "Pool exhausted — no IP available"
                )
            }

        case .request:
            // Ignore requests explicitly addressed to a different DHCP server
            if let sid = req.serverIdentifier, sid != serverIP {
                lock.unlock()
                return
            }
            let targetReq = req.requestedIP ?? (req.ciaddr != 0 ? req.ciaddr : nil)
            if let assigned = allocateIP(forMAC: mac, requested: targetReq, cfg: cfg) {
                let ipStr = SubnetCalculator.formatIPv4(assigned.ip)
                let lease = DHCPLease(
                    macAddress: mac,
                    ipAddress: ipStr,
                    hostname: req.hostname ?? assigned.label,
                    expiresAt: Date().addingTimeInterval(TimeInterval(cfg.leaseSeconds)),
                    isStatic: assigned.isStatic
                )
                leases[mac] = lease
                reply = buildReply(
                    for: req,
                    type: .ack,
                    yiaddr: assigned.ip,
                    serverIP: serverIP,
                    subnetMask: subnetMask,
                    router: routerIP,
                    dns: dnsIPs,
                    cfg: cfg
                )
                event = DHCPServerEvent(
                    messageType: "ACK",
                    macAddress: mac,
                    ipAddress: ipStr,
                    detail: "Leased \(ipStr) (\(cfg.leaseSeconds)s)"
                )
            } else {
                reply = DHCPPacket(
                    op: 2,
                    htype: req.htype,
                    hlen: req.hlen,
                    xid: req.xid,
                    flags: req.flags,
                    chaddr: req.chaddr,
                    messageType: .nak,
                    serverIdentifier: serverIP
                )
                event = DHCPServerEvent(
                    messageType: "NAK",
                    macAddress: mac,
                    ipAddress: targetReq.map { SubnetCalculator.formatIPv4($0) } ?? "—",
                    detail: "Requested IP unavailable"
                )
            }

        case .release:
            let released = leases.removeValue(forKey: mac)
            event = DHCPServerEvent(
                messageType: "RELEASE",
                macAddress: mac,
                ipAddress: released?.ipAddress ?? SubnetCalculator.formatIPv4(req.ciaddr),
                detail: "Client released lease"
            )

        case .decline:
            let declined = leases.removeValue(forKey: mac)
            event = DHCPServerEvent(
                messageType: "DECLINE",
                macAddress: mac,
                ipAddress: declined?.ipAddress ?? "—",
                detail: "Client declined IP"
            )

        case .inform:
            reply = buildReply(
                for: req,
                type: .ack,
                yiaddr: 0,
                serverIP: serverIP,
                subnetMask: subnetMask,
                router: routerIP,
                dns: dnsIPs,
                cfg: cfg
            )
            event = DHCPServerEvent(
                messageType: "INFORM",
                macAddress: mac,
                ipAddress: SubnetCalculator.formatIPv4(req.ciaddr),
                detail: "Sent network options"
            )

        case .offer, .ack, .nak:
            break
        }

        let snapshotLeases = Array(leases.values).sorted { $0.ipAddress < $1.ipAddress }
        let callback = onUpdate
        lock.unlock()

        if let reply {
            sendReply(reply, fd: fd, cfg: cfg, fallbackSender: sender)
        }
        if let event {
            callback?(event, snapshotLeases)
        }
    }

    private func buildReply(
        for req: DHCPPacket,
        type: DHCPMessageType,
        yiaddr: UInt32,
        serverIP: UInt32,
        subnetMask: UInt32,
        router: UInt32?,
        dns: [UInt32],
        cfg: DHCPServerConfig
    ) -> DHCPPacket {
        let bootServerIP = cfg.bootServer.flatMap { SubnetCalculator.parseIPv4($0) } ?? 0
        let bootFile = (cfg.bootFilename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bootSrv = (cfg.bootServer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return DHCPPacket(
            op: 2,
            htype: req.htype,
            hlen: req.hlen,
            xid: req.xid,
            flags: req.flags,
            ciaddr: type == .ack && yiaddr == 0 ? req.ciaddr : 0,
            yiaddr: yiaddr,
            siaddr: bootServerIP,
            giaddr: req.giaddr,
            chaddr: req.chaddr,
            sname: bootSrv,
            file: bootFile,
            messageType: type,
            serverIdentifier: serverIP,
            subnetMask: subnetMask,
            router: router,
            dnsServers: dns,
            leaseTime: yiaddr == 0 ? nil : cfg.leaseSeconds,
            tftpServerName: bootSrv.isEmpty ? nil : bootSrv,
            bootfileName: bootFile.isEmpty ? nil : bootFile
        )
    }

    private func sendReply(_ reply: DHCPPacket, fd: Int32, cfg: DHCPServerConfig, fallbackSender: sockaddr_in) {
        let data = reply.encode()
        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = cfg.replyPort.bigEndian

        if let override = cfg.replyHostOverride {
            inet_pton(AF_INET, override, &dest.sin_addr)
        } else if reply.isBroadcastFlagSet || reply.ciaddr == 0 {
            inet_pton(AF_INET, "255.255.255.255", &dest.sin_addr)
        } else {
            dest.sin_addr = fallbackSender.sin_addr
        }

        _ = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return -1 }
            return withUnsafePointer(to: &dest) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.sendto(fd, base, data.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    private func allocateIP(
        forMAC mac: String,
        requested: UInt32?,
        cfg: DHCPServerConfig
    ) -> (ip: UInt32, isStatic: Bool, label: String)? {
        // 1. Static reservation takes precedence
        for res in cfg.staticReservations {
            if let resBytes = WakeOnLAN.parseMAC(res.macAddress),
               WakeOnLAN.formatMAC(resBytes) == mac,
               let resIP = SubnetCalculator.parseIPv4(res.ipAddress) {
                return (resIP, true, res.label)
            }
        }

        // 2. Existing unexpired lease for same MAC
        if let existing = leases[mac],
           existing.expiresAt > Date(),
           let existingIP = SubnetCalculator.parseIPv4(existing.ipAddress) {
            return (existingIP, existing.isStatic, existing.hostname)
        }

        guard let startIP = SubnetCalculator.parseIPv4(cfg.poolStart),
              let endIP = SubnetCalculator.parseIPv4(cfg.poolEnd),
              startIP <= endIP else { return nil }

        let serverIP = SubnetCalculator.parseIPv4(cfg.serverIP)
        var usedIPs = Set(leases.values.compactMap { SubnetCalculator.parseIPv4($0.ipAddress) })
        if let serverIP { usedIPs.insert(serverIP) }
        for res in cfg.staticReservations {
            if let ip = SubnetCalculator.parseIPv4(res.ipAddress) {
                usedIPs.insert(ip)
            }
        }

        // 3. Honor client's requested IP if inside pool and free
        if let reqIP = requested, reqIP >= startIP, reqIP <= endIP, !usedIPs.contains(reqIP) {
            return (reqIP, false, "")
        }

        // 4. First available IP in pool
        var candidate = startIP
        while candidate <= endIP {
            if !usedIPs.contains(candidate) {
                return (candidate, false, "")
            }
            if candidate == UInt32.max { break }
            candidate += 1
        }
        return nil
    }

    private func pruneExpiredLocked() {
        let now = Date()
        leases = leases.filter { $0.value.isStatic || $0.value.expiresAt > now }
    }
}

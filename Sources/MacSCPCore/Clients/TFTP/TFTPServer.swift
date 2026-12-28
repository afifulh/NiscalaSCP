import Darwin
import Foundation

public struct TFTPServerEvent: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let clientIP: String
    public let direction: String // "GET" or "PUT"
    public let filename: String
    public let bytes: Int64
    public let status: String
    public let isError: Bool

    public init(clientIP: String, direction: String, filename: String, bytes: Int64, status: String, isError: Bool = false) {
        self.clientIP = clientIP
        self.direction = direction
        self.filename = filename
        self.bytes = bytes
        self.status = status
        self.isError = isError
    }
}

public struct TFTPServerConfig: Sendable {
    public let rootDirectory: URL
    public let port: UInt16
    public let allowWrite: Bool
    public let maxBlockSize: Int

    public init(rootDirectory: URL, port: UInt16 = 6969, allowWrite: Bool = false, maxBlockSize: Int = 1468) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.port = port
        self.allowWrite = allowWrite
        self.maxBlockSize = max(512, min(65464, maxBlockSize))
    }
}

public final class TFTPServer: @unchecked Sendable {
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var config: TFTPServerConfig?
    public private(set) var boundPort: UInt16 = 0
    public private(set) var isRunning: Bool = false

    public init() {}

    public func start(config: TFTPServerConfig, onEvent: @escaping @Sendable (TFTPServerEvent) -> Void) throws {
        stop()

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: config.rootDirectory.path, isDirectory: &isDir), isDir.boolValue else {
            throw MacSCPError.invalidConfiguration("TFTP root directory does not exist: \(config.rootDirectory.path)")
        }

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw MacSCPError.connectionFailed("Unable to create TFTP server UDP socket.")
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = config.port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if bindRC != 0 {
            let errCode = errno
            Darwin.close(fd)
            if errCode == EACCES && config.port < 1024 {
                throw MacSCPError.connectionFailed("Port \(config.port) requires root privileges on macOS. Use port 6969 or higher.")
            }
            throw MacSCPError.connectionFailed("Failed to bind UDP port \(config.port): \(String(cString: strerror(errCode)))")
        }

        // Query actual bound port (useful when config.port == 0 for tests)
        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.getsockname(fd, saPtr, &boundLen)
            }
        }
        let actualPort = UInt16(bigEndian: boundAddr.sin_port)

        lock.lock()
        self.listenFD = fd
        self.config = config
        self.boundPort = actualPort
        self.isRunning = true

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            self?.handleIncomingRequest(listenFD: fd, config: config, onEvent: onEvent)
        }
        source.resume()
        self.readSource = source
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        readSource?.cancel()
        readSource = nil
        if listenFD >= 0 {
            Darwin.close(listenFD)
            listenFD = -1
        }
        isRunning = false
        boundPort = 0
        config = nil
        lock.unlock()
    }

    // MARK: - Path Resolution (Strict Anti-Traversal)

    public static func resolveSafePath(filename: String, rootDirectory: URL) -> URL? {
        let cleaned = filename
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleaned.isEmpty else { return nil }
        // Reject explicit traversal segments
        let components = cleaned.split(separator: "/")
        if components.contains("..") { return nil }

        let rootStd = rootDirectory.standardizedFileURL.path
        let candidate = rootDirectory.appendingPathComponent(cleaned).standardizedFileURL
        let rootPrefix = rootStd.hasSuffix("/") ? rootStd : rootStd + "/"
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    // MARK: - Local LAN IPv4 Discovery

    public static func localIPv4Addresses() -> [(interface: String, ip: String)] {
        var result: [(String, String)] = []
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return result }
        defer { freeifaddrs(ifaddrPtr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               let sa = current.pointee.ifa_addr,
               sa.pointee.sa_family == UInt8(AF_INET) {
                var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let iface = String(cString: current.pointee.ifa_name)
                    let ip = String(decoding: hostBuf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    result.append((iface, ip))
                }
            }
            ptr = current.pointee.ifa_next
        }
        return result
    }

    // MARK: - Request Dispatch

    private func handleIncomingRequest(
        listenFD: Int32,
        config: TFTPServerConfig,
        onEvent: @escaping @Sendable (TFTPServerEvent) -> Void
    ) {
        var buffer = [UInt8](repeating: 0, count: 2048)
        var clientAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &clientAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.recvfrom(listenFD, &buffer, buffer.count, 0, saPtr, &addrLen)
            }
        }
        guard n > 0, let packet = TFTPPacket.decode(Data(buffer[..<n])) else { return }
        let ipStr = Self.ipString(from: clientAddr)

        let capturedAddr = clientAddr
        switch packet {
        case let .rrq(filename, _, options):
            DispatchQueue.global(qos: .userInitiated).async {
                Self.handleRRQ(filename: filename, options: options, clientAddr: capturedAddr, clientIP: ipStr, config: config, onEvent: onEvent)
            }
        case let .wrq(filename, _, options):
            DispatchQueue.global(qos: .userInitiated).async {
                Self.handleWRQ(filename: filename, options: options, clientAddr: capturedAddr, clientIP: ipStr, config: config, onEvent: onEvent)
            }
        default:
            break
        }
    }

    private static func handleRRQ(
        filename: String,
        options: [String: String],
        clientAddr: sockaddr_in,
        clientIP: String,
        config: TFTPServerConfig,
        onEvent: @Sendable (TFTPServerEvent) -> Void
    ) {
        let sock = makeTransferSocket()
        guard sock >= 0 else { return }
        defer { Darwin.close(sock) }

        guard let fileURL = resolveSafePath(filename: filename, rootDirectory: config.rootDirectory) else {
            sendPacket(.error(code: TFTPErrorCode.accessViolation.rawValue, message: "Access violation"), to: clientAddr, socket: sock)
            onEvent(TFTPServerEvent(clientIP: clientIP, direction: "GET", filename: filename, bytes: 0, status: "Denied (path traversal)", isError: true))
            return
        }

        guard FileManager.default.fileExists(atPath: fileURL.path),
              let handle = try? FileHandle(forReadingFrom: fileURL) else {
            sendPacket(.error(code: TFTPErrorCode.fileNotFound.rawValue, message: "File not found"), to: clientAddr, socket: sock)
            onEvent(TFTPServerEvent(clientIP: clientIP, direction: "GET", filename: filename, bytes: 0, status: "File not found", isError: true))
            return
        }
        defer { try? handle.close() }

        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let totalSize = (attrs?[.size] as? Int64) ?? 0

        var blockSize = 512
        var oackOpts: [String: String] = [:]
        if let reqBlk = options["blksize"].flatMap(Int.init) {
            blockSize = max(8, min(config.maxBlockSize, reqBlk))
            oackOpts["blksize"] = "\(blockSize)"
        }
        if options["tsize"] != nil {
            oackOpts["tsize"] = "\(totalSize)"
        }

        if !oackOpts.isEmpty {
            let oackData = TFTPPacket.oack(options: oackOpts).encode()
            guard sendAndAwaitAck(packetData: oackData, expectedBlock: 0, to: clientAddr, socket: sock) else {
                onEvent(TFTPServerEvent(clientIP: clientIP, direction: "GET", filename: filename, bytes: 0, status: "OACK timeout", isError: true))
                return
            }
        }

        var blockNumber: UInt16 = 1
        var totalSent: Int64 = 0

        while true {
            let chunk = (try? handle.read(upToCount: blockSize)) ?? Data()
            let dataPkt = TFTPPacket.data(block: blockNumber, payload: chunk).encode()
            guard sendAndAwaitAck(packetData: dataPkt, expectedBlock: blockNumber, to: clientAddr, socket: sock) else {
                onEvent(TFTPServerEvent(clientIP: clientIP, direction: "GET", filename: filename, bytes: totalSent, status: "Timeout at block \(blockNumber)", isError: true))
                return
            }
            totalSent += Int64(chunk.count)
            if chunk.count < blockSize {
                break
            }
            blockNumber &+= 1
        }

        onEvent(TFTPServerEvent(clientIP: clientIP, direction: "GET", filename: filename, bytes: totalSent, status: "Completed"))
    }

    private static func handleWRQ(
        filename: String,
        options: [String: String],
        clientAddr: sockaddr_in,
        clientIP: String,
        config: TFTPServerConfig,
        onEvent: @Sendable (TFTPServerEvent) -> Void
    ) {
        let sock = makeTransferSocket()
        guard sock >= 0 else { return }
        defer { Darwin.close(sock) }

        guard config.allowWrite else {
            sendPacket(.error(code: TFTPErrorCode.accessViolation.rawValue, message: "Server is read-only"), to: clientAddr, socket: sock)
            onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: 0, status: "Denied (read-only)", isError: true))
            return
        }

        guard let fileURL = resolveSafePath(filename: filename, rootDirectory: config.rootDirectory) else {
            sendPacket(.error(code: TFTPErrorCode.accessViolation.rawValue, message: "Access violation"), to: clientAddr, socket: sock)
            onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: 0, status: "Denied (path traversal)", isError: true))
            return
        }

        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        } catch {
            sendPacket(.error(code: TFTPErrorCode.accessViolation.rawValue, message: error.localizedDescription), to: clientAddr, socket: sock)
            onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: 0, status: "Create failed", isError: true))
            return
        }

        guard let handle = try? FileHandle(forWritingTo: fileURL) else {
            sendPacket(.error(code: TFTPErrorCode.accessViolation.rawValue, message: "Cannot open file for writing"), to: clientAddr, socket: sock)
            return
        }
        defer { try? handle.close() }

        var blockSize = 512
        var oackOpts: [String: String] = [:]
        if let reqBlk = options["blksize"].flatMap(Int.init) {
            blockSize = max(8, min(config.maxBlockSize, reqBlk))
            oackOpts["blksize"] = "\(blockSize)"
        }
        if let tsize = options["tsize"] {
            oackOpts["tsize"] = tsize
        }

        var lastResponse: Data
        if !oackOpts.isEmpty {
            lastResponse = TFTPPacket.oack(options: oackOpts).encode()
        } else {
            lastResponse = TFTPPacket.ack(block: 0).encode()
        }
        sendRaw(lastResponse, to: clientAddr, socket: sock)

        var expectedBlock: UInt16 = 1
        var totalReceived: Int64 = 0
        var recvBuf = [UInt8](repeating: 0, count: blockSize + 64)
        var retries = 0

        while true {
            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &sender) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    Darwin.recvfrom(sock, &recvBuf, recvBuf.count, 0, saPtr, &senderLen)
                }
            }
            if n < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                    retries += 1
                    if retries >= 5 {
                        onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: totalReceived, status: "Timeout", isError: true))
                        return
                    }
                    sendRaw(lastResponse, to: clientAddr, socket: sock)
                    continue
                }
                return
            }

            if sender.sin_port != clientAddr.sin_port { continue }
            guard let pkt = TFTPPacket.decode(Data(recvBuf[..<n])) else { continue }

            switch pkt {
            case let .data(block, payload):
                retries = 0
                if block == expectedBlock {
                    if !payload.isEmpty {
                        try? handle.write(contentsOf: payload)
                        totalReceived += Int64(payload.count)
                    }
                    lastResponse = TFTPPacket.ack(block: block).encode()
                    sendRaw(lastResponse, to: clientAddr, socket: sock)
                    if payload.count < blockSize {
                        onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: totalReceived, status: "Completed"))
                        return
                    }
                    expectedBlock &+= 1
                } else {
                    sendRaw(TFTPPacket.ack(block: block).encode(), to: clientAddr, socket: sock)
                }
            case .error(_, let msg):
                onEvent(TFTPServerEvent(clientIP: clientIP, direction: "PUT", filename: filename, bytes: totalReceived, status: "Client error: \(msg)", isError: true))
                return
            default:
                break
            }
        }
    }

    private static func sendAndAwaitAck(packetData: Data, expectedBlock: UInt16, to clientAddr: sockaddr_in, socket: Int32) -> Bool {
        var buf = [UInt8](repeating: 0, count: 512)
        for _ in 0..<5 {
            sendRaw(packetData, to: clientAddr, socket: socket)
            while true {
                var sender = sockaddr_in()
                var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let n = withUnsafeMutablePointer(to: &sender) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        Darwin.recvfrom(socket, &buf, buf.count, 0, saPtr, &senderLen)
                    }
                }
                if n < 0 { break }
                if sender.sin_port != clientAddr.sin_port { continue }
                guard let pkt = TFTPPacket.decode(Data(buf[..<n])) else { continue }
                if case .ack(let b) = pkt, b == expectedBlock { return true }
                if case .error = pkt { return false }
            }
        }
        return false
    }

    private static func makeTransferSocket() -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        if fd >= 0 {
            var tv = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }
        return fd
    }

    private static func sendPacket(_ packet: TFTPPacket, to dest: sockaddr_in, socket: Int32) {
        sendRaw(packet.encode(), to: dest, socket: socket)
    }

    private static func sendRaw(_ data: Data, to dest: sockaddr_in, socket: Int32) {
        var target = dest
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            withUnsafePointer(to: &target) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    _ = Darwin.sendto(socket, base, data.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    private static func ipString(from addr: sockaddr_in) -> String {
        var a = addr.sin_addr
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN))
        return String(decoding: buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

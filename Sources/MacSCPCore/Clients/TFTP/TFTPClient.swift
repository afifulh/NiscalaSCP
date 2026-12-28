import Darwin
import Foundation

public actor TFTPClient: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = []
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let preferredBlockSize: Int
    private let timeoutSeconds: Int
    private let maxRetries: Int

    private var isConnected = false
    private var resolvedAddr: sockaddr_in?
    private var sessionEntries: [String: FileEntry] = [:]

    public init(
        profile: ConnectionProfile,
        preferredBlockSize: Int = 1468,
        timeoutSeconds: Int = 3,
        maxRetries: Int = 5
    ) {
        self.profile = profile
        self.preferredBlockSize = max(512, min(65464, preferredBlockSize))
        self.timeoutSeconds = max(1, timeoutSeconds)
        self.maxRetries = max(1, maxRetries)
    }

    public func connect() async throws {
        let host = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            throw MacSCPError.invalidConfiguration("TFTP host is required.")
        }
        let addr = try Self.resolveIPv4(host: host, port: UInt16(clamping: profile.port))
        self.resolvedAddr = addr
        self.currentDirectory = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        self.isConnected = true
    }

    public func disconnect() async {
        isConnected = false
        resolvedAddr = nil
        sessionEntries.removeAll()
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        guard isConnected else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        self.currentDirectory = normalized
        // TFTP has no directory listing command; return files transferred in this session
        return sessionEntries.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard isConnected, let serverAddr = resolvedAddr else {
            throw MacSCPError.notConnected
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = (attrs[.size] as? Int64) ?? 0
        let localHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? localHandle.close() }

        let filename = Self.tftpFilename(from: remotePath)
        let sock = try Self.makeUDPSocket(timeoutSeconds: timeoutSeconds)
        defer { Darwin.close(sock) }

        let wrq = TFTPPacket.wrq(
            filename: filename,
            mode: "octet",
            options: [
                "blksize": "\(preferredBlockSize)",
                "tsize": "\(totalBytes)"
            ]
        )

        var blockSize = 512
        var peerAddr = serverAddr

        // Send WRQ and wait for OACK or ACK(0)
        let (firstPacket, responder) = try sendAndWait(
            packet: wrq.encode(),
            to: serverAddr,
            socket: sock,
            expectedPeer: nil
        )
        peerAddr = responder

        switch firstPacket {
        case .oack(let opts):
            if let negotiated = opts["blksize"].flatMap(Int.init), negotiated >= 8 && negotiated <= 65464 {
                blockSize = negotiated
            }
        case .ack(let block) where block == 0:
            blockSize = 512
        case .error(let code, let message):
            throw MacSCPError.operationFailed(operation: "TFTP Upload", message: "Server error \(code): \(message)")
        default:
            throw MacSCPError.operationFailed(operation: "TFTP Upload", message: "Unexpected response to WRQ.")
        }

        var blockNumber: UInt16 = 1
        var sentBytes: Int64 = 0
        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: totalBytes))

        while true {
            try Task.checkCancellation()
            let chunk = try localHandle.read(upToCount: blockSize) ?? Data()
            let dataPacket = TFTPPacket.data(block: blockNumber, payload: chunk)

            let (reply, _) = try sendAndWait(
                packet: dataPacket.encode(),
                to: peerAddr,
                socket: sock,
                expectedPeer: peerAddr,
                expectedAckBlock: blockNumber
            )

            switch reply {
            case .ack(let ackBlock) where ackBlock == blockNumber:
                sentBytes += Int64(chunk.count)
                onProgress(TransferProgress(bytesTransferred: sentBytes, totalBytes: totalBytes))
            case .error(let code, let message):
                throw MacSCPError.operationFailed(operation: "TFTP Upload", message: "Server error \(code): \(message)")
            default:
                throw MacSCPError.operationFailed(operation: "TFTP Upload", message: "Unexpected packet during upload.")
            }

            if chunk.count < blockSize {
                break // Final packet acknowledged
            }
            blockNumber &+= 1
        }

        let name = PathUtilities.lastPathComponent(remotePath)
        let normPath = PathUtilities.normalizeRemotePath(remotePath)
        sessionEntries[normPath] = FileEntry(
            name: name,
            path: normPath,
            isDirectory: false,
            size: sentBytes,
            modifiedDate: Date()
        )
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard isConnected, let serverAddr = resolvedAddr else {
            throw MacSCPError.notConnected
        }

        let filename = Self.tftpFilename(from: remotePath)
        let sock = try Self.makeUDPSocket(timeoutSeconds: timeoutSeconds)
        defer { Darwin.close(sock) }

        FileManager.default.createFile(atPath: localURL.path, contents: nil)
        let localHandle = try FileHandle(forWritingTo: localURL)
        defer { try? localHandle.close() }

        let rrq = TFTPPacket.rrq(
            filename: filename,
            mode: "octet",
            options: [
                "blksize": "\(preferredBlockSize)",
                "tsize": "0"
            ]
        )

        var blockSize = 512
        var expectedTotal: Int64 = 0
        var receivedBytes: Int64 = 0
        var expectedBlock: UInt16 = 1

        let (firstPacket, peerAddr) = try sendAndWait(
            packet: rrq.encode(),
            to: serverAddr,
            socket: sock,
            expectedPeer: nil
        )

        var pendingData: (UInt16, Data)?

        switch firstPacket {
        case .oack(let opts):
            if let negotiated = opts["blksize"].flatMap(Int.init), negotiated >= 8 && negotiated <= 65464 {
                blockSize = negotiated
            }
            if let tsize = opts["tsize"].flatMap(Int64.init), tsize > 0 {
                expectedTotal = tsize
            }
            // Acknowledge OACK with ACK(0)
            try Self.sendRaw(TFTPPacket.ack(block: 0).encode(), to: peerAddr, socket: sock)

        case let .data(block, payload):
            blockSize = 512
            pendingData = (block, payload)

        case let .error(code, message):
            try? FileManager.default.removeItem(at: localURL)
            throw MacSCPError.operationFailed(operation: "TFTP Download", message: "Server error \(code): \(message)")

        default:
            try? FileManager.default.removeItem(at: localURL)
            throw MacSCPError.operationFailed(operation: "TFTP Download", message: "Unexpected response to RRQ.")
        }

        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: expectedTotal))

        var lastAckPacket = TFTPPacket.ack(block: 0).encode()

        while true {
            try Task.checkCancellation()
            let block: UInt16
            let payload: Data

            if let pending = pendingData {
                block = pending.0
                payload = pending.1
                pendingData = nil
            } else {
                let (pkt, _) = try receiveDataBlock(
                    expectedBlock: expectedBlock,
                    lastAck: lastAckPacket,
                    peer: peerAddr,
                    socket: sock,
                    maxPacketSize: blockSize + 4
                )
                switch pkt {
                case let .data(b, p):
                    block = b
                    payload = p
                case let .error(code, message):
                    try? FileManager.default.removeItem(at: localURL)
                    throw MacSCPError.operationFailed(operation: "TFTP Download", message: "Server error \(code): \(message)")
                default:
                    continue
                }
            }

            if block == expectedBlock {
                if !payload.isEmpty {
                    try localHandle.write(contentsOf: payload)
                    receivedBytes += Int64(payload.count)
                }
                let ackData = TFTPPacket.ack(block: block).encode()
                try Self.sendRaw(ackData, to: peerAddr, socket: sock)
                lastAckPacket = ackData

                let total = max(expectedTotal, receivedBytes)
                onProgress(TransferProgress(bytesTransferred: receivedBytes, totalBytes: total))

                if payload.count < blockSize {
                    break // Final block received
                }
                expectedBlock &+= 1
            } else {
                // Duplicate block: re-ACK it
                try Self.sendRaw(TFTPPacket.ack(block: block).encode(), to: peerAddr, socket: sock)
            }
        }

        let name = PathUtilities.lastPathComponent(remotePath)
        let normPath = PathUtilities.normalizeRemotePath(remotePath)
        sessionEntries[normPath] = FileEntry(
            name: name,
            path: normPath,
            isDirectory: false,
            size: receivedBytes,
            modifiedDate: Date()
        )
    }

    public func createDirectory(at path: String) async throws {
        throw MacSCPError.unsupportedOperation("TFTP does not support creating directories.")
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        throw MacSCPError.unsupportedOperation("TFTP does not support deleting remote files.")
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        throw MacSCPError.unsupportedOperation("TFTP does not support renaming remote files.")
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        throw MacSCPError.unsupportedOperation("TFTP does not support POSIX permissions.")
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        throw MacSCPError.unsupportedOperation("TFTP does not support POSIX ownership.")
    }

    // MARK: - UDP Helpers

    private func sendAndWait(
        packet: Data,
        to dest: sockaddr_in,
        socket: Int32,
        expectedPeer: sockaddr_in?,
        expectedAckBlock: UInt16? = nil
    ) throws -> (TFTPPacket, sockaddr_in) {
        var recvBuf = [UInt8](repeating: 0, count: preferredBlockSize + 64)

        for attempt in 0..<maxRetries {
            try Self.sendRaw(packet, to: dest, socket: socket)

            while true {
                var sender = sockaddr_in()
                var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let n = withUnsafeMutablePointer(to: &sender) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        Darwin.recvfrom(socket, &recvBuf, recvBuf.count, 0, saPtr, &senderLen)
                    }
                }
                if n < 0 {
                    if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                        break // Timeout -> retry send
                    }
                    throw MacSCPError.ioError("TFTP socket receive error: \(String(cString: strerror(errno)))")
                }

                if let expectedPeer, sender.sin_port != expectedPeer.sin_port {
                    continue // Ignore packets from wrong TID
                }

                guard let decoded = TFTPPacket.decode(Data(recvBuf[..<n])) else { continue }
                if let expectedAckBlock, case .ack(let b) = decoded, b != expectedAckBlock {
                    continue // Stale ACK
                }
                return (decoded, sender)
            }

            if attempt == maxRetries - 1 {
                throw MacSCPError.connectionFailed("TFTP request timed out after \(maxRetries) attempts.")
            }
        }
        throw MacSCPError.connectionFailed("TFTP request timed out.")
    }

    private func receiveDataBlock(
        expectedBlock: UInt16,
        lastAck: Data,
        peer: sockaddr_in,
        socket: Int32,
        maxPacketSize: Int
    ) throws -> (TFTPPacket, sockaddr_in) {
        var recvBuf = [UInt8](repeating: 0, count: max(600, maxPacketSize + 16))
        for attempt in 0..<maxRetries {
            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &sender) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    Darwin.recvfrom(socket, &recvBuf, recvBuf.count, 0, saPtr, &senderLen)
                }
            }
            if n < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                    if attempt == maxRetries - 1 {
                        throw MacSCPError.connectionFailed("TFTP download timed out waiting for block \(expectedBlock).")
                    }
                    try Self.sendRaw(lastAck, to: peer, socket: socket)
                    continue
                }
                throw MacSCPError.ioError("TFTP receive error: \(String(cString: strerror(errno)))")
            }
            if sender.sin_port != peer.sin_port {
                continue
            }
            if let decoded = TFTPPacket.decode(Data(recvBuf[..<n])) {
                return (decoded, sender)
            }
        }
        throw MacSCPError.connectionFailed("TFTP download timed out.")
    }

    private static func tftpFilename(from remotePath: String) -> String {
        let trimmed = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? "file" : trimmed
    }

    private static func makeUDPSocket(timeoutSeconds: Int) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw MacSCPError.connectionFailed("Unable to create UDP socket: \(String(cString: strerror(errno)))")
        }
        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }

    private static func sendRaw(_ data: Data, to dest: sockaddr_in, socket: Int32) throws {
        var target = dest
        let sent = data.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return 0 }
            return withUnsafePointer(to: &target) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    Darwin.sendto(socket, base, data.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if sent < 0 {
            throw MacSCPError.ioError("TFTP UDP send failed: \(String(cString: strerror(errno)))")
        }
    }

    private static func resolveIPv4(host: String, port: UInt16) throws -> sockaddr_in {
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_INET,
            ai_socktype: SOCK_DGRAM,
            ai_protocol: IPPROTO_UDP,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &res)
        guard rc == 0, let first = res, let sa = first.pointee.ai_addr else {
            throw MacSCPError.connectionFailed("Failed to resolve TFTP host '\(host)'")
        }
        defer { freeaddrinfo(res) }
        return sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
    }
}

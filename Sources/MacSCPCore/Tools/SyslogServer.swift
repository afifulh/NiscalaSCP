import Darwin
import Foundation

public enum SyslogServerError: LocalizedError, Sendable {
    case bindFailed(port: UInt16, reason: String)

    public var errorDescription: String? {
        switch self {
        case .bindFailed(let port, let reason):
            if port < 1024 {
                return "Unable to bind UDP port \(port) (\(reason)). Port 514 requires root privileges on macOS; use port 5514 without root."
            }
            return "Unable to bind UDP port \(port): \(reason)"
        }
    }
}

public final class SyslogServer: @unchecked Sendable {
    private static let maxDatagramSize = 4096

    private let lock = NSLock()
    private var socketFD: Int32 = -1
    private var running = false
    private var onMessage: (@Sendable (SyslogMessage) -> Void)?

    public private(set) var boundPort: UInt16 = 0

    public init() {}

    deinit {
        stop()
    }

    public func start(port: UInt16, onMessage: @escaping @Sendable (SyslogMessage) -> Void) throws {
        stop()

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw SyslogServerError.bindFailed(port: port, reason: String(cString: strerror(errno)))
        }

        var yes: Int32 = 1
        Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 0, tv_usec: 250_000)
        Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY)

        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard res == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(fd)
            throw SyslogServerError.bindFailed(port: port, reason: reason)
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let gotName = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLen)
            }
        }
        let actualPort = gotName == 0 ? UInt16(bigEndian: boundAddr.sin_port) : port

        lock.lock()
        self.socketFD = fd
        self.running = true
        self.boundPort = actualPort
        self.onMessage = onMessage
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

    private func receiveLoop(fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: Self.maxDatagramSize)
        while true {
            lock.lock()
            let stillRunning = running && socketFD == fd
            let callback = onMessage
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

            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var sinAddr = sender.sin_addr
            inet_ntop(AF_INET, &sinAddr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let nullIdx = ipBuf.firstIndex(of: 0) ?? ipBuf.endIndex
            let sourceIP = String(decoding: ipBuf[..<nullIdx].map { UInt8(bitPattern: $0) }, as: UTF8.self)

            let raw = String(bytes: buffer[0..<n], encoding: .utf8)
                ?? String(bytes: buffer[0..<n], encoding: .isoLatin1)
                ?? ""
            let parsed = SyslogParser.parse(raw: raw, sourceIP: sourceIP)
            callback?(parsed)
        }
    }
}

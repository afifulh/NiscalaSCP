import Darwin
import Foundation

/// Creates an ephemeral local TCP forward through an SSH Jump / Bastion host (`ProxyJump`)
/// so `libssh2` can connect seamlessly to private-network targets.
final class SSHJumpTunnel {
    private var process: Process?
    private(set) var localPort: Int = 0

    func start(jumpHost: String, targetHost: String, targetPort: Int) throws -> Int {
        stop()
        let port = try pickEphemeralPort()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        proc.arguments = [
            "-N",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=10",
            "-L", "127.0.0.1:\(port):\(targetHost):\(targetPort)",
            jumpHost
        ]

        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = FileHandle.nullDevice

        try proc.run()
        self.process = proc
        self.localPort = port

        // Poll until 127.0.0.1:port is listening or process exits
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if !proc.isRunning {
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                stop()
                throw MacSCPError.connectionFailed(
                    "SSH Jump Host '\(jumpHost)' failed: \(errMsg.isEmpty ? "exit \(proc.terminationStatus)" : errMsg)"
                )
            }
            if isLocalPortOpen(port) {
                return port
            }
            Thread.sleep(forTimeInterval: 0.08)
        }

        stop()
        throw MacSCPError.connectionFailed("Timed out waiting for SSH Jump Host '\(jumpHost)' tunnel.")
    }

    func stop() {
        if let proc = process {
            if proc.isRunning {
                proc.terminate()
                let pid = proc.processIdentifier
                if pid > 0 {
                    Darwin.kill(pid, SIGKILL)
                }
            }
            process = nil
        }
        localPort = 0
    }

    deinit {
        stop()
    }

    private func pickEphemeralPort() throws -> Int {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw MacSCPError.connectionFailed("Unable to allocate ephemeral socket.") }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRC == 0 else {
            throw MacSCPError.connectionFailed("Failed to reserve ephemeral port for Jump Host.")
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.getsockname(fd, sa, &len)
            }
        }
        return Int(UInt16(bigEndian: boundAddr.sin_port))
    }

    private func isLocalPortOpen(_ port: Int) -> Bool {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return rc == 0
    }
}

import CLibSSH2Bridge
import Darwin
import Foundation

public struct SSHHostKeyInfo: Sendable, Equatable {
    public let host: String
    public let port: Int
    public let keyType: String
    public let sha256Fingerprint: String // e.g. "SHA256:abcdef..."

    public init(host: String, port: Int, keyType: String, sha256Fingerprint: String) {
        self.host = host
        self.port = port
        self.keyType = keyType
        self.sha256Fingerprint = sha256Fingerprint
    }

    public var hostKeyIdentifier: String {
        port == 22 ? host : "[\(host)]:\(port)"
    }
}

public enum HostKeyVerificationResult: Sendable, Equatable {
    case matched
    case unknown(SSHHostKeyInfo)
    case mismatched(expected: String, actual: SSHHostKeyInfo)
}

public final class SSHKnownHostsManager: Sendable {
    public static let shared = SSHKnownHostsManager()

    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("NiscalaSCP", isDirectory: true)
                .appendingPathComponent("known_hosts.json")
        }
    }

    public func verify(info: SSHHostKeyInfo) -> HostKeyVerificationResult {
        let store = loadAll()
        guard let saved = store[info.hostKeyIdentifier] else {
            return .unknown(info)
        }
        if saved == info.sha256Fingerprint {
            return .matched
        }
        return .mismatched(expected: saved, actual: info)
    }

    public func trust(info: SSHHostKeyInfo) throws {
        var store = loadAll()
        store[info.hostKeyIdentifier] = info.sha256Fingerprint
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(store)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Probes the SSH server's SHA-256 host key fingerprint via libssh2 handshake without authenticating.
    public static func probeHostKey(host: String, port: Int) throws -> SSHHostKeyInfo {
        _ = macscp_ssh_global_init()

        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: IPPROTO_TCP,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var res: UnsafeMutablePointer<addrinfo>?
        let gaiRC = getaddrinfo(host, String(port), &hints, &res)
        guard gaiRC == 0, let firstAddr = res else {
            throw MacSCPError.connectionFailed("DNS resolution failed for \(host)")
        }
        defer { freeaddrinfo(res) }

        var sockFD: Int32 = -1
        var ptr: UnsafeMutablePointer<addrinfo>? = firstAddr
        while let current = ptr {
            let fd = Darwin.socket(current.pointee.ai_family, current.pointee.ai_socktype, current.pointee.ai_protocol)
            if fd >= 0 {
                var timeout = timeval(tv_sec: 10, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                if Darwin.connect(fd, current.pointee.ai_addr, current.pointee.ai_addrlen) == 0 {
                    sockFD = fd
                    break
                }
                Darwin.close(fd)
            }
            ptr = current.pointee.ai_next
        }
        guard sockFD >= 0 else {
            throw MacSCPError.connectionFailed("Could not connect to \(host):\(port)")
        }
        defer { Darwin.close(sockFD) }

        guard let sess = macscp_ssh_session_init() else {
            throw MacSCPError.connectionFailed("Failed to initialize libssh2 session.")
        }
        defer {
            macscp_ssh_session_disconnect(sess, "Probe Complete")
            macscp_ssh_session_free(sess)
        }

        let rc = macscp_ssh_session_handshake(sess, sockFD)
        guard rc == 0 else {
            throw MacSCPError.connectionFailed("SSH handshake failed during host key probe (\(rc))")
        }

        guard let hashPtr = macscp_ssh_hostkey_hash_sha256(sess) else {
            throw MacSCPError.connectionFailed("Unable to obtain SHA-256 host key hash.")
        }
        let hashData = Data(bytes: hashPtr, count: 32)
        let b64 = hashData.base64EncodedString().replacingOccurrences(of: "=", with: "")
        let typeName = macscp_ssh_hostkey_type_name(sess).map { String(cString: $0) } ?? "unknown"

        return SSHHostKeyInfo(
            host: host,
            port: port,
            keyType: typeName,
            sha256Fingerprint: "SHA256:\(b64)"
        )
    }

    private func loadAll() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }
}

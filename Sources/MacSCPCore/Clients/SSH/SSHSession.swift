import CLibSSH2Bridge
import Darwin
import Foundation

final class SSHSession {
    private static let globalInitOnce: Int32 = {
        macscp_ssh_global_init()
    }()

    private(set) var socketFD: Int32 = -1
    private(set) var session: OpaquePointer?
    private var jumpTunnel: SSHJumpTunnel?
    private let knownHosts: SSHKnownHostsManager

    init(knownHosts: SSHKnownHostsManager = .shared) {
        self.knownHosts = knownHosts
    }

    var isConnected: Bool {
        socketFD >= 0 && session != nil
    }

    func connect(profile: ConnectionProfile, credentials: ConnectionCredentials) throws {
        _ = Self.globalInitOnce
        disconnect()

        let connectHost: String
        let connectPort: Int
        let trimmedJump = profile.jumpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedJump.isEmpty {
            let tunnel = SSHJumpTunnel()
            let forwardedPort = try tunnel.start(jumpHost: trimmedJump, targetHost: profile.host, targetPort: profile.port)
            self.jumpTunnel = tunnel
            connectHost = "127.0.0.1"
            connectPort = forwardedPort
        } else {
            connectHost = profile.host
            connectPort = profile.port
        }

        let fd = try openTCPSocket(host: connectHost, port: connectPort)
        self.socketFD = fd

        guard let sess = macscp_ssh_session_init() else {
            disconnect()
            throw MacSCPError.connectionFailed("Failed to initialize libssh2 session.")
        }
        self.session = sess

        let handshakeRC = macscp_ssh_session_handshake(sess, fd)
        if handshakeRC != 0 {
            let msg = lastErrorMessage(sess) ?? "SSH handshake failed (code \(handshakeRC))"
            disconnect()
            throw MacSCPError.connectionFailed(msg)
        }

        // Verify on this very session, before any credential leaves the machine. The identity is the
        // target host, also when the TCP connection goes through a jump-host tunnel on 127.0.0.1.
        do {
            try verifyHostKey(session: sess, host: profile.host, port: profile.port)
        } catch {
            disconnect()
            throw error
        }

        try authenticate(session: sess, profile: profile, credentials: credentials)
        // Enable SSH keep-alive every 30 seconds (want_reply=0 so network switches don't reject keepalive)
        if !profile.isNetworkDevice {
            macscp_ssh_keepalive_config(sess, 0, 30)
        }
    }

    func sendKeepAlive() -> Bool {
        guard let sess = session else { return false }
        var secondsToNext: Int32 = 0
        return macscp_ssh_keepalive_send(sess, &secondsToNext) == 0
    }

    func disconnect() {
        if let sess = session {
            macscp_ssh_session_disconnect(sess, "Normal Shutdown")
            macscp_ssh_session_free(sess)
            session = nil
        }
        if socketFD >= 0 {
            Darwin.close(socketFD)
            socketFD = -1
        }
        jumpTunnel?.stop()
        jumpTunnel = nil
    }

    func lastErrorMessage(_ sess: OpaquePointer? = nil) -> String? {
        guard let target = sess ?? session else { return nil }
        var msgPtr: UnsafeMutablePointer<CChar>?
        var msgLen: Int32 = 0
        _ = macscp_ssh_last_error(target, &msgPtr, &msgLen)
        if let msgPtr, msgLen > 0 {
            return String(cString: msgPtr)
        }
        return nil
    }

    func execCommand(
        _ command: String,
        onOutputChunk: (@Sendable (String) -> Void)? = nil
    ) throws -> (stdout: String, stderr: String, exitCode: Int32) {
        guard let sess = session else { throw MacSCPError.notConnected }
        guard let channel = macscp_ssh_open_session(sess) else {
            throw MacSCPError.operationFailed(operation: "SSH Exec", message: lastErrorMessage() ?? "Unable to open SSH channel")
        }
        defer {
            _ = macscp_ssh_channel_close(channel)
            _ = macscp_ssh_channel_free(channel)
        }

        let execRC = macscp_ssh_channel_exec(channel, command)
        if execRC != 0 {
            throw MacSCPError.operationFailed(operation: "SSH Exec", message: lastErrorMessage() ?? "Exec failed (\(execRC))")
        }

        var stdoutData = Data()
        var stderrData = Data()
        var buffer = [CChar](repeating: 0, count: 16384)

        while true {
            let n = macscp_ssh_channel_read(channel, &buffer, buffer.count)
            if n > 0 {
                let chunkData = buffer.withUnsafeBytes { raw in
                    Data(bytes: raw.baseAddress!, count: Int(n))
                }
                stdoutData.append(chunkData)
                if let onOutputChunk, let chunkStr = String(data: chunkData, encoding: .utf8) {
                    onOutputChunk(chunkStr)
                }
            } else {
                break
            }
        }

        while true {
            let n = macscp_ssh_channel_read_stderr(channel, &buffer, buffer.count)
            if n > 0 {
                buffer.withUnsafeBytes { raw in
                    stderrData.append(raw.bindMemory(to: UInt8.self).baseAddress!, count: Int(n))
                }
            } else {
                break
            }
        }

        _ = macscp_ssh_channel_close(channel)
        let exitCode = macscp_ssh_channel_get_exit_status(channel)
        return (
            String(data: stdoutData, encoding: .utf8) ?? "",
            String(data: stderrData, encoding: .utf8) ?? "",
            exitCode
        )
    }

    private func verifyHostKey(session sess: OpaquePointer, host: String, port: Int) throws {
        guard let hashPtr = macscp_ssh_hostkey_hash_sha256(sess) else {
            throw MacSCPError.connectionFailed("Unable to obtain SHA-256 host key hash.")
        }
        let b64 = Data(bytes: hashPtr, count: 32).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let typeName = macscp_ssh_hostkey_type_name(sess).map { String(cString: $0) } ?? "unknown"
        try knownHosts.requireTrusted(SSHHostKeyInfo(
            host: host,
            port: port,
            keyType: typeName,
            sha256Fingerprint: "SHA256:\(b64)"
        ))
    }

    private func authenticate(
        session sess: OpaquePointer,
        profile: ConnectionProfile,
        credentials: ConnectionCredentials
    ) throws {
        let user = profile.username
        guard !user.isEmpty else {
            throw MacSCPError.invalidConfiguration("Username is required for SSH connections.")
        }

        switch profile.authMethod {
        case .password:
            let rc = macscp_ssh_auth_password(sess, user, credentials.secret)
            if rc != 0 {
                let msg = lastErrorMessage(sess) ?? "Password authentication failed (code \(rc))"
                disconnect()
                throw MacSCPError.authenticationFailed(msg)
            }

        case .privateKey(let keyPath):
            let expandedPrivate = NSString(string: keyPath).expandingTildeInPath
            let candidatePublic = expandedPrivate + ".pub"
            let pubPath: String? = FileManager.default.fileExists(atPath: candidatePublic) ? candidatePublic : nil
            let passphrase: String? = credentials.secret.isEmpty ? nil : credentials.secret
            let rc = macscp_ssh_auth_publickey_fromfile(sess, user, pubPath, expandedPrivate, passphrase)
            if rc != 0 {
                let msg = lastErrorMessage(sess) ?? "Private key authentication failed (code \(rc))"
                disconnect()
                throw MacSCPError.authenticationFailed(msg)
            }

        case .sshAgent:
            let rc = macscp_ssh_auth_agent(sess, user)
            if rc != 0 {
                let msg = lastErrorMessage(sess) ?? "SSH agent authentication failed (code \(rc))"
                disconnect()
                throw MacSCPError.authenticationFailed(msg)
            }

        case .anonymous, .awsCredentials:
            throw MacSCPError.invalidConfiguration("Unsupported authentication method for SSH.")
        }
    }

    private func openTCPSocket(host: String, port: Int) throws -> Int32 {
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
        let portStr = String(port)
        let gaiRC = getaddrinfo(host, portStr, &hints, &res)
        guard gaiRC == 0, let firstAddr = res else {
            let errText = String(cString: gai_strerror(gaiRC))
            throw MacSCPError.connectionFailed("DNS resolution failed for \(host): \(errText)")
        }
        defer { freeaddrinfo(res) }

        var lastErrno: Int32 = 0
        var ptr: UnsafeMutablePointer<addrinfo>? = firstAddr
        while let current = ptr {
            let fd = Darwin.socket(current.pointee.ai_family, current.pointee.ai_socktype, current.pointee.ai_protocol)
            if fd >= 0 {
                var timeout = timeval(tv_sec: 15, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

                if Darwin.connect(fd, current.pointee.ai_addr, current.pointee.ai_addrlen) == 0 {
                    return fd
                }
                lastErrno = errno
                Darwin.close(fd)
            } else {
                lastErrno = errno
            }
            ptr = current.pointee.ai_next
        }

        let errText = String(cString: strerror(lastErrno))
        throw MacSCPError.connectionFailed("Could not connect to \(host):\(port) — \(errText)")
    }
}

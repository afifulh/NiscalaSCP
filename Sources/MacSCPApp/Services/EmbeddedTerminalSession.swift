import CPTYBridge
import Darwin
import Foundation
import MacSCPCore
import Observation

@MainActor
@Observable
public final class EmbeddedTerminalSession: Identifiable {
    public let id = UUID()
    public private(set) var isRunning: Bool = false
    public private(set) var sessionLabel: String = "Local Shell (zsh)"
    public private(set) var sessionVersion: Int = 0

    /// Callback invoked on MainActor whenever raw PTY bytes arrive.
    public var onReceiveBytes: ((Data) -> Void)?
    /// Scrollback buffer so switching tabs preserves terminal output.
    private var transcriptData = Data()
    private let maxTranscriptBytes = 65_536

    private var masterFD: Int32 = -1
    private var childPID: pid_t = -1
    private var readSource: DispatchSourceRead?
    private var currentRows: UInt16 = 24
    private var currentCols: UInt16 = 120

    // Single-sign-on auto-auth state (cleared immediately after use or timeout)
    private var pendingAutoSecret: String?
    private var autoAuthDeadline: Date?
    private var autoAuthBuffer: String = ""

    public init() {}

    public func snapshotTranscript() -> Data {
        transcriptData
    }

    public func clearTranscript() {
        transcriptData.removeAll(keepingCapacity: true)
    }

    public func loadDemoTranscript(label: String, text: String) {
        sessionLabel = label
        isRunning = true
        transcriptData = Data(text.utf8)
        sessionVersion += 1
    }

    public func startLocalShell(directory: String) {
        stop()
        sessionLabel = "Local Shell (zsh)"
        sessionVersion += 1
        transcriptData.removeAll(keepingCapacity: true)

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        spawnPTY(executable: shell, arguments: [shell, "-i"], workingDirectory: directory)
    }

    public func startRemoteSSH(profile: ConnectionProfile, remotePath: String, secret: String = "") {
        guard profile.protocolType == .sftp || profile.protocolType == .scp || profile.protocolType == .ssh else {
            return
        }
        stop()
        let target = profile.username.isEmpty ? profile.host : "\(profile.username)@\(profile.host)"
        sessionLabel = "SSH: \(target)"
        sessionVersion += 1
        transcriptData.removeAll(keepingCapacity: true)

        if !secret.isEmpty {
            pendingAutoSecret = secret
            autoAuthDeadline = Date().addingTimeInterval(12)
            autoAuthBuffer = ""
        }

        var args: [String] = [
            "/usr/bin/ssh",
            "-tt",
            // This session auto-fills the saved password, so an unknown key must be confirmed first.
            "-o", "StrictHostKeyChecking=ask",
            "-o", "TCPKeepAlive=yes",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=2",
            "-o", "ConnectTimeout=10"
        ]
        if profile.allowLegacySSH {
            args += [
                "-o", "HostKeyAlgorithms=+ssh-rsa",
                "-o", "PubkeyAcceptedAlgorithms=+ssh-rsa",
                "-o", "KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1"
            ]
        }
        if profile.port != 22 {
            args += ["-p", "\(profile.port)"]
        }
        let jump = profile.jumpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !jump.isEmpty {
            args += ["-J", jump]
        }
        for tunnel in profile.sshTunnels where tunnel.enabled {
            args += tunnel.sshFlagArguments
        }
        if case .privateKey(let keyPath) = profile.authMethod, !keyPath.isEmpty {
            args += ["-i", NSString(string: keyPath).expandingTildeInPath]
        } else if case .password = profile.authMethod {
            args += ["-o", "PreferredAuthentications=password,keyboard-interactive,publickey"]
        }
        args.append(target)

        // Network switches (HPE/Aruba, Cisco IOS, MikroTik, FortiGate) and Windows OpenSSH servers
        // reject POSIX `cd ...; exec $SHELL -l` requests.
        let normalized = PathUtilities.normalizeRemotePath(remotePath)
        if !profile.isNetworkDevice && !profile.isWindowsHost && profile.protocolType == .sftp && normalized != "/" {
            let quotedDir = PathUtilities.posixShellQuote(normalized)
            args.append("cd \(quotedDir) 2>/dev/null; exec $SHELL -l")
        }

        spawnPTY(executable: "/usr/bin/ssh", arguments: args, workingDirectory: NSHomeDirectory())
    }

    public func sendData(_ data: Data) {
        guard masterFD >= 0, !data.isEmpty else { return }
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var written = 0
            while written < data.count {
                let n = Darwin.write(masterFD, base.advanced(by: written), data.count - written)
                if n <= 0 { break }
                written += n
            }
        }
    }

    public func sendText(_ text: String) {
        if let data = text.data(using: .utf8) {
            sendData(data)
        }
    }

    public func sendInterrupt() {
        // Send ETX (0x03) through the controlling PTY AND explicitly signal foreground pgrp if needed
        sendData(Data([0x03]))
        if masterFD >= 0 {
            _ = macscp_pty_signal_foreground(masterFD, SIGINT)
        }
    }

    public func changeDirectory(_ path: String) {
        let quoted = PathUtilities.posixShellQuote(path)
        sendText("cd \(quoted)\r")
    }

    public func resize(rows: UInt16, cols: UInt16) {
        let r = max(UInt16(4), rows)
        let c = max(UInt16(20), cols)
        guard r != currentRows || c != currentCols else { return }
        currentRows = r
        currentCols = c
        if masterFD >= 0 {
            _ = macscp_pty_resize(masterFD, r, c)
        }
    }

    public func stop(force: Bool = false) {
        readSource?.cancel()
        readSource = nil

        let fd = masterFD
        let pid = childPID
        masterFD = -1
        childPID = -1

        if fd >= 0 {
            // Signal foreground process group (e.g. ssh / ping / child shell) before closing PTY
            _ = macscp_pty_signal_foreground(fd, SIGHUP)
            _ = macscp_pty_signal_foreground(fd, SIGTERM)
            Darwin.close(fd)
        }

        if pid > 0 {
            _ = Darwin.kill(-pid, SIGHUP)
            _ = Darwin.kill(-pid, SIGTERM)
            _ = Darwin.kill(pid, SIGTERM)

            var status: Int32 = 0
            let exited = macscp_pty_try_wait(pid, &status)
            if exited == 0 {
                if force {
                    // Synchronous fast teardown (used on app quit)
                    usleep(50_000)
                    if macscp_pty_try_wait(pid, &status) == 0 {
                        _ = Darwin.kill(-pid, SIGKILL)
                        _ = Darwin.kill(pid, SIGKILL)
                        _ = macscp_pty_try_wait(pid, &status)
                    }
                } else {
                    // Non-blocking fallback SIGKILL if child ignores SIGTERM
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.25) {
                        var st: Int32 = 0
                        if macscp_pty_try_wait(pid, &st) == 0 {
                            _ = Darwin.kill(-pid, SIGKILL)
                            _ = Darwin.kill(pid, SIGKILL)
                            _ = macscp_pty_try_wait(pid, &st)
                        }
                    }
                }
            }
        }

        pendingAutoSecret = nil
        autoAuthDeadline = nil
        autoAuthBuffer = ""
        isRunning = false
    }

    // MARK: - Private PTY Spawn

    private func spawnPTY(executable: String, arguments: [String], workingDirectory: String) {
        var cArgs: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
        cArgs.append(nil)
        defer {
            for ptr in cArgs {
                if let ptr { free(ptr) }
            }
        }

        var fd: Int32 = -1
        let pid: pid_t = cArgs.withUnsafeBufferPointer { buf in
            let argvPtr = UnsafePointer<UnsafePointer<CChar>?>(OpaquePointer(buf.baseAddress))
            return macscp_pty_spawn(executable, argvPtr, workingDirectory, currentRows, currentCols, &fd)
        }

        guard pid > 0, fd >= 0 else {
            deliverBytes(Data("[MacSCP] Failed to spawn PTY for \(executable)\r\n".utf8))
            return
        }

        self.childPID = pid
        self.masterFD = fd
        self.isRunning = true

        self.readSource = Self.makeReadSource(
            masterFD: fd,
            onData: { [weak self] data in
                Task { @MainActor in
                    self?.deliverBytes(data)
                }
            },
            onEOF: { [weak self] in
                Task { @MainActor in
                    self?.handleProcessEOF()
                }
            }
        )
    }

    private func deliverBytes(_ data: Data) {
        handleAutoLoginIfNeeded(with: data)
        transcriptData.append(data)
        if transcriptData.count > maxTranscriptBytes {
            transcriptData.removeFirst(transcriptData.count - maxTranscriptBytes)
        }
        onReceiveBytes?(data)
    }

    private func handleAutoLoginIfNeeded(with data: Data) {
        guard let secret = pendingAutoSecret else { return }
        if let deadline = autoAuthDeadline, Date() > deadline {
            pendingAutoSecret = nil
            autoAuthDeadline = nil
            autoAuthBuffer = ""
            return
        }

        let chunk = String(decoding: data, as: UTF8.self)
        autoAuthBuffer += chunk
        if autoAuthBuffer.count > 512 {
            autoAuthBuffer = String(autoAuthBuffer.suffix(512))
        }

        let lower = autoAuthBuffer.lowercased()
        if lower.contains("password:") || lower.contains("passphrase for key") {
            // Clear immediately so credentials are only sent once and never retained
            pendingAutoSecret = nil
            autoAuthDeadline = nil
            autoAuthBuffer = ""
            sendText(secret + "\r")
        }
    }

    private func handleProcessEOF() {
        isRunning = false
        if childPID > 0 {
            var status: Int32 = 0
            _ = macscp_pty_try_wait(childPID, &status)
            childPID = -1
        }
        deliverBytes(Data("\r\n[Process exited]\r\n".utf8))
    }

    private nonisolated static func makeReadSource(
        masterFD: Int32,
        onData: @escaping @Sendable (Data) -> Void,
        onEOF: @escaping @Sendable () -> Void
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: masterFD, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = Darwin.read(masterFD, &buffer, buffer.count)
            if count > 0 {
                onData(Data(buffer[..<count]))
            } else {
                source.cancel()
                onEOF()
            }
        }
        source.resume()
        return source
    }
}

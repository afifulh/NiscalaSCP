import CLibSSH2Bridge
import Foundation

public actor SCPClient: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = [.chmod, .chown, .symlinks, .rename, .folders]
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let credentials: ConnectionCredentials
    private let ssh = SSHSession()

    public init(profile: ConnectionProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
    }

    public func connect() async throws {
        try ssh.connect(profile: profile, credentials: credentials)
        if profile.isNetworkDevice {
            self.currentDirectory = "/"
        } else if profile.initialRemotePath.isEmpty || profile.initialRemotePath == "." {
            if let res = try? ssh.execCommand("pwd"), res.exitCode == 0 {
                let pwd = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                self.currentDirectory = pwd.isEmpty ? "/" : PathUtilities.normalizeRemotePath(pwd)
            } else {
                self.currentDirectory = "/"
            }
        } else {
            self.currentDirectory = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        }
    }

    public func disconnect() async {
        ssh.disconnect()
    }

    public func sendKeepAlive() async -> Bool {
        ssh.sendKeepAlive()
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        guard ssh.isConnected else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        self.currentDirectory = normalized
        if profile.isNetworkDevice {
            return []
        }
        let quoted = PathUtilities.posixShellQuote(normalized)
        guard let res = try? ssh.execCommand("LC_ALL=C ls -la \(quoted)") else {
            return []
        }
        let combinedErr = (res.stderr + res.stdout).lowercased()
        if res.exitCode != 0 && res.stdout.isEmpty {
            // Gracefully fall back for network switches/routers that reject SSH `exec`
            if combinedErr.contains("not supported") || combinedErr.contains("invalid") || combinedErr.contains("unknown command") || combinedErr.contains("not allowed") {
                return []
            }
            return []
        }
        return SCPListingParser.parse(output: res.stdout, basePath: normalized)
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let sess = ssh.session else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = (attrs[.size] as? Int64) ?? 0
        let localHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? localHandle.close() }

        guard let channel = macscp_scp_send64(sess, normalized, 0o644, totalBytes, 0, 0) else {
            throw MacSCPError.operationFailed(
                operation: "SCP Upload",
                message: ssh.lastErrorMessage() ?? "Unable to start SCP upload to \(normalized)"
            )
        }
        defer {
            _ = macscp_ssh_channel_free(channel)
        }

        let chunkSize = 65536
        var sent: Int64 = 0
        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: totalBytes))

        while true {
            try Task.checkCancellation()
            let chunk = try localHandle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }

            let bytes = [CChar](chunk.map { CChar(bitPattern: $0) })
            var offset = 0
            while offset < bytes.count {
                var slice = Array(bytes[offset..<bytes.count])
                let written = macscp_ssh_channel_write(channel, &slice, slice.count)
                if written < 0 {
                    throw MacSCPError.operationFailed(
                        operation: "SCP Upload",
                        message: ssh.lastErrorMessage() ?? "SCP write error"
                    )
                }
                offset += Int(written)
            }
            sent += Int64(chunk.count)
            onProgress(TransferProgress(bytesTransferred: sent, totalBytes: totalBytes))
        }

        _ = macscp_ssh_channel_send_eof(channel)
        _ = macscp_ssh_channel_wait_eof(channel)
        _ = macscp_ssh_channel_wait_closed(channel)
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let sess = ssh.session else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        var fileInfo = libssh2_struct_stat()
        guard let channel = macscp_scp_recv2(sess, normalized, &fileInfo) else {
            throw MacSCPError.operationFailed(
                operation: "SCP Download",
                message: ssh.lastErrorMessage() ?? "Unable to start SCP download from \(normalized)"
            )
        }
        defer {
            _ = macscp_ssh_channel_close(channel)
            _ = macscp_ssh_channel_free(channel)
        }

        let totalBytes = Int64(fileInfo.st_size)
        FileManager.default.createFile(atPath: localURL.path, contents: nil)
        let localHandle = try FileHandle(forWritingTo: localURL)
        defer { try? localHandle.close() }

        var buffer = [CChar](repeating: 0, count: 65536)
        var received: Int64 = 0
        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: totalBytes))

        while received < totalBytes {
            try Task.checkCancellation()
            let remaining = Int(min(Int64(buffer.count), totalBytes - received))
            let n = macscp_ssh_channel_read(channel, &buffer, remaining)
            if n < 0 {
                throw MacSCPError.operationFailed(
                    operation: "SCP Download",
                    message: ssh.lastErrorMessage() ?? "SCP read error"
                )
            }
            if n == 0 { break }

            let data = buffer.withUnsafeBytes { raw in
                Data(bytes: raw.baseAddress!, count: Int(n))
            }
            try localHandle.write(contentsOf: data)
            received += Int64(n)
            onProgress(TransferProgress(bytesTransferred: received, totalBytes: totalBytes))
        }
    }

    public func createDirectory(at path: String) async throws {
        let quoted = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(path))
        let res = try ssh.execCommand("mkdir -p \(quoted)")
        if res.exitCode != 0 {
            throw MacSCPError.operationFailed(operation: "Create Directory", message: res.stderr)
        }
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let quoted = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(path))
        let cmd = isDirectory ? "rm -rf \(quoted)" : "rm -f \(quoted)"
        let res = try ssh.execCommand(cmd)
        if res.exitCode != 0 {
            throw MacSCPError.operationFailed(operation: "Delete", message: res.stderr)
        }
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        let src = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(sourcePath))
        let dst = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(destinationPath))
        let res = try ssh.execCommand("mv \(src) \(dst)")
        if res.exitCode != 0 {
            throw MacSCPError.operationFailed(operation: "Rename", message: res.stderr)
        }
    }

    public func executeShellCommand(_ command: String) async throws -> String {
        try await executeShellCommand(command) { _ in }
    }

    public func executeShellCommand(
        _ command: String,
        onOutputChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let res = try ssh.execCommand(command, onOutputChunk: onOutputChunk)
        if res.exitCode != 0 {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MacSCPError.operationFailed(operation: "Remote Command", message: msg.isEmpty ? "Exit code \(res.exitCode)" : msg)
        }
        return res.stdout
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        let quoted = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(path))
        let octal = String(format: "%04o", mode & 0o7777)
        let res = try ssh.execCommand("chmod \(octal) \(quoted)")
        if res.exitCode != 0 {
            throw MacSCPError.operationFailed(operation: "Change Permissions", message: res.stderr)
        }
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        let o = owner?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let g = group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let spec: String
        if !o.isEmpty && !g.isEmpty { spec = "\(o):\(g)" }
        else if !o.isEmpty { spec = o }
        else if !g.isEmpty { spec = ":\(g)" }
        else { return }

        let quotedSpec = PathUtilities.posixShellQuote(spec)
        let quotedPath = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(path))
        let res = try ssh.execCommand("chown \(quotedSpec) \(quotedPath)")
        if res.exitCode != 0 {
            throw MacSCPError.operationFailed(operation: "Change Ownership", message: res.stderr)
        }
    }
}

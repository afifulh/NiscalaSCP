import CLibSSH2Bridge
import Foundation

public actor SFTPClient: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = [.chmod, .chown, .symlinks, .rename, .folders, .resume]
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let credentials: ConnectionCredentials
    private let ssh = SSHSession()
    private var sftp: OpaquePointer?

    public init(profile: ConnectionProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
    }

    public func connect() async throws {
        try ssh.connect(profile: profile, credentials: credentials)
        guard let sess = ssh.session else {
            throw MacSCPError.connectionFailed("SSH session unavailable.")
        }
        guard let handle = macscp_sftp_init(sess) else {
            let msg = ssh.lastErrorMessage() ?? "Unable to initialize SFTP subsystem."
            ssh.disconnect()
            throw MacSCPError.connectionFailed(msg)
        }
        self.sftp = handle

        let targetInitial = profile.initialRemotePath.isEmpty ? "." : profile.initialRemotePath
        var resolved = [CChar](repeating: 0, count: 4096)
        let rc = macscp_sftp_realpath(handle, targetInitial, &resolved, UInt32(resolved.count))
        if rc > 0 {
            let pathStr = String(decoding: resolved.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            self.currentDirectory = PathUtilities.normalizeRemotePath(pathStr)
        } else {
            self.currentDirectory = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        }
    }

    public func disconnect() async {
        if let handle = sftp {
            _ = macscp_sftp_shutdown(handle)
            sftp = nil
        }
        ssh.disconnect()
    }

    public func sendKeepAlive() async -> Bool {
        ssh.sendKeepAlive()
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)

        guard let dirHandle = macscp_sftp_opendir(handle, normalized) else {
            throw MacSCPError.operationFailed(
                operation: "List Directory",
                message: sftpErrorMessage(handle, fallback: "Unable to open \(normalized)")
            )
        }
        defer { _ = macscp_sftp_closedir(dirHandle) }

        var entries: [FileEntry] = []
        var nameBuf = [CChar](repeating: 0, count: 1024)
        var longBuf = [CChar](repeating: 0, count: 2048)
        var attrs = LIBSSH2_SFTP_ATTRIBUTES()

        while true {
            let rc = macscp_sftp_readdir(dirHandle, &nameBuf, nameBuf.count, &longBuf, longBuf.count, &attrs)
            if rc <= 0 { break }

            let name = String(decoding: nameBuf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            guard PathUtilities.isSafeFileName(name) else { continue }

            let fullPath = PathUtilities.joinRemotePath(normalized, name)
            let isDir = macscp_sftp_is_dir(attrs.permissions) != 0
            let isLink = macscp_sftp_is_link(attrs.permissions) != 0
            let perms: UInt16? = (attrs.flags & UInt(LIBSSH2_SFTP_ATTR_PERMISSIONS)) != 0
                ? UInt16(attrs.permissions & 0o7777)
                : nil
            let size: Int64 = (attrs.flags & UInt(LIBSSH2_SFTP_ATTR_SIZE)) != 0
                ? Int64(bitPattern: attrs.filesize)
                : 0
            let modDate: Date? = (attrs.flags & UInt(LIBSSH2_SFTP_ATTR_ACMODTIME)) != 0
                ? Date(timeIntervalSince1970: TimeInterval(attrs.mtime))
                : nil

            // Extract owner & group from SFTP longentry (standard UNIX ls format), falling back to numeric UID/GID
            let longEntry = String(decoding: longBuf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let longParts = longEntry.split(omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            var ownerName: String? = longParts.count >= 4 ? String(longParts[2]) : nil
            var groupName: String? = longParts.count >= 4 ? String(longParts[3]) : nil
            if ownerName == nil, (attrs.flags & UInt(LIBSSH2_SFTP_ATTR_UIDGID)) != 0 {
                ownerName = String(attrs.uid)
                groupName = String(attrs.gid)
            }

            entries.append(FileEntry(
                name: name,
                path: fullPath,
                isDirectory: isDir,
                isSymlink: isLink,
                size: size,
                modifiedDate: modDate,
                permissions: perms,
                owner: ownerName,
                group: groupName
            ))
        }

        self.currentDirectory = normalized
        return entries
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        try await upload(localURL: localURL, remotePath: remotePath, resumeOffset: 0, onProgress: onProgress)
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = (attrs[.size] as? Int64) ?? 0
        let localHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? localHandle.close() }

        let safeOffset = max(0, min(resumeOffset, totalBytes))
        let remoteHandle: OpaquePointer?
        if safeOffset > 0 {
            try localHandle.seek(toOffset: UInt64(safeOffset))
            remoteHandle = macscp_sftp_open_resume_write(handle, normalized, 0o644)
            if let remoteHandle {
                macscp_sftp_seek64(remoteHandle, UInt64(safeOffset))
            }
        } else {
            remoteHandle = macscp_sftp_open_write(handle, normalized, 0o644)
        }

        guard let remoteHandle else {
            throw MacSCPError.operationFailed(
                operation: "Upload",
                message: sftpErrorMessage(handle, fallback: "Cannot open remote file \(normalized) for writing")
            )
        }
        defer { _ = macscp_sftp_close(remoteHandle) }

        let chunkSize = 65536
        var sent: Int64 = safeOffset
        let startTime = Date()
        onProgress(TransferProgress(bytesTransferred: sent, totalBytes: totalBytes, bytesPerSecond: 0))

        while true {
            try Task.checkCancellation()
            let chunk = try localHandle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }

            let bytes = [CChar](chunk.map { CChar(bitPattern: $0) })
            var offset = 0
            while offset < bytes.count {
                var slice = Array(bytes[offset..<bytes.count])
                let written = macscp_sftp_write(remoteHandle, &slice, slice.count)
                if written < 0 {
                    throw MacSCPError.operationFailed(
                        operation: "Upload",
                        message: sftpErrorMessage(handle, fallback: "Write error during upload")
                    )
                }
                offset += Int(written)
            }
            sent += Int64(chunk.count)
            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            let speed = Double(sent - safeOffset) / elapsed
            onProgress(TransferProgress(bytesTransferred: sent, totalBytes: totalBytes, bytesPerSecond: speed))
        }
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        try await download(remotePath: remotePath, localURL: localURL, resumeOffset: 0, onProgress: onProgress)
    }

    public func download(
        remotePath: String,
        localURL: URL,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        var attrs = LIBSSH2_SFTP_ATTRIBUTES()
        let statRC = macscp_sftp_stat(handle, normalized, &attrs)
        let totalBytes: Int64 = (statRC == 0 && (attrs.flags & UInt(LIBSSH2_SFTP_ATTR_SIZE)) != 0)
            ? Int64(bitPattern: attrs.filesize)
            : 0

        guard let remoteHandle = macscp_sftp_open_read(handle, normalized) else {
            throw MacSCPError.operationFailed(
                operation: "Download",
                message: sftpErrorMessage(handle, fallback: "Cannot open remote file \(normalized) for reading")
            )
        }
        defer { _ = macscp_sftp_close(remoteHandle) }

        let safeOffset = (resumeOffset > 0 && FileManager.default.fileExists(atPath: localURL.path)) ? resumeOffset : 0
        if safeOffset == 0 {
            FileManager.default.createFile(atPath: localURL.path, contents: nil)
        }
        let localHandle = try FileHandle(forWritingTo: localURL)
        defer { try? localHandle.close() }

        if safeOffset > 0 {
            try localHandle.seek(toOffset: UInt64(safeOffset))
            macscp_sftp_seek64(remoteHandle, UInt64(safeOffset))
        }

        var buffer = [CChar](repeating: 0, count: 65536)
        var received: Int64 = safeOffset
        let startTime = Date()
        onProgress(TransferProgress(bytesTransferred: received, totalBytes: totalBytes, bytesPerSecond: 0))

        while true {
            try Task.checkCancellation()
            let n = macscp_sftp_read(remoteHandle, &buffer, buffer.count)
            if n < 0 {
                throw MacSCPError.operationFailed(
                    operation: "Download",
                    message: sftpErrorMessage(handle, fallback: "Read error during download")
                )
            }
            if n == 0 { break }

            let data = buffer.withUnsafeBytes { raw in
                Data(bytes: raw.baseAddress!, count: Int(n))
            }
            try localHandle.write(contentsOf: data)
            received += Int64(n)
            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            let speed = Double(received - safeOffset) / elapsed
            onProgress(TransferProgress(bytesTransferred: received, totalBytes: totalBytes, bytesPerSecond: speed))
        }
    }

    public func createDirectory(at path: String) async throws {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        let rc = macscp_sftp_mkdir(handle, normalized, 0o755)
        if rc != 0 {
            throw MacSCPError.operationFailed(
                operation: "Create Directory",
                message: sftpErrorMessage(handle, fallback: "Failed to create \(normalized)")
            )
        }
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)

        if isDirectory {
            let children = try await listDirectory(at: normalized)
            for child in children {
                try await delete(path: child.path, isDirectory: child.isDirectory)
            }
            let rc = macscp_sftp_rmdir(handle, normalized)
            if rc != 0 {
                throw MacSCPError.operationFailed(
                    operation: "Delete Directory",
                    message: sftpErrorMessage(handle, fallback: "Failed to remove \(normalized)")
                )
            }
        } else {
            let rc = macscp_sftp_unlink(handle, normalized)
            if rc != 0 {
                throw MacSCPError.operationFailed(
                    operation: "Delete File",
                    message: sftpErrorMessage(handle, fallback: "Failed to delete \(normalized)")
                )
            }
        }
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let src = PathUtilities.normalizeRemotePath(sourcePath)
        let dst = PathUtilities.normalizeRemotePath(destinationPath)
        let rc = macscp_sftp_rename(handle, src, dst)
        if rc != 0 {
            throw MacSCPError.operationFailed(
                operation: "Rename",
                message: sftpErrorMessage(handle, fallback: "Failed to rename \(src) to \(dst)")
            )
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
        guard let handle = sftp else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        var attrs = LIBSSH2_SFTP_ATTRIBUTES()
        attrs.flags = UInt(LIBSSH2_SFTP_ATTR_PERMISSIONS)
        attrs.permissions = UInt(mode)
        let rc = macscp_sftp_setstat(handle, normalized, &attrs)
        if rc != 0 {
            throw MacSCPError.operationFailed(
                operation: "Change Permissions",
                message: sftpErrorMessage(handle, fallback: "Failed to chmod \(normalized)")
            )
        }
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        let spec = Self.buildChownSpec(owner: owner, group: group)
        guard !spec.isEmpty else { return }
        let quotedPath = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(path))
        let quotedSpec = PathUtilities.posixShellQuote(spec)
        let res = try ssh.execCommand("chown \(quotedSpec) \(quotedPath)")
        if res.exitCode != 0 {
            let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MacSCPError.operationFailed(
                operation: "Change Ownership",
                message: err.isEmpty ? "chown exited with code \(res.exitCode)" : err
            )
        }
    }

    private static func buildChownSpec(owner: String?, group: String?) -> String {
        let o = owner?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let g = group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !o.isEmpty && !g.isEmpty { return "\(o):\(g)" }
        if !o.isEmpty { return o }
        if !g.isEmpty { return ":\(g)" }
        return ""
    }

    private func sftpErrorMessage(_ handle: OpaquePointer, fallback: String) -> String {
        let code = macscp_sftp_last_error(handle)
        if let sshMsg = ssh.lastErrorMessage(), !sshMsg.isEmpty {
            return "\(sshMsg) (SFTP code \(code))"
        }
        return "\(fallback) (SFTP code \(code))"
    }
}

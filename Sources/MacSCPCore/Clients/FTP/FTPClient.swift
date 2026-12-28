import CLibCurlBridge
import Foundation

private final class CurlDataBuffer {
    var data = Data()
}

private final class CurlFileWriteContext {
    let handle: FileHandle
    init(handle: FileHandle) { self.handle = handle }
}

private final class CurlFileReadContext {
    let handle: FileHandle
    init(handle: FileHandle) { self.handle = handle }
}

private final class CurlProgressContext {
    let isUpload: Bool
    let totalOverride: Int64
    let onProgress: @Sendable (TransferProgress) -> Void

    init(isUpload: Bool, totalOverride: Int64 = 0, onProgress: @escaping @Sendable (TransferProgress) -> Void) {
        self.isUpload = isUpload
        self.totalOverride = totalOverride
        self.onProgress = onProgress
    }
}

private func curlWriteToBuffer(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let count = size * nmemb
    let buf = Unmanaged<CurlDataBuffer>.fromOpaque(userdata).takeUnretainedValue()
    ptr.withMemoryRebound(to: UInt8.self, capacity: count) { bytes in
        buf.data.append(bytes, count: count)
    }
    return count
}

private func curlWriteToFile(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let count = size * nmemb
    let ctx = Unmanaged<CurlFileWriteContext>.fromOpaque(userdata).takeUnretainedValue()
    let data = Data(bytes: ptr, count: count)
    do {
        try ctx.handle.write(contentsOf: data)
        return count
    } catch {
        return 0
    }
}

private func curlReadFromFile(
    ptr: UnsafeMutablePointer<CChar>?,
    size: Int,
    nmemb: Int,
    userdata: UnsafeMutableRawPointer?
) -> Int {
    guard let ptr, let userdata else { return 0 }
    let maxBytes = size * nmemb
    let ctx = Unmanaged<CurlFileReadContext>.fromOpaque(userdata).takeUnretainedValue()
    do {
        let chunk = try ctx.handle.read(upToCount: maxBytes) ?? Data()
        if chunk.isEmpty { return 0 }
        chunk.copyBytes(to: UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: chunk.count)
        return chunk.count
    } catch {
        return Int(CURL_READFUNC_ABORT)
    }
}

private func curlProgressCallback(
    clientp: UnsafeMutableRawPointer?,
    dltotal: curl_off_t,
    dlnow: curl_off_t,
    ultotal: curl_off_t,
    ulnow: curl_off_t
) -> Int32 {
    guard let clientp else { return 0 }
    let ctx = Unmanaged<CurlProgressContext>.fromOpaque(clientp).takeUnretainedValue()
    if ctx.isUpload {
        let total = ultotal > 0 ? Int64(ultotal) : ctx.totalOverride
        ctx.onProgress(TransferProgress(bytesTransferred: Int64(ulnow), totalBytes: total))
    } else {
        ctx.onProgress(TransferProgress(bytesTransferred: Int64(dlnow), totalBytes: Int64(dltotal)))
    }
    return 0
}

public actor FTPClient: RemoteFileSystem {
    private static let globalInitOnce: Void = {
        macscp_curl_global_init()
    }()

    public nonisolated let capabilities: ProtocolCapabilities = [.chmod, .chown, .rename, .folders, .resume]
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let credentials: ConnectionCredentials
    private var isConnected = false

    public init(profile: ConnectionProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
    }

    public func connect() async throws {
        _ = Self.globalInitOnce
        let initial = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        self.currentDirectory = initial
        self.isConnected = true
        // Validate connectivity & auth immediately
        _ = try await listDirectory(at: initial)
    }

    public func disconnect() async {
        isConnected = false
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        guard isConnected else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        let dirPath = normalized == "/" ? "/" : normalized + "/"

        // Try MLSD first, fall back to standard LIST
        do {
            let mlsdOutput = try performListing(remotePath: dirPath, customRequest: "MLSD")
            let parsed = FTPListParser.parseMLSD(output: mlsdOutput, basePath: normalized)
            self.currentDirectory = normalized
            return parsed
        } catch {
            let listOutput = try performListing(remotePath: dirPath, customRequest: nil)
            let parsed = FTPListParser.parseLIST(output: listOutput, basePath: normalized)
            self.currentDirectory = normalized
            return parsed
        }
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
        guard isConnected else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = (attrs[.size] as? Int64) ?? 0
        let localHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? localHandle.close() }

        let safeOffset = max(0, min(resumeOffset, totalBytes))
        if safeOffset > 0 {
            try localHandle.seek(toOffset: UInt64(safeOffset))
        }

        guard let curl = makeCurlHandle(remotePath: normalized) else {
            throw MacSCPError.operationFailed(operation: "FTP Upload", message: "Failed to create curl handle")
        }
        defer { macscp_curl_cleanup(curl) }

        let readCtx = CurlFileReadContext(handle: localHandle)
        let startTime = Date()
        let progCtx = CurlProgressContext(isUpload: true, totalOverride: totalBytes - safeOffset) { p in
            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            let speed = Double(p.bytesTransferred) / elapsed
            onProgress(TransferProgress(bytesTransferred: safeOffset + p.bytesTransferred, totalBytes: totalBytes, bytesPerSecond: speed))
        }

        _ = macscp_curl_setopt_long(curl, CURLOPT_UPLOAD, 1)
        if safeOffset > 0 {
            _ = macscp_curl_setopt_long(curl, CURLOPT_APPEND, 1)
        }
        _ = macscp_curl_setopt_int64(curl, CURLOPT_INFILESIZE_LARGE, totalBytes - safeOffset)
        _ = macscp_curl_setopt_read_cb(curl, curlReadFromFile, Unmanaged.passUnretained(readCtx).toOpaque())
        _ = macscp_curl_setopt_xferinfo_cb(curl, curlProgressCallback, Unmanaged.passUnretained(progCtx).toOpaque())

        let rc = macscp_curl_perform(curl)
        if rc != CURLE_OK {
            throw MacSCPError.operationFailed(operation: "FTP Upload", message: String(cString: macscp_curl_strerror(rc)))
        }
        onProgress(TransferProgress(bytesTransferred: totalBytes, totalBytes: totalBytes))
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
        guard isConnected else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(remotePath)

        let safeOffset = (resumeOffset > 0 && FileManager.default.fileExists(atPath: localURL.path)) ? resumeOffset : 0
        if safeOffset == 0 {
            FileManager.default.createFile(atPath: localURL.path, contents: nil)
        }
        let localHandle = try FileHandle(forWritingTo: localURL)
        defer { try? localHandle.close() }
        if safeOffset > 0 {
            try localHandle.seek(toOffset: UInt64(safeOffset))
        }

        guard let curl = makeCurlHandle(remotePath: normalized) else {
            throw MacSCPError.operationFailed(operation: "FTP Download", message: "Failed to create curl handle")
        }
        defer { macscp_curl_cleanup(curl) }

        let writeCtx = CurlFileWriteContext(handle: localHandle)
        let startTime = Date()
        let progCtx = CurlProgressContext(isUpload: false) { p in
            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            let speed = Double(p.bytesTransferred) / elapsed
            let total = p.totalBytes > 0 ? safeOffset + p.totalBytes : 0
            onProgress(TransferProgress(bytesTransferred: safeOffset + p.bytesTransferred, totalBytes: total, bytesPerSecond: speed))
        }

        if safeOffset > 0 {
            _ = macscp_curl_setopt_int64(curl, CURLOPT_RESUME_FROM_LARGE, safeOffset)
        }
        _ = macscp_curl_setopt_write_cb(curl, curlWriteToFile, Unmanaged.passUnretained(writeCtx).toOpaque())
        _ = macscp_curl_setopt_xferinfo_cb(curl, curlProgressCallback, Unmanaged.passUnretained(progCtx).toOpaque())

        let rc = macscp_curl_perform(curl)
        if rc != CURLE_OK {
            throw MacSCPError.operationFailed(operation: "FTP Download", message: String(cString: macscp_curl_strerror(rc)))
        }
    }

    public func createDirectory(at path: String) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        try performQuoteCommands(["MKD \(normalized)"])
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        if isDirectory {
            let children = try await listDirectory(at: normalized)
            for child in children {
                try await delete(path: child.path, isDirectory: child.isDirectory)
            }
            try performQuoteCommands(["RMD \(normalized)"])
        } else {
            try performQuoteCommands(["DELE \(normalized)"])
        }
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        let src = PathUtilities.normalizeRemotePath(sourcePath)
        let dst = PathUtilities.normalizeRemotePath(destinationPath)
        try performQuoteCommands(["RNFR \(src)", "RNTO \(dst)"])
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        let octal = String(format: "%04o", mode & 0o7777)
        try performQuoteCommands(["SITE CHMOD \(octal) \(normalized)"])
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        let o = owner?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let g = group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let spec: String
        if !o.isEmpty && !g.isEmpty { spec = "\(o):\(g)" }
        else if !o.isEmpty { spec = o }
        else if !g.isEmpty { spec = ":\(g)" }
        else { return }
        try performQuoteCommands(["SITE CHOWN \(spec) \(normalized)"])
    }

    // MARK: - Helpers

    private func makeCurlHandle(remotePath: String) -> UnsafeMutableRawPointer? {
        guard let curl = macscp_curl_init() else { return nil }
        let scheme: String
        if profile.protocolType == .ftps || profile.ftpTLSMode == .implicit {
            scheme = "ftps"
        } else {
            scheme = "ftp"
        }

        let encodedPath = remotePath
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")

        let urlStr = "\(scheme)://\(profile.host):\(profile.port)\(encodedPath)"
        _ = macscp_curl_setopt_string(curl, CURLOPT_URL, urlStr)
        _ = macscp_curl_setopt_long(curl, CURLOPT_CONNECTTIMEOUT, 15)

        if case .anonymous = profile.authMethod {
            _ = macscp_curl_setopt_string(curl, CURLOPT_USERNAME, "anonymous")
            _ = macscp_curl_setopt_string(curl, CURLOPT_PASSWORD, "anonymous@macscp.local")
        } else if !profile.username.isEmpty {
            _ = macscp_curl_setopt_string(curl, CURLOPT_USERNAME, profile.username)
            _ = macscp_curl_setopt_string(curl, CURLOPT_PASSWORD, credentials.secret)
        }

        if profile.protocolType == .ftps || profile.ftpTLSMode == .explicit || profile.ftpTLSMode == .implicit {
            _ = macscp_curl_setopt_long(curl, CURLOPT_USE_SSL, CURLUSESSL_ALL)
        }

        if profile.allowInsecureCerts {
            _ = macscp_curl_setopt_long(curl, CURLOPT_SSL_VERIFYPEER, 0)
            _ = macscp_curl_setopt_long(curl, CURLOPT_SSL_VERIFYHOST, 0)
        }

        return curl
    }

    private func performListing(remotePath: String, customRequest: String?) throws -> String {
        guard let curl = makeCurlHandle(remotePath: remotePath) else {
            throw MacSCPError.operationFailed(operation: "FTP List", message: "Failed to initialize curl")
        }
        defer { macscp_curl_cleanup(curl) }

        if let customRequest {
            _ = macscp_curl_setopt_string(curl, CURLOPT_CUSTOMREQUEST, customRequest)
        }

        let buffer = CurlDataBuffer()
        _ = macscp_curl_setopt_write_cb(curl, curlWriteToBuffer, Unmanaged.passUnretained(buffer).toOpaque())

        let rc = macscp_curl_perform(curl)
        if rc != CURLE_OK {
            throw MacSCPError.operationFailed(operation: "FTP List", message: String(cString: macscp_curl_strerror(rc)))
        }
        return String(data: buffer.data, encoding: .utf8) ?? ""
    }

    private func performQuoteCommands(_ commands: [String]) throws {
        guard isConnected else { throw MacSCPError.notConnected }
        guard let curl = makeCurlHandle(remotePath: "/") else {
            throw MacSCPError.operationFailed(operation: "FTP Command", message: "Failed to initialize curl")
        }
        defer { macscp_curl_cleanup(curl) }

        var slist: UnsafeMutablePointer<curl_slist>?
        for cmd in commands {
            slist = macscp_curl_slist_append(slist, cmd)
        }
        defer {
            if let slist { macscp_curl_slist_free_all(slist) }
        }

        let discardBuf = CurlDataBuffer()
        _ = macscp_curl_setopt_long(curl, CURLOPT_NOBODY, 1)
        _ = macscp_curl_setopt_slist(curl, CURLOPT_QUOTE, slist)
        _ = macscp_curl_setopt_write_cb(curl, curlWriteToBuffer, Unmanaged.passUnretained(discardBuf).toOpaque())

        let rc = macscp_curl_perform(curl)
        if rc != CURLE_OK {
            throw MacSCPError.operationFailed(operation: "FTP Command", message: String(cString: macscp_curl_strerror(rc)))
        }
    }
}

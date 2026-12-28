import Foundation

private final class InsecureTLSDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

public actor WebDAVClient: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = [.rename, .folders]
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let credentials: ConnectionCredentials
    private let session: URLSession
    private var baseURL: URL?
    private var basePathPrefix: String = ""

    public init(profile: ConnectionProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        if profile.allowInsecureCerts {
            self.session = URLSession(configuration: config, delegate: InsecureTLSDelegate(), delegateQueue: nil)
        } else {
            self.session = URLSession(configuration: config)
        }
    }

    public func connect() async throws {
        let resolvedBase = try buildBaseURL()
        self.baseURL = resolvedBase
        self.basePathPrefix = resolvedBase.path == "/" ? "" : resolvedBase.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !self.basePathPrefix.isEmpty {
            self.basePathPrefix = "/" + self.basePathPrefix
        }

        let initial = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        _ = try await listDirectory(at: initial)
    }

    public func disconnect() async {
        baseURL = nil
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        let normalized = PathUtilities.normalizeRemotePath(path)
        let url = try makeURL(for: normalized, trailingSlash: true)

        var req = makeRequest(url: url, method: "PROPFIND")
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:displayname/>
            <D:getcontentlength/>
            <D:getlastmodified/>
            <D:resourcetype/>
          </D:prop>
        </D:propfind>
        """.data(using: .utf8)

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 207])

        self.currentDirectory = normalized
        return WebDAVXMLParser.parse(data: data, requestedPath: normalized, basePathPrefix: basePathPrefix)
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        let normalized = PathUtilities.normalizeRemotePath(remotePath)
        let url = try makeURL(for: normalized, trailingSlash: false)
        let fileData = try Data(contentsOf: localURL)
        let total = Int64(fileData.count)

        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: total))
        var req = makeRequest(url: url, method: "PUT")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")

        let (_, response) = try await session.upload(for: req, from: fileData)
        try validateHTTP(response, allowedCodes: [200, 201, 204])
        onProgress(TransferProgress(bytesTransferred: total, totalBytes: total))
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        let normalized = PathUtilities.normalizeRemotePath(remotePath)
        let url = try makeURL(for: normalized, trailingSlash: false)
        let req = makeRequest(url: url, method: "GET")

        let (asyncBytes, response) = try await session.bytes(for: req)
        try validateHTTP(response, allowedCodes: [200])

        let expected = response.expectedContentLength > 0 ? response.expectedContentLength : 0
        FileManager.default.createFile(atPath: localURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: localURL)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65536)
        var received: Int64 = 0
        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: expected))

        for try await byte in asyncBytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 65536 {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                onProgress(TransferProgress(bytesTransferred: received, totalBytes: expected))
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
            onProgress(TransferProgress(bytesTransferred: received, totalBytes: max(expected, received)))
        }
    }

    public func createDirectory(at path: String) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        let url = try makeURL(for: normalized, trailingSlash: true)
        let req = makeRequest(url: url, method: "MKCOL")
        let (_, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 201, 204])
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        let normalized = PathUtilities.normalizeRemotePath(path)
        let url = try makeURL(for: normalized, trailingSlash: isDirectory)
        let req = makeRequest(url: url, method: "DELETE")
        let (_, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 202, 204])
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        let srcURL = try makeURL(for: PathUtilities.normalizeRemotePath(sourcePath), trailingSlash: false)
        let dstURL = try makeURL(for: PathUtilities.normalizeRemotePath(destinationPath), trailingSlash: false)
        var req = makeRequest(url: srcURL, method: "MOVE")
        req.setValue(dstURL.absoluteString, forHTTPHeaderField: "Destination")
        req.setValue("T", forHTTPHeaderField: "Overwrite")
        let (_, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 201, 204])
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        throw MacSCPError.unsupportedOperation("WebDAV does not support POSIX chmod permissions.")
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        throw MacSCPError.unsupportedOperation("WebDAV does not support POSIX chown ownership.")
    }

    // MARK: - Helpers

    private func buildBaseURL() throws -> URL {
        let trimmed = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MacSCPError.invalidConfiguration("WebDAV host/URL is required.")
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let url = URL(string: trimmed) else {
                throw MacSCPError.invalidConfiguration("Invalid WebDAV URL: \(trimmed)")
            }
            return url
        }
        let scheme = profile.useHTTPS ? "https" : "http"
        let portSuffix = ((scheme == "https" && profile.port == 443) || (scheme == "http" && profile.port == 80))
            ? ""
            : ":\(profile.port)"
        guard let url = URL(string: "\(scheme)://\(trimmed)\(portSuffix)") else {
            throw MacSCPError.invalidConfiguration("Invalid WebDAV URL for host \(trimmed)")
        }
        return url
    }

    private func makeURL(for remotePath: String, trailingSlash: Bool) throws -> URL {
        guard let base = baseURL else { throw MacSCPError.notConnected }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        let baseClean = base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let pathClean = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var combined = "/" + [baseClean, pathClean].filter { !$0.isEmpty }.joined(separator: "/")
        if trailingSlash && !combined.hasSuffix("/") {
            combined += "/"
        }
        comps?.path = combined
        guard let url = comps?.url else {
            throw MacSCPError.invalidConfiguration("Could not construct URL for path \(remotePath)")
        }
        return url
    }

    private func makeRequest(url: URL, method: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if !profile.username.isEmpty {
            let authStr = "\(profile.username):\(credentials.secret)"
            if let authData = authStr.data(using: .utf8) {
                req.setValue("Basic \(authData.base64EncodedString())", forHTTPHeaderField: "Authorization")
            }
        }
        return req
    }

    private func validateHTTP(_ response: URLResponse, allowedCodes: Set<Int>) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MacSCPError.connectionFailed("Invalid HTTP response.")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw MacSCPError.authenticationFailed("HTTP \(http.statusCode) Unauthorized/Forbidden")
        }
        if !allowedCodes.contains(http.statusCode) {
            throw MacSCPError.httpError(
                statusCode: http.statusCode,
                message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            )
        }
    }
}

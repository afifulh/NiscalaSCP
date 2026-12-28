import Foundation

public actor S3Client: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = [.rename, .folders]
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile
    private let credentials: ConnectionCredentials
    private let session: URLSession

    private var bucket: String = ""
    private var region: String = "us-east-1"
    private var endpointURL: URL?
    private var signer: AWSSigV4Signer?

    public init(profile: ConnectionProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        self.session = URLSession(configuration: config)
    }

    public func connect() async throws {
        guard case let .awsCredentials(accessKeyId, region, bucket, endpoint) = profile.authMethod else {
            throw MacSCPError.invalidConfiguration("S3 requires AWS credentials (Access Key, Secret, Region, Bucket).")
        }
        guard !bucket.isEmpty else {
            throw MacSCPError.invalidConfiguration("S3 bucket name is required.")
        }

        self.bucket = bucket
        self.region = region.isEmpty ? "us-east-1" : region
        self.signer = AWSSigV4Signer(
            accessKeyId: accessKeyId,
            secretAccessKey: credentials.secret,
            region: self.region,
            service: "s3"
        )

        if let endpoint, !endpoint.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let url = URL(string: endpoint) else {
                throw MacSCPError.invalidConfiguration("Invalid S3 endpoint URL: \(endpoint)")
            }
            self.endpointURL = url
        } else {
            self.endpointURL = URL(string: "https://s3.\(self.region).amazonaws.com")
        }

        let initial = PathUtilities.normalizeRemotePath(profile.initialRemotePath)
        _ = try await listDirectory(at: initial)
    }

    public func disconnect() async {
        signer = nil
        endpointURL = nil
    }

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        guard let signer else { throw MacSCPError.notConnected }
        let normalized = PathUtilities.normalizeRemotePath(path)
        let prefix = s3Prefix(for: normalized)

        var comps = try bucketBaseComponents()
        var queryItems = [
            URLQueryItem(name: "list-type", value: "2"),
            URLQueryItem(name: "delimiter", value: "/")
        ]
        if !prefix.isEmpty {
            queryItems.append(URLQueryItem(name: "prefix", value: prefix))
        }
        comps.queryItems = queryItems
        guard let url = comps.url else { throw MacSCPError.invalidConfiguration("Invalid S3 list URL") }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req = signer.sign(request: req)

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200])

        self.currentDirectory = normalized
        return S3XMLParser.parseListObjectsV2(data: data, currentPrefix: prefix)
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let signer else { throw MacSCPError.notConnected }
        let key = s3Key(for: remotePath)
        let fileData = try Data(contentsOf: localURL)
        let total = Int64(fileData.count)

        onProgress(TransferProgress(bytesTransferred: 0, totalBytes: total))
        let url = try objectURL(forKey: key)
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.httpBody = fileData
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req = signer.sign(request: req)

        let (_, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 201, 204])
        onProgress(TransferProgress(bytesTransferred: total, totalBytes: total))
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        guard let signer else { throw MacSCPError.notConnected }
        let key = s3Key(for: remotePath)
        let url = try objectURL(forKey: key)

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req = signer.sign(request: req)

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
        guard let signer else { throw MacSCPError.notConnected }
        let key = s3Key(for: path) + "/"
        let url = try objectURL(forKey: key)
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.httpBody = Data()
        req = signer.sign(request: req)
        let (_, response) = try await session.data(for: req)
        try validateHTTP(response, allowedCodes: [200, 201, 204])
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        guard let signer else { throw MacSCPError.notConnected }
        if isDirectory {
            let children = try await listDirectory(at: path)
            for child in children {
                try await delete(path: child.path, isDirectory: child.isDirectory)
            }
            // Also remove folder marker object if present
            let markerURL = try objectURL(forKey: s3Key(for: path) + "/")
            var req = URLRequest(url: markerURL)
            req.httpMethod = "DELETE"
            req = signer.sign(request: req)
            _ = try? await session.data(for: req)
        } else {
            let url = try objectURL(forKey: s3Key(for: path))
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req = signer.sign(request: req)
            let (_, response) = try await session.data(for: req)
            try validateHTTP(response, allowedCodes: [200, 204])
        }
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        guard let signer else { throw MacSCPError.notConnected }
        let srcKey = s3Key(for: sourcePath)
        let dstKey = s3Key(for: destinationPath)

        // S3 has no native rename: CopyObject then DeleteObject
        let dstURL = try objectURL(forKey: dstKey)
        var copyReq = URLRequest(url: dstURL)
        copyReq.httpMethod = "PUT"
        copyReq.setValue("/\(bucket)/\(AWSSigV4Signer.awsPercentEncode(srcKey))", forHTTPHeaderField: "x-amz-copy-source")
        copyReq = signer.sign(request: copyReq)

        let (_, copyResp) = try await session.data(for: copyReq)
        try validateHTTP(copyResp, allowedCodes: [200])

        try await delete(path: sourcePath, isDirectory: false)
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        throw MacSCPError.unsupportedOperation("Amazon S3 uses IAM/ACL policies rather than POSIX chmod.")
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        throw MacSCPError.unsupportedOperation("Amazon S3 does not support POSIX chown ownership.")
    }

    public func generatePresignedURL(remotePath: String, expiresInSeconds: Int) async throws -> URL? {
        guard let signer else { throw MacSCPError.notConnected }
        let url = try objectURL(forKey: s3Key(for: remotePath))
        return signer.presignGET(url: url, expiresInSeconds: expiresInSeconds)
    }

    // MARK: - Helpers

    private func bucketBaseComponents() throws -> URLComponents {
        guard let endpoint = endpointURL,
              var comps = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw MacSCPError.notConnected
        }
        // Path-style addressing works universally for AWS S3, MinIO, R2, and custom endpoints
        let existing = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        comps.path = existing.isEmpty ? "/\(bucket)" : "/\(existing)/\(bucket)"
        return comps
    }

    private func objectURL(forKey key: String) throws -> URL {
        var comps = try bucketBaseComponents()
        comps.path += "/\(key)"
        guard let url = comps.url else {
            throw MacSCPError.invalidConfiguration("Could not build S3 URL for key \(key)")
        }
        return url
    }

    private func s3Key(for path: String) -> String {
        PathUtilities.normalizeRemotePath(path).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func s3Prefix(for path: String) -> String {
        let clean = s3Key(for: path)
        return clean.isEmpty ? "" : clean + "/"
    }

    private func validateHTTP(_ response: URLResponse, allowedCodes: Set<Int>) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MacSCPError.connectionFailed("Invalid S3 HTTP response.")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw MacSCPError.authenticationFailed("S3 Access Denied (HTTP \(http.statusCode))")
        }
        if !allowedCodes.contains(http.statusCode) {
            throw MacSCPError.httpError(
                statusCode: http.statusCode,
                message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            )
        }
    }
}

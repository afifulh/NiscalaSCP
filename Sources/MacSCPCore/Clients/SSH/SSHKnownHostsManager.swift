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

/// The server's host key is unknown or differs from the approved one. Nothing was sent to authenticate.
public struct SSHHostKeyNotTrustedError: LocalizedError, Sendable {
    /// `.unknown` or `.mismatched`.
    public let result: HostKeyVerificationResult

    public var errorDescription: String? {
        switch result {
        case .unknown(let info):
            return "Host key for \(info.hostKeyIdentifier) is not trusted yet (\(info.sha256Fingerprint))."
        case .mismatched(_, let info):
            return "Host key for \(info.hostKeyIdentifier) has CHANGED (\(info.sha256Fingerprint))."
        case .matched:
            return "Host key verification failed."
        }
    }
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

    /// Throws unless `info` matches a fingerprint the user has already approved.
    public func requireTrusted(_ info: SSHHostKeyInfo) throws {
        let result = verify(info: info)
        guard result == .matched else { throw SSHHostKeyNotTrustedError(result: result) }
    }

    private func loadAll() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }
}

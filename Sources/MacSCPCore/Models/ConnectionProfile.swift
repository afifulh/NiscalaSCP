import Foundation

public enum AuthMethod: Codable, Hashable, Sendable {
    case password
    case privateKey(path: String)
    case sshAgent
    case awsCredentials(accessKeyId: String, region: String, bucket: String, endpoint: String?)
    case anonymous
}

public enum FTPTLSMode: String, Codable, CaseIterable, Sendable {
    case none
    case explicit
    case implicit

    public var displayName: String {
        switch self {
        case .none: return "Plain FTP"
        case .explicit: return "Explicit TLS (FTPES)"
        case .implicit: return "Implicit TLS (FTPS)"
        }
    }
}

public struct ConnectionProfile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var group: String
    public var protocolType: ProtocolType
    public var host: String
    public var port: Int
    public var username: String
    public var authMethod: AuthMethod
    public var initialRemotePath: String
    public var initialLocalPath: String
    public var ftpTLSMode: FTPTLSMode
    public var useHTTPS: Bool
    public var allowInsecureCerts: Bool
    public var favoriteRemotePaths: [String]
    public var passwordSource: PasswordManagerReference?

    public init(
        id: UUID = UUID(),
        name: String = "",
        group: String = "",
        protocolType: ProtocolType = .sftp,
        host: String = "",
        port: Int? = nil,
        username: String = "",
        authMethod: AuthMethod = .password,
        initialRemotePath: String = "/",
        initialLocalPath: String = NSHomeDirectory(),
        ftpTLSMode: FTPTLSMode = .explicit,
        useHTTPS: Bool = true,
        allowInsecureCerts: Bool = false,
        favoriteRemotePaths: [String] = [],
        passwordSource: PasswordManagerReference? = nil
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.protocolType = protocolType
        self.host = host
        self.port = port ?? protocolType.defaultPort
        self.username = username
        self.authMethod = authMethod
        self.initialRemotePath = initialRemotePath
        self.initialLocalPath = initialLocalPath
        self.ftpTLSMode = ftpTLSMode
        self.useHTTPS = useHTTPS
        self.allowInsecureCerts = allowInsecureCerts
        self.favoriteRemotePaths = favoriteRemotePaths
        self.passwordSource = passwordSource
    }

    // Backward-compatible decoder so existing profiles.json without newer fields still load cleanly
    private enum CodingKeys: String, CodingKey {
        case id, name, group, protocolType, host, port, username, authMethod
        case initialRemotePath, initialLocalPath, ftpTLSMode, useHTTPS, allowInsecureCerts, favoriteRemotePaths, passwordSource
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.group = try c.decodeIfPresent(String.self, forKey: .group) ?? ""
        self.protocolType = try c.decode(ProtocolType.self, forKey: .protocolType)
        self.host = try c.decode(String.self, forKey: .host)
        self.port = try c.decodeIfPresent(Int.self, forKey: .port) ?? protocolType.defaultPort
        self.username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        self.authMethod = try c.decodeIfPresent(AuthMethod.self, forKey: .authMethod) ?? .password
        self.initialRemotePath = try c.decodeIfPresent(String.self, forKey: .initialRemotePath) ?? "/"
        self.initialLocalPath = try c.decodeIfPresent(String.self, forKey: .initialLocalPath) ?? NSHomeDirectory()
        self.ftpTLSMode = try c.decodeIfPresent(FTPTLSMode.self, forKey: .ftpTLSMode) ?? .explicit
        self.useHTTPS = try c.decodeIfPresent(Bool.self, forKey: .useHTTPS) ?? true
        self.allowInsecureCerts = try c.decodeIfPresent(Bool.self, forKey: .allowInsecureCerts) ?? false
        self.favoriteRemotePaths = try c.decodeIfPresent([String].self, forKey: .favoriteRemotePaths) ?? []
        self.passwordSource = try c.decodeIfPresent(PasswordManagerReference.self, forKey: .passwordSource)
    }

    public var normalizedGroup: String {
        let trimmed = group.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Ungrouped" : trimmed
    }

    public var displayTitle: String {
        if !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        if protocolType == .s3, case let .awsCredentials(_, _, bucket, _) = authMethod {
            return "s3://\(bucket)"
        }
        let userPrefix = username.isEmpty ? "" : "\(username)@"
        return "\(userPrefix)\(host)"
    }
}

public struct ConnectionCredentials: Sendable {
    public let secret: String // password, private key passphrase, or S3 secret access key

    public init(secret: String = "") {
        self.secret = secret
    }
}

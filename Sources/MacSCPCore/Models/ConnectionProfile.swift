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

public enum TunnelDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case local  // -L localPort:remoteHost:remotePort
    case remote // -R remotePort:remoteHost:localPort

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .local: return "Local (-L)"
        case .remote: return "Remote (-R)"
        }
    }
}

public struct SSHTunnelRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var direction: TunnelDirection
    public var localPort: Int
    public var remoteHost: String
    public var remotePort: Int
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        name: String = "",
        direction: TunnelDirection = .local,
        localPort: Int = 5432,
        remoteHost: String = "127.0.0.1",
        remotePort: Int = 5432,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.direction = direction
        self.localPort = localPort
        self.remoteHost = remoteHost
        self.remotePort = remotePort
        self.enabled = enabled
    }

    public var sshFlagArguments: [String] {
        switch direction {
        case .local:
            return ["-L", "127.0.0.1:\(localPort):\(remoteHost):\(remotePort)"]
        case .remote:
            return ["-R", "\(remotePort):\(remoteHost):\(localPort)"]
        }
    }

    public var summary: String {
        switch direction {
        case .local:
            return "L :\(localPort) → \(remoteHost):\(remotePort)"
        case .remote:
            return "R :\(remotePort) → \(remoteHost):\(localPort)"
        }
    }
}

public enum HostDeviceIcon: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case custom

    // Linux Distributions
    case linux
    case ubuntu
    case debian
    case arch
    case manjaro
    case linuxMint
    case fedora
    case redHat
    case centos
    case rocky
    case alma
    case openSUSE
    case alpine
    case kali
    case gentoo
    case nixos
    case popOS
    case elementary
    case oracle
    case proxmox
    case amazonLinux
    case raspberryPi

    // Other Operating Systems
    case macos
    case windows
    case freebsd

    // Network & Infrastructure
    case server
    case router
    case switchDevice
    case firewall
    case nas
    case cloud
    case database
    case docker

    public var id: String { rawValue }

    public static let linuxDistros: [HostDeviceIcon] = [
        .linux, .ubuntu, .debian, .arch, .manjaro, .linuxMint,
        .fedora, .redHat, .centos, .rocky, .alma, .openSUSE,
        .alpine, .kali, .gentoo, .nixos, .popOS, .elementary,
        .oracle, .proxmox, .amazonLinux, .raspberryPi
    ]

    public static let operatingSystems: [HostDeviceIcon] = [
        .macos, .windows, .freebsd
    ]

    public static let infrastructureIcons: [HostDeviceIcon] = [
        .server, .router, .switchDevice, .firewall, .nas, .cloud, .database, .docker
    ]

    public var displayName: String {
        switch self {
        case .auto: return "Auto-Detect"
        case .custom: return "Custom Image"
        case .linux: return "Linux (Generic)"
        case .ubuntu: return "Ubuntu"
        case .debian: return "Debian"
        case .arch: return "Arch Linux"
        case .manjaro: return "Manjaro"
        case .linuxMint: return "Linux Mint"
        case .fedora: return "Fedora"
        case .redHat: return "Red Hat (RHEL)"
        case .centos: return "CentOS"
        case .rocky: return "Rocky Linux"
        case .alma: return "AlmaLinux"
        case .openSUSE: return "openSUSE"
        case .alpine: return "Alpine Linux"
        case .kali: return "Kali Linux"
        case .gentoo: return "Gentoo"
        case .nixos: return "NixOS"
        case .popOS: return "Pop!_OS"
        case .elementary: return "elementary OS"
        case .oracle: return "Oracle Linux"
        case .proxmox: return "Proxmox VE"
        case .amazonLinux: return "Amazon Linux"
        case .raspberryPi: return "Raspberry Pi OS"
        case .macos: return "macOS"
        case .windows: return "Windows"
        case .freebsd: return "FreeBSD"
        case .server: return "Server"
        case .router: return "Router"
        case .switchDevice: return "Switch"
        case .firewall: return "Firewall"
        case .nas: return "NAS / Storage"
        case .cloud: return "Cloud / S3"
        case .database: return "Database"
        case .docker: return "Docker / Container"
        }
    }

    public var symbolName: String {
        switch self {
        case .auto: return "dot.scope"
        case .custom: return "photo.fill"
        case .linux: return "terminal.fill"
        case .ubuntu: return "circle.hexagongrid.fill"
        case .debian: return "swirl.circle.righthalf.filled"
        case .arch: return "triangle.fill"
        case .manjaro: return "square.split.bottomrightquarter.fill"
        case .linuxMint: return "leaf.fill"
        case .fedora: return "f.circle.fill"
        case .redHat: return "theatermasks.fill"
        case .centos: return "cube.fill"
        case .rocky: return "mountain.2.fill"
        case .alma: return "seal.fill"
        case .openSUSE: return "lizard.fill"
        case .alpine: return "snowflake"
        case .kali: return "bolt.shield.fill"
        case .gentoo: return "g.circle.fill"
        case .nixos: return "hexagon.fill"
        case .popOS: return "p.circle.fill"
        case .elementary: return "e.circle.fill"
        case .oracle: return "o.circle.fill"
        case .proxmox: return "square.stack.3d.up.fill"
        case .amazonLinux: return "a.circle.fill"
        case .raspberryPi: return "cpu.fill"
        case .macos: return "laptopcomputer"
        case .windows: return "square.grid.2x2.fill"
        case .freebsd: return "flame.fill"
        case .server: return "server.rack"
        case .router: return "wifi.router.fill"
        case .switchDevice: return "arrow.left.arrow.right.square.fill"
        case .firewall: return "shield.lefthalf.filled"
        case .nas: return "externaldrive.connected.to.line.below.fill"
        case .cloud: return "cloud.fill"
        case .database: return "cylinder.split.1x2.fill"
        case .docker: return "shippingbox.fill"
        }
    }

    /// Resolves `.auto` by inspecting protocol, `isWindowsHost`, `isNetworkDevice`, name, group, and host.
    public static func resolve(for profile: ConnectionProfile) -> HostDeviceIcon {
        if profile.deviceIcon == .custom,
           let path = profile.customIconPath,
           !path.isEmpty {
            return .custom
        }
        if profile.deviceIcon != .auto && profile.deviceIcon != .custom {
            return profile.deviceIcon
        }
        if profile.isWindowsHost { return .windows }
        if profile.protocolType == .s3 { return .cloud }
        let haystack = "\(profile.name) \(profile.group) \(profile.host)".lowercased()

        if haystack.contains("firewall") || haystack.contains("forti") || haystack.contains("pfsense") || haystack.contains("opnsense") || haystack.contains("paloalto") || haystack.range(of: #"\bfw\b"#, options: .regularExpression) != nil {
            return .firewall
        }
        if haystack.contains("switch") || haystack.contains("aruba") || haystack.contains("procurve") || haystack.contains("catalyst") || haystack.contains("nexus") || haystack.range(of: #"\bsw\b|\bsw[-_0-9]"#, options: .regularExpression) != nil {
            return .switchDevice
        }
        if haystack.contains("router") || haystack.contains("mikrotik") || haystack.contains("routeros") || haystack.contains("juniper") || haystack.contains("vyos") || haystack.contains("cisco") || haystack.contains("unifi") || haystack.range(of: #"\brtr\b|\bgw\b"#, options: .regularExpression) != nil {
            return .router
        }
        if profile.isNetworkDevice { return .switchDevice }
        if haystack.contains("proxmox") || haystack.range(of: #"\bpve\b"#, options: .regularExpression) != nil { return .proxmox }
        if haystack.contains("ubuntu") { return .ubuntu }
        if haystack.contains("debian") { return .debian }
        if haystack.contains("archlinux") || haystack.range(of: #"\barch\b"#, options: .regularExpression) != nil { return .arch }
        if haystack.contains("manjaro") { return .manjaro }
        if haystack.contains("mint") { return .linuxMint }
        if haystack.contains("kali") { return .kali }
        if haystack.contains("redhat") || haystack.contains("rhel") { return .redHat }
        if haystack.contains("centos") { return .centos }
        if haystack.contains("rocky") { return .rocky }
        if haystack.contains("almalinux") || haystack.contains("alma") { return .alma }
        if haystack.contains("opensuse") || haystack.contains("suse") || haystack.contains("sles") { return .openSUSE }
        if haystack.contains("fedora") { return .fedora }
        if haystack.contains("alpine") { return .alpine }
        if haystack.contains("gentoo") { return .gentoo }
        if haystack.contains("nixos") || haystack.range(of: #"\bnix\b"#, options: .regularExpression) != nil { return .nixos }
        if haystack.contains("pop!_os") || haystack.contains("popos") { return .popOS }
        if haystack.contains("elementary") { return .elementary }
        if haystack.contains("oracle") { return .oracle }
        if haystack.contains("amazon linux") || haystack.contains("amzn") || haystack.contains("ec2") { return .amazonLinux }
        if haystack.contains("freebsd") || haystack.contains("openbsd") || haystack.contains("bsd") { return .freebsd }
        if haystack.contains("windows") || haystack.contains("win10") || haystack.contains("win11") || haystack.contains("winsrv") { return .windows }
        if haystack.contains("macos") || haystack.contains("macbook") || haystack.contains("imac") || haystack.contains("darwin") { return .macos }
        if haystack.contains("synology") || haystack.contains("truenas") || haystack.contains("qnap") || haystack.contains("storage") || haystack.range(of: #"\bnas\b"#, options: .regularExpression) != nil {
            return .nas
        }
        if haystack.contains("postgres") || haystack.contains("mysql") || haystack.contains("mariadb") || haystack.contains("redis") || haystack.contains("mongo") || haystack.range(of: #"\bdb\b|\bsql\b"#, options: .regularExpression) != nil {
            return .database
        }
        if haystack.contains("docker") || haystack.contains("k8s") || haystack.contains("kube") || haystack.contains("podman") || haystack.contains("container") {
            return .docker
        }
        if haystack.contains("raspberry") || haystack.contains("raspi") || haystack.contains("rpi") {
            return .raspberryPi
        }
        if haystack.contains("wasabi") || haystack.contains("cloudflare") || haystack.contains("minio") || haystack.contains("aws") || haystack.contains("gcp") || haystack.contains("azure") {
            return .cloud
        }
        if haystack.contains("linux") || profile.protocolType == .ssh {
            return .linux
        }
        return .server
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
    public var jumpHost: String
    public var sshTunnels: [SSHTunnelRule]
    public var isNetworkDevice: Bool
    public var isWindowsHost: Bool
    public var allowLegacySSH: Bool
    public var deviceIcon: HostDeviceIcon
    public var customIconPath: String?
    public var macAddress: String
    public var lastConnectedAt: Date?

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
        passwordSource: PasswordManagerReference? = nil,
        jumpHost: String = "",
        sshTunnels: [SSHTunnelRule] = [],
        isNetworkDevice: Bool = false,
        isWindowsHost: Bool = false,
        allowLegacySSH: Bool = false,
        deviceIcon: HostDeviceIcon = .auto,
        customIconPath: String? = nil,
        macAddress: String = "",
        lastConnectedAt: Date? = nil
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
        self.jumpHost = jumpHost
        self.sshTunnels = sshTunnels
        self.isNetworkDevice = isNetworkDevice
        self.isWindowsHost = isWindowsHost
        self.allowLegacySSH = allowLegacySSH
        self.deviceIcon = deviceIcon
        self.customIconPath = customIconPath
        self.macAddress = macAddress
        self.lastConnectedAt = lastConnectedAt
    }

    // Backward-compatible decoder so existing profiles.json without newer fields still load cleanly
    private enum CodingKeys: String, CodingKey {
        case id, name, group, protocolType, host, port, username, authMethod
        case initialRemotePath, initialLocalPath, ftpTLSMode, useHTTPS, allowInsecureCerts, favoriteRemotePaths, passwordSource, jumpHost, sshTunnels, isNetworkDevice, isWindowsHost, allowLegacySSH, deviceIcon, customIconPath, macAddress, lastConnectedAt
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
        self.jumpHost = try c.decodeIfPresent(String.self, forKey: .jumpHost) ?? ""
        self.sshTunnels = try c.decodeIfPresent([SSHTunnelRule].self, forKey: .sshTunnels) ?? []
        self.isNetworkDevice = try c.decodeIfPresent(Bool.self, forKey: .isNetworkDevice) ?? false
        self.isWindowsHost = try c.decodeIfPresent(Bool.self, forKey: .isWindowsHost) ?? false
        self.allowLegacySSH = try c.decodeIfPresent(Bool.self, forKey: .allowLegacySSH) ?? false
        self.deviceIcon = try c.decodeIfPresent(HostDeviceIcon.self, forKey: .deviceIcon) ?? .auto
        self.customIconPath = try c.decodeIfPresent(String.self, forKey: .customIconPath)
        self.macAddress = try c.decodeIfPresent(String.self, forKey: .macAddress) ?? ""
        self.lastConnectedAt = try c.decodeIfPresent(Date.self, forKey: .lastConnectedAt)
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

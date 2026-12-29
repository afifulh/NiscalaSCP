import Foundation

public enum ImportSource: String, CaseIterable, Identifiable, Sendable {
    case termius
    case sshConfig
    case winscp
    case filezilla
    case cyberduck
    case tabby
    case transmit
    case csv
    case niscalaJSON

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .termius: return "Termius"
        case .sshConfig: return "SSH Config"
        case .winscp: return "WinSCP"
        case .filezilla: return "FileZilla"
        case .cyberduck: return "Cyberduck"
        case .tabby: return "Tabby"
        case .transmit: return "Transmit"
        case .csv: return "CSV"
        case .niscalaJSON: return "NiscalaSCP JSON"
        }
    }

    public var iconName: String {
        switch self {
        case .termius: return "terminal"
        case .sshConfig: return "doc.text"
        case .winscp: return "arrow.left.arrow.right.square"
        case .filezilla: return "externaldrive.connected.to.line.below"
        case .cyberduck: return "bookmark"
        case .tabby: return "rectangle.connected.to.line.below"
        case .transmit: return "arrow.up.arrow.down.square"
        case .csv: return "tablecells"
        case .niscalaJSON: return "curlybraces"
        }
    }
}

public struct ImportedSession: Identifiable, Sendable {
    public let id: UUID
    public var profile: ConnectionProfile
    public var secret: String?
    public let source: ImportSource
    /// The host logs in with an SSH key that the source app keeps to itself, so the user must pick a key file.
    public let needsKeyFile: Bool

    public init(
        id: UUID = UUID(),
        profile: ConnectionProfile,
        secret: String? = nil,
        source: ImportSource,
        needsKeyFile: Bool = false
    ) {
        self.id = id
        self.profile = profile
        self.secret = secret
        self.source = source
        self.needsKeyFile = needsKeyFile
    }
}

public struct DetectedLocalSource: Identifiable, Sendable {
    public let id: String
    public let source: ImportSource
    public let title: String
    public let subtitle: String
    public let url: URL

    public init(source: ImportSource, title: String, subtitle: String, url: URL) {
        self.id = "\(source.rawValue)::\(url.path)"
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.url = url
    }
}

public enum DetectedToolStatus: String, Sendable {
    case readyToImport
    case exportFound
    case permissionNeeded
    case guidedExportNeeded
}

public struct ScannedToolEntry: Identifiable, Sendable {
    public let id: String
    public let source: ImportSource
    public let name: String
    public let status: DetectedToolStatus
    public let detail: String
    public let url: URL?
    public let estimatedCount: Int?
    public let appURL: URL?
    public let cliPath: String?
    public let exportHint: String?

    public init(
        id: String,
        source: ImportSource,
        name: String,
        status: DetectedToolStatus,
        detail: String,
        url: URL? = nil,
        estimatedCount: Int? = nil,
        appURL: URL? = nil,
        cliPath: String? = nil,
        exportHint: String? = nil
    ) {
        self.id = id
        self.source = source
        self.name = name
        self.status = status
        self.detail = detail
        self.url = url
        self.estimatedCount = estimatedCount
        self.appURL = appURL
        self.cliPath = cliPath
        self.exportHint = exportHint
    }

    public var isDirectlyImportable: Bool {
        url != nil && (status == .readyToImport || status == .exportFound)
    }
}

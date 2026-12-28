import Foundation

public enum ImportSource: String, CaseIterable, Identifiable, Sendable {
    case termius
    case sshConfig
    case winscp
    case filezilla
    case cyberduck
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

    public init(
        id: UUID = UUID(),
        profile: ConnectionProfile,
        secret: String? = nil,
        source: ImportSource
    ) {
        self.id = id
        self.profile = profile
        self.secret = secret
        self.source = source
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

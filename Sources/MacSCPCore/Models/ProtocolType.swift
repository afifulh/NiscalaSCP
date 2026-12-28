import Foundation

public enum ProtocolType: String, Codable, CaseIterable, Identifiable, Sendable {
    case sftp
    case scp
    case ssh
    case ftp
    case ftps
    case webdav
    case s3
    case tftp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sftp: return "SFTP"
        case .scp: return "SCP"
        case .ssh: return "SSH Terminal"
        case .ftp: return "FTP"
        case .ftps: return "FTPS"
        case .webdav: return "WebDAV"
        case .s3: return "Amazon S3"
        case .tftp: return "TFTP"
        }
    }

    public var defaultPort: Int {
        switch self {
        case .sftp, .scp, .ssh: return 22
        case .ftp: return 21
        case .ftps: return 990
        case .webdav: return 443
        case .s3: return 443
        case .tftp: return 69
        }
    }

    public var badgeColorName: String {
        switch self {
        case .sftp: return "green"
        case .scp: return "teal"
        case .ssh: return "indigo"
        case .ftp: return "orange"
        case .ftps: return "blue"
        case .webdav: return "purple"
        case .s3: return "yellow"
        case .tftp: return "cyan"
        }
    }
}

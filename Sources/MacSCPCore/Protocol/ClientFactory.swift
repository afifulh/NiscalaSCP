import Foundation

public enum ClientFactory {
    public static func makeClient(
        profile: ConnectionProfile,
        credentials: ConnectionCredentials
    ) -> any RemoteFileSystem {
        switch profile.protocolType {
        case .sftp:
            return SFTPClient(profile: profile, credentials: credentials)
        case .scp:
            return SCPClient(profile: profile, credentials: credentials)
        case .ssh:
            return SSHOnlyClient(profile: profile)
        case .ftp, .ftps:
            return FTPClient(profile: profile, credentials: credentials)
        case .webdav:
            return WebDAVClient(profile: profile, credentials: credentials)
        case .s3:
            return S3Client(profile: profile, credentials: credentials)
        case .tftp:
            return TFTPClient(profile: profile)
        }
    }
}

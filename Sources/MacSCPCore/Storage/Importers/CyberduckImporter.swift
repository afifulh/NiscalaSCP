import Foundation

/// Parses Cyberduck `.duck` XML property-list bookmarks (single file or Bookmarks directory).
public enum CyberduckImporter {

    public static func parseBookmark(data: Data) -> ImportedSession? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }

        let rawProto = (plist["Protocol"] as? String ?? "sftp").lowercased()
        let host = (plist["Hostname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return nil }

        let protocolType: ProtocolType
        var ftpTLS: FTPTLSMode = .none
        var useHTTPS = true
        switch rawProto {
        case "sftp":
            protocolType = .sftp
        case "ftp":
            protocolType = .ftp
            ftpTLS = .none
        case "ftps", "ftpes":
            protocolType = .ftp
            ftpTLS = .explicit
        case "dav":
            protocolType = .webdav
            useHTTPS = false
        case "davs":
            protocolType = .webdav
            useHTTPS = true
        case "s3":
            protocolType = .s3
        default:
            protocolType = .sftp
        }

        let port: Int
        if let portStr = plist["Port"] as? String, let parsed = Int(portStr) {
            port = parsed
        } else if let portInt = plist["Port"] as? Int {
            port = portInt
        } else {
            port = protocolType.defaultPort
        }

        let nickname = (plist["Nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let username = (plist["Username"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let remotePath = (plist["Path"] as? String ?? "/").trimmingCharacters(in: .whitespacesAndNewlines)
        let privateKey = (plist["Private Key File"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let labels = plist["Labels"] as? [String] ?? []
        let group = labels.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? "Cyberduck"

        let auth: AuthMethod
        if protocolType == .s3 {
            let bucket = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            auth = .awsCredentials(accessKeyId: username, region: "us-east-1", bucket: bucket, endpoint: host)
        } else if !privateKey.isEmpty {
            auth = .privateKey(path: privateKey)
        } else {
            auth = .password
        }

        let profile = ConnectionProfile(
            name: nickname.isEmpty ? host : nickname,
            group: group,
            protocolType: protocolType,
            host: host,
            port: port,
            username: username,
            authMethod: auth,
            initialRemotePath: remotePath.isEmpty ? "/" : remotePath,
            ftpTLSMode: ftpTLS,
            useHTTPS: useHTTPS
        )
        return ImportedSession(profile: profile, secret: nil, source: .cyberduck)
    }

    public static func parseDirectory(at directoryURL: URL) -> [ImportedSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [ImportedSession] = []
        for file in files where file.pathExtension.lowercased() == "duck" {
            if let data = try? Data(contentsOf: file),
               let session = parseBookmark(data: data) {
                results.append(session)
            }
        }
        return results
    }
}

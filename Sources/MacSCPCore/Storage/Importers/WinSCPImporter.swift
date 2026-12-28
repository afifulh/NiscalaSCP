import Foundation

/// Parses WinSCP configuration backups (`WinSCP.ini`) into NiscalaSCP sessions.
public enum WinSCPImporter {

    public static func parse(contents: String) -> [ImportedSession] {
        var results: [ImportedSession] = []
        var currentSection: String?
        var values: [String: String] = [:]

        func flushSection() {
            guard let section = currentSection,
                  section.hasPrefix("Sessions\\") else {
                currentSection = nil
                values = [:]
                return
            }

            let rawPath = String(section.dropFirst("Sessions\\".count))
            // Skip WinSCP's built-in DefaultSettings template
            if rawPath.lowercased() == "default%20settings" || rawPath.lowercased() == "default settings" {
                currentSection = nil
                values = [:]
                return
            }

            guard let host = values["hostname"], !host.isEmpty else {
                currentSection = nil
                values = [:]
                return
            }

            let decodedPath = rawPath.removingPercentEncoding ?? rawPath
            let pathParts = decodedPath.split(separator: "/").map(String.init)
            let sessionName: String
            let groupName: String
            if pathParts.count >= 2 {
                sessionName = pathParts.last ?? decodedPath
                groupName = pathParts.dropLast().joined(separator: "/")
            } else {
                sessionName = decodedPath
                groupName = "WinSCP"
            }

            let fsProtocol = Int(values["fsprotocol"] ?? "5") ?? 5
            let protocolType: ProtocolType
            switch fsProtocol {
            case 0: protocolType = .scp
            case 5: protocolType = .sftp
            case 6: protocolType = .ftp
            case 7: protocolType = .webdav
            case 8: protocolType = .s3
            default: protocolType = .sftp
            }

            let port = Int(values["portnumber"] ?? "") ?? protocolType.defaultPort
            let username = (values["username"] ?? "").removingPercentEncoding ?? (values["username"] ?? "")
            let keyFile = (values["publickeyfile"] ?? "").removingPercentEncoding ?? (values["publickeyfile"] ?? "")
            let remoteDir = (values["remotedirectory"] ?? "/").removingPercentEncoding ?? "/"
            let localDir = (values["localdirectory"] ?? "").removingPercentEncoding ?? ""

            let ftpTLS: FTPTLSMode
            switch Int(values["ftps"] ?? "0") ?? 0 {
            case 1: ftpTLS = .implicit
            case 2, 3: ftpTLS = .explicit
            default: ftpTLS = .none
            }

            let auth: AuthMethod
            if protocolType == .s3 {
                auth = .awsCredentials(accessKeyId: username, region: "us-east-1", bucket: "", endpoint: host)
            } else if !keyFile.isEmpty {
                auth = .privateKey(path: keyFile)
            } else {
                auth = .password
            }

            let profile = ConnectionProfile(
                name: sessionName,
                group: groupName,
                protocolType: protocolType,
                host: host,
                port: port,
                username: username,
                authMethod: auth,
                initialRemotePath: remoteDir.isEmpty ? "/" : remoteDir,
                initialLocalPath: localDir.isEmpty ? NSHomeDirectory() : localDir,
                ftpTLSMode: ftpTLS,
                useHTTPS: (values["ftps"] ?? "0") != "0" || port == 443
            )
            results.append(ImportedSession(profile: profile, secret: nil, source: .winscp))

            currentSection = nil
            values = [:]
        }

        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix(";") || line.hasPrefix("#") { continue }

            if line.hasPrefix("[") && line.hasSuffix("]") {
                flushSection()
                currentSection = String(line.dropFirst().dropLast())
                continue
            }

            if currentSection != nil, let eqIdx = line.firstIndex(of: "=") {
                let key = line[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let val = line[line.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
                values[key] = val
            }
        }
        flushSection()
        return results
    }
}

import Foundation

public enum SSHConfigImporter {
    /// Parses an OpenSSH config file (e.g. `~/.ssh/config`) into SFTP ConnectionProfile entries.
    public static func parse(contents: String) -> [ConnectionProfile] {
        var results: [ConnectionProfile] = []

        var currentAliases: [String] = []
        var hostName: String?
        var port: Int?
        var user: String?
        var identityFile: String?

        func flushCurrent() {
            for alias in currentAliases {
                // Skip wildcard patterns like `Host *` or `Host *.example.com`
                if alias.contains("*") || alias.contains("?") || alias.hasPrefix("!") {
                    continue
                }
                let resolvedHost = hostName ?? alias
                let auth: AuthMethod
                if let key = identityFile, !key.isEmpty {
                    auth = .privateKey(path: key)
                } else {
                    auth = .sshAgent
                }
                results.append(ConnectionProfile(
                    name: alias,
                    group: "SSH Config",
                    protocolType: .sftp,
                    host: resolvedHost,
                    port: port ?? 22,
                    username: user ?? NSUserName(),
                    authMethod: auth,
                    initialRemotePath: "/"
                ))
            }
            currentAliases = []
            hostName = nil
            port = nil
            user = nil
            identityFile = nil
        }

        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            // Split key and value by whitespace or `=`
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true) { ch in
                ch == " " || ch == "\t" || ch == "="
            }
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))

            switch key {
            case "host":
                flushCurrent()
                currentAliases = value.split(whereSeparator: \.isWhitespace).map(String.init)
            case "hostname":
                hostName = value
            case "port":
                if let p = Int(value) { port = p }
            case "user":
                user = value
            case "identityfile":
                if identityFile == nil {
                    identityFile = value
                }
            default:
                break
            }
        }
        flushCurrent()
        return results
    }

    public static func loadDefaultSSHConfig() -> [ConnectionProfile] {
        let path = NSString(string: "~/.ssh/config").expandingTildeInPath
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            return []
        }
        return parse(contents: contents)
    }
}

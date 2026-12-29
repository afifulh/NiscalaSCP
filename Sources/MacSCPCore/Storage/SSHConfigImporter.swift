import Foundation

public enum SSHConfigImporter {
    /// Parses an OpenSSH config file (e.g. `~/.ssh/config` or Termius SSH Config export) into SFTP ConnectionProfile entries.
    public static func parse(contents: String, defaultGroup: String = "SSH Config") -> [ConnectionProfile] {
        var results: [ConnectionProfile] = []

        var currentAliases: [String] = []
        var hostName: String?
        var port: Int?
        var user: String?
        var identityFile: String?
        var activeGroup: String = defaultGroup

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
                    group: activeGroup,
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
            if line.isEmpty { continue }

            // Recognize `# Group: <name>` annotations (used by Termius exports & NiscalaSCP exports)
            if line.hasPrefix("#") {
                let comment = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if comment.lowercased().hasPrefix("group:") {
                    let parsedGroup = comment.dropFirst("group:".count).trimmingCharacters(in: .whitespaces)
                    if !parsedGroup.isEmpty {
                        // Finish the previous host first, or it would be saved under this new group.
                        flushCurrent()
                        activeGroup = parsedGroup
                    }
                }
                continue
            }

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

    public static func load(from url: URL, defaultGroup: String = "SSH Config") throws -> [ConnectionProfile] {
        let contents = try String(contentsOf: url, encoding: .utf8)
        var profiles = parse(contents: contents, defaultGroup: defaultGroup)

        // Follow 1-level `Include` directives relative to ~/.ssh or parent dir
        let baseDir = url.deletingLastPathComponent()
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true) { $0 == " " || $0 == "\t" }
            guard parts.count == 2, parts[0].lowercased() == "include" else { continue }
            let pattern = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
            let expanded = NSString(string: pattern).expandingTildeInPath
            let targetURL = expanded.hasPrefix("/")
                ? URL(fileURLWithPath: expanded)
                : baseDir.appendingPathComponent(expanded)
            if let subContents = try? String(contentsOf: targetURL, encoding: .utf8) {
                profiles.append(contentsOf: parse(contents: subContents, defaultGroup: defaultGroup))
            }
        }
        return profiles
    }

    public static func loadDefaultSSHConfig() -> [ConnectionProfile] {
        let path = NSString(string: "~/.ssh/config").expandingTildeInPath
        let url = URL(fileURLWithPath: path)
        return (try? load(from: url, defaultGroup: "SSH Config")) ?? []
    }

    /// Exports SSH-compatible profiles (SFTP & SCP) to an OpenSSH `config` string with `# Group:` comments.
    public static func export(profiles: [ConnectionProfile]) -> String {
        let sshProfiles = profiles.filter { $0.protocolType == .sftp || $0.protocolType == .scp }
        var lines: [String] = [
            "# Generated by NiscalaSCP",
            ""
        ]

        let grouped = Dictionary(grouping: sshProfiles, by: \.normalizedGroup)
        let sortedGroups = grouped.keys.sorted { lhs, rhs in
            if lhs == "Ungrouped" { return false }
            if rhs == "Ungrouped" { return true }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }

        for group in sortedGroups {
            if group != "Ungrouped" {
                lines.append("# Group: \(group)")
            }
            for p in (grouped[group] ?? []).sorted(by: { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }) {
                let rawAlias = p.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? p.host : p.name
                let safeAlias = rawAlias
                    .replacingOccurrences(of: " ", with: "-")
                    .replacingOccurrences(of: "\t", with: "-")
                lines.append("Host \(safeAlias)")
                lines.append("    HostName \(p.host)")
                if p.port != 22 {
                    lines.append("    Port \(p.port)")
                }
                if !p.username.isEmpty {
                    lines.append("    User \(p.username)")
                }
                if case .privateKey(let keyPath) = p.authMethod, !keyPath.isEmpty {
                    lines.append("    IdentityFile \(keyPath)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }
}

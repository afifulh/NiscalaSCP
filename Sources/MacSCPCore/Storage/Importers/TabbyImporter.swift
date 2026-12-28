import Foundation

/// Lightweight zero-dependency YAML parser for Tabby `config.yaml` SSH profiles.
public enum TabbyImporter {

    public static func parse(contents: String) -> [ImportedSession] {
        var results: [ImportedSession] = []
        var inProfiles = false
        var profilesIndent = 0
        var inOptions = false
        var optionsIndent = 0

        var currentName = ""
        var currentType = ""
        var currentGroup = ""
        var currentHost = ""
        var currentPort = 22
        var currentUser = ""
        var currentKey = ""

        func flushCurrent() {
            guard currentType.lowercased() == "ssh",
                  !currentHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                currentName = ""
                currentType = ""
                currentGroup = ""
                currentHost = ""
                currentPort = 22
                currentUser = ""
                currentKey = ""
                return
            }
            let auth: AuthMethod = currentKey.isEmpty ? .sshAgent : .privateKey(path: currentKey)
            let profile = ConnectionProfile(
                name: currentName.isEmpty ? currentHost : currentName,
                group: currentGroup.isEmpty ? "Tabby" : currentGroup,
                protocolType: .sftp,
                host: currentHost,
                port: currentPort,
                username: currentUser,
                authMethod: auth
            )
            results.append(ImportedSession(profile: profile, secret: nil, source: .tabby))
            currentName = ""
            currentType = ""
            currentGroup = ""
            currentHost = ""
            currentPort = 22
            currentUser = ""
            currentKey = ""
        }

        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            let indent = line.prefix(while: { $0 == " " }).count

            if !inProfiles {
                if trimmed == "profiles:" {
                    inProfiles = true
                    profilesIndent = indent
                }
                continue
            }

            // Left the `profiles:` block
            if indent <= profilesIndent && !trimmed.hasPrefix("-") {
                flushCurrent()
                inProfiles = false
                continue
            }

            // New profile list item
            if trimmed.hasPrefix("- ") {
                flushCurrent()
                inOptions = false
                let afterDash = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if let (k, v) = parseKeyValue(afterDash) {
                    applyTopField(k, v, name: &currentName, type: &currentType, group: &currentGroup)
                }
                continue
            }

            if trimmed == "options:" {
                inOptions = true
                optionsIndent = indent
                continue
            }

            if inOptions && indent <= optionsIndent {
                inOptions = false
            }

            guard let (key, val) = parseKeyValue(trimmed) else {
                // Handle `- ~/.ssh/id_ed25519` inside `privateKeys:`
                if inOptions && trimmed.hasPrefix("- ") && currentKey.isEmpty {
                    let candidate = unquote(String(trimmed.dropFirst(2)))
                    if candidate.contains("id_") || candidate.contains(".pem") || candidate.hasPrefix("~") || candidate.hasPrefix("/") {
                        currentKey = candidate
                    }
                }
                continue
            }

            if inOptions {
                switch key {
                case "host": currentHost = val
                case "port": if let p = Int(val) { currentPort = p }
                case "user": currentUser = val
                default: break
                }
            } else {
                applyTopField(key, val, name: &currentName, type: &currentType, group: &currentGroup)
            }
        }
        flushCurrent()
        return results
    }

    private static func applyTopField(_ key: String, _ val: String, name: inout String, type: inout String, group: inout String) {
        switch key {
        case "name": name = val
        case "type": type = val
        case "group": group = val
        default: break
        }
    }

    private static func parseKeyValue(_ line: String) -> (String, String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        let rawVal = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, unquote(rawVal))
    }

    private static func unquote(_ s: String) -> String {
        var trimmed = s.trimmingCharacters(in: .whitespaces)
        if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) || (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) {
            if trimmed.count >= 2 {
                trimmed = String(trimmed.dropFirst().dropLast())
            }
        }
        return trimmed
    }
}

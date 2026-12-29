import Foundation

/// Parses Termius CSV / Generic CSV and Termius JSON / NiscalaSCP JSON backups.
public enum TermiusAndCSVImporter {

    // MARK: - CSV Parsing (RFC 4180)

    public static func parseCSV(contents: String, defaultSource: ImportSource = .csv) -> [ImportedSession] {
        let rows = parseCSVRows(contents)
        guard rows.count >= 2 else { return [] }

        let headers = rows[0].map { normalizeHeader($0) }
        let isTermius = headers.contains("label") && (headers.contains("groups") || headers.contains("tags") || headers.contains("address") || headers.contains("hostname") || headers.contains("hostname/ip"))
        let source: ImportSource = isTermius ? .termius : defaultSource

        func col(_ names: [String]) -> Int? {
            for candidate in names {
                if let idx = headers.firstIndex(of: candidate) {
                    return idx
                }
            }
            return nil
        }

        let nameIdx = col(["label", "name", "title", "alias", "session", "session_name"])
        let groupIdx = col(["groups", "group", "folder", "category", "tags"])
        let hostIdx = col(["hostname", "hostname/ip", "host", "address", "ip", "server", "ip_address"])
        let portIdx = col(["port", "port_number"])
        let userIdx = col(["username", "user", "login"])
        let protoIdx = col(["protocol", "type", "scheme"])
        let passIdx = col(["password", "secret", "pass", "passphrase"])
        let keyIdx = col(["identity_file", "private_key", "key", "keyfile", "ssh_key"])
        let pathIdx = col(["remote_path", "remote_dir", "path", "directory", "initial_remote_path"])

        guard let hostIdx else { return [] }

        var results: [ImportedSession] = []
        for row in rows.dropFirst() {
            func value(at idx: Int?) -> String {
                guard let idx, idx < row.count else { return "" }
                return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let host = value(at: hostIdx)
            guard !host.isEmpty else { continue }

            let name = value(at: nameIdx)
            let rawGroup = value(at: groupIdx)
            let group = rawGroup.isEmpty ? (isTermius ? "Termius" : "") : rawGroup
            let rawProto = value(at: protoIdx)
            // Telnet is not supported; importing it as SFTP would create a host that can never connect.
            guard rawProto.lowercased() != "telnet" else { continue }
            let proto = parseProtocol(rawProto)
            let port = Int(value(at: portIdx)) ?? proto.defaultPort
            let username = value(at: userIdx)
            let secret = value(at: passIdx)
            let keyPath = value(at: keyIdx)
            let remotePath = value(at: pathIdx)

            let auth: AuthMethod
            if !keyPath.isEmpty {
                auth = .privateKey(path: keyPath)
            } else if !secret.isEmpty {
                auth = .password
            } else if proto == .sftp || proto == .scp {
                auth = .sshAgent
            } else {
                auth = .password
            }

            let profile = ConnectionProfile(
                name: name.isEmpty ? host : name,
                group: group,
                protocolType: proto,
                host: host,
                port: port,
                username: username,
                authMethod: auth,
                initialRemotePath: remotePath.isEmpty ? "/" : remotePath
            )
            results.append(ImportedSession(
                profile: profile,
                secret: secret.isEmpty ? nil : secret,
                source: source
            ))
        }
        return results
    }

    // MARK: - JSON Parsing (NiscalaSCP Backup & Termius JSON)

    public static func parseJSON(data: Data) throws -> [ImportedSession] {
        let decoder = JSONDecoder()

        // 1. NiscalaSCP native JSON backup ([ConnectionProfile])
        if let profiles = try? decoder.decode([ConnectionProfile].self, from: data), !profiles.isEmpty {
            return profiles.map {
                var copy = $0
                copy.id = UUID()
                return ImportedSession(profile: copy, secret: nil, source: .niscalaJSON)
            }
        }

        // 2. NiscalaSCP wrapped backup { "profiles": [...] }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rawProfiles = obj["profiles"],
           let subData = try? JSONSerialization.data(withJSONObject: rawProfiles),
           let profiles = try? decoder.decode([ConnectionProfile].self, from: subData), !profiles.isEmpty {
            return profiles.map {
                var copy = $0
                copy.id = UUID()
                return ImportedSession(profile: copy, secret: nil, source: .niscalaJSON)
            }
        }

        // 3. Termius / generic JSON exports (either top-level array or { "hosts": [...], "groups": [...] })
        let json = try JSONSerialization.jsonObject(with: data)
        var groupNameByID: [String: String] = [:]
        var hostObjects: [[String: Any]] = []

        if let dict = json as? [String: Any] {
            if let groups = dict["groups"] as? [[String: Any]] {
                for g in groups {
                    if let gid = g["id"].map({ "\($0)" }),
                       let label = (g["label"] as? String) ?? (g["name"] as? String) {
                        groupNameByID[gid] = label
                    }
                }
            }
            if let hosts = dict["hosts"] as? [[String: Any]] {
                hostObjects = hosts
            } else if let sessions = dict["sessions"] as? [[String: Any]] {
                hostObjects = sessions
            }
        } else if let arr = json as? [[String: Any]] {
            hostObjects = arr
        }

        var results: [ImportedSession] = []
        for item in hostObjects {
            let host = firstString(in: item, keys: ["address", "hostname", "host", "ip"])
            guard !host.isEmpty else { continue }

            let name = firstString(in: item, keys: ["label", "name", "title", "alias"])
            let user = firstString(in: item, keys: ["username", "user", "login"])
            let protoStr = firstString(in: item, keys: ["protocol", "type", "scheme"])
            let proto = parseProtocol(protoStr)
            let port = firstInt(in: item, keys: ["port", "port_number"]) ?? proto.defaultPort
            let secret = firstString(in: item, keys: ["password", "secret"])
            let keyPath = firstString(in: item, keys: ["identity_file", "private_key", "keyfile"])
            let remotePath = firstString(in: item, keys: ["remote_path", "path", "initialRemotePath"])

            var group = firstString(in: item, keys: ["group", "group_name", "folder"])
            if group.isEmpty, let gid = item["group_id"].map({ "\($0)" }), let resolved = groupNameByID[gid] {
                group = resolved
            }
            if group.isEmpty, let groupsArr = item["groups"] as? [String], let first = groupsArr.first {
                group = first
            }
            if group.isEmpty { group = "Termius" }

            let auth: AuthMethod
            if !keyPath.isEmpty {
                auth = .privateKey(path: keyPath)
            } else if !secret.isEmpty {
                auth = .password
            } else if proto == .sftp || proto == .scp {
                auth = .sshAgent
            } else {
                auth = .password
            }

            let profile = ConnectionProfile(
                name: name.isEmpty ? host : name,
                group: group,
                protocolType: proto,
                host: host,
                port: port,
                username: user,
                authMethod: auth,
                initialRemotePath: remotePath.isEmpty ? "/" : remotePath
            )
            results.append(ImportedSession(
                profile: profile,
                secret: secret.isEmpty ? nil : secret,
                source: .termius
            ))
        }
        return results
    }

    // MARK: - Helpers

    private static func normalizeHeader(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
    }

    private static func parseProtocol(_ raw: String) -> ProtocolType {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "scp": return .scp
        case "ftp", "ftps", "ftpes": return .ftp
        case "webdav", "dav", "davs", "http", "https": return .webdav
        case "s3", "aws", "r2": return .s3
        case "tftp": return .tftp
        default: return .sftp
        }
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let str = dict[key] as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    private static func firstInt(in dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let num = dict[key] as? Int { return num }
            if let str = dict[key] as? String, let num = Int(str.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return num
            }
        }
        return nil
    }

    /// RFC-4180 CSV row parser handling quoted fields, escaped quotes (`""`), and commas inside quotes.
    static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        // Swift treats "\r\n" as a single Character, so normalize line endings first.
        // Also drop the UTF-8 BOM that Excel adds, or it becomes part of the first header.
        var normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if normalized.unicodeScalars.first == "\u{FEFF}" {
            normalized.unicodeScalars.removeFirst()
        }
        let chars = Array(normalized)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" && currentField.isEmpty {
                    inQuotes = true
                } else if ch == "," || ch == ";" {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch == "\n" {
                    currentRow.append(currentField)
                    if !currentRow.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                    currentField = ""
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            if !currentRow.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                rows.append(currentRow)
            }
        }
        return rows
    }
}

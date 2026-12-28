import Foundation

/// Central facade for auto-detecting and importing sessions from Termius, WinSCP, FileZilla,
/// Cyberduck, OpenSSH config, CSV, and NiscalaSCP JSON, plus exporting to JSON & SSH Config.
public enum SessionImporter {

    /// Checks standard macOS locations for locally installed SSH/FTP/SFTP client configs.
    public static func autoDetectLocalSources() -> [DetectedLocalSource] {
        var found: [DetectedLocalSource] = []
        let fm = FileManager.default
        let home = NSHomeDirectory()

        let sshPath = "\(home)/.ssh/config"
        if fm.fileExists(atPath: sshPath) {
            found.append(DetectedLocalSource(
                source: .sshConfig,
                title: "OpenSSH Config",
                subtitle: "~/.ssh/config",
                url: URL(fileURLWithPath: sshPath)
            ))
        }

        let filezillaPath = "\(home)/.config/filezilla/sitemanager.xml"
        if fm.fileExists(atPath: filezillaPath) {
            found.append(DetectedLocalSource(
                source: .filezilla,
                title: "FileZilla Site Manager",
                subtitle: "~/.config/filezilla/sitemanager.xml",
                url: URL(fileURLWithPath: filezillaPath)
            ))
        }

        let cyberduckPaths = [
            "\(home)/Library/Group Containers/G69SCX94XU.duck/Library/Application Support/duck/Bookmarks",
            "\(home)/Library/Application Support/Cyberduck/Bookmarks"
        ]
        for dir in cyberduckPaths {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue,
               let items = try? fm.contentsOfDirectory(atPath: dir),
               items.contains(where: { $0.lowercased().hasSuffix(".duck") }) {
                found.append(DetectedLocalSource(
                    source: .cyberduck,
                    title: "Cyberduck Bookmarks",
                    subtitle: "\(items.filter { $0.lowercased().hasSuffix(".duck") }.count) bookmark(s)",
                    url: URL(fileURLWithPath: dir, isDirectory: true)
                ))
                break
            }
        }

        return found
    }

    public static func detectSource(for url: URL, data: Data) -> ImportSource {
        let ext = url.pathExtension.lowercased()
        let filename = url.lastPathComponent.lowercased()

        if ext == "duck" { return .cyberduck }
        if ext == "ini" { return .winscp }
        if ext == "xml" { return .filezilla }
        if ext == "yaml" || ext == "yml" { return .tabby }
        if ext == "csv" {
            if let text = String(data: data, encoding: .utf8) {
                let firstLine = text.split(whereSeparator: \.isNewline).first?.lowercased() ?? ""
                if firstLine.contains("label") && (firstLine.contains("groups") || firstLine.contains("address") || firstLine.contains("hostname")) {
                    return .termius
                }
            }
            return .csv
        }
        if ext == "json" {
            if let profiles = try? JSONDecoder().decode([ConnectionProfile].self, from: data), !profiles.isEmpty {
                return .niscalaJSON
            }
            return .termius
        }

        // Content-based sniffing for extensionless files (like `config` or `ssh_config`)
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                if trimmed.contains("[Sessions\\") {
                    return .winscp
                }
                if let profiles = try? JSONDecoder().decode([ConnectionProfile].self, from: data), !profiles.isEmpty {
                    return .niscalaJSON
                }
                return .termius
            }
            if trimmed.contains("<FileZilla3") || trimmed.contains("<Servers>") {
                return .filezilla
            }
            if trimmed.contains("<plist") && trimmed.contains("<key>Protocol</key>") {
                return .cyberduck
            }
            if trimmed.contains("[Sessions\\") {
                return .winscp
            }
            if filename.contains("termius") {
                return .termius
            }
        }

        return .sshConfig
    }

    public static func importFromURL(_ url: URL, hint: ImportSource? = nil) throws -> [ImportedSession] {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return CyberduckImporter.parseDirectory(at: url)
        }

        let data = try Data(contentsOf: url)
        let source = hint ?? detectSource(for: url, data: data)

        switch source {
        case .cyberduck:
            if let session = CyberduckImporter.parseBookmark(data: data) {
                return [session]
            }
            return []

        case .filezilla:
            return FileZillaImporter.parse(data: data)

        case .tabby:
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return []
            }
            return TabbyImporter.parse(contents: text)

        case .transmit:
            return FileZillaImporter.parse(data: data)

        case .winscp:
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return []
            }
            return WinSCPImporter.parse(contents: text)

        case .csv:
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return []
            }
            return TermiusAndCSVImporter.parseCSV(contents: text, defaultSource: .csv)

        case .niscalaJSON:
            return try TermiusAndCSVImporter.parseJSON(data: data)

        case .termius:
            let ext = url.pathExtension.lowercased()
            if ext == "json" {
                return try TermiusAndCSVImporter.parseJSON(data: data)
            }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return []
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                return try TermiusAndCSVImporter.parseJSON(data: data)
            }
            if ext == "csv" || (trimmed.split(whereSeparator: \.isNewline).first?.contains(",") ?? false) {
                let csvParsed = TermiusAndCSVImporter.parseCSV(contents: text, defaultSource: .termius)
                if !csvParsed.isEmpty { return csvParsed }
            }
            let sshParsed = try SSHConfigImporter.load(from: url, defaultGroup: "Termius")
            return sshParsed.map { ImportedSession(profile: $0, secret: nil, source: .termius) }

        case .sshConfig:
            let sshParsed = try SSHConfigImporter.load(from: url, defaultGroup: "SSH Config")
            return sshParsed.map { ImportedSession(profile: $0, secret: nil, source: .sshConfig) }
        }
    }

    /// Exports all profiles as pretty-printed JSON (secrets are intentionally excluded).
    public static func exportProfilesToJSON(_ profiles: [ConnectionProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(profiles)
    }

    /// Exports SFTP & SCP profiles to an OpenSSH `config` file string.
    public static func exportProfilesToSSHConfig(_ profiles: [ConnectionProfile]) -> String {
        SSHConfigImporter.export(profiles: profiles)
    }
}

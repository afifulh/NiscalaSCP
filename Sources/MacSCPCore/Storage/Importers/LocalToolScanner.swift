import Foundation

/// Scans macOS for installed SSH/SFTP/FTP clients, local config files, and exported session files
/// in Downloads/Desktop/Documents, and merges directly importable sessions with deduplication.
public enum LocalToolScanner {

    public static func scan() -> [ScannedToolEntry] {
        var entries: [ScannedToolEntry] = []
        let fm = FileManager.default
        let home = NSHomeDirectory()

        // 1. OpenSSH Config (~/.ssh/config)
        let sshPath = "\(home)/.ssh/config"
        if fm.fileExists(atPath: sshPath) {
            let url = URL(fileURLWithPath: sshPath)
            let count = (try? SSHConfigImporter.load(from: url).count) ?? 0
            entries.append(ScannedToolEntry(
                id: "openssh::\(sshPath)",
                source: .sshConfig,
                name: "OpenSSH Config",
                status: .readyToImport,
                detail: count > 0 ? "\(count) host(s) in ~/.ssh/config" : "~/.ssh/config",
                url: url,
                estimatedCount: count > 0 ? count : nil
            ))
        }

        // 2. Cyberduck Bookmarks
        let cyberduckPaths = [
            "\(home)/Library/Group Containers/G69SCX94XU.duck/Library/Application Support/duck/Bookmarks",
            "\(home)/Library/Application Support/Cyberduck/Bookmarks"
        ]
        for dir in cyberduckPaths {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue,
               let items = try? fm.contentsOfDirectory(atPath: dir) {
                let duckCount = items.filter { $0.lowercased().hasSuffix(".duck") }.count
                if duckCount > 0 {
                    entries.append(ScannedToolEntry(
                        id: "cyberduck::\(dir)",
                        source: .cyberduck,
                        name: "Cyberduck Bookmarks",
                        status: .readyToImport,
                        detail: "\(duckCount) bookmark(s) found",
                        url: URL(fileURLWithPath: dir, isDirectory: true),
                        estimatedCount: duckCount
                    ))
                    break
                }
            }
        }

        // 3. FileZilla Site Manager
        let filezillaPaths = [
            "\(home)/.config/filezilla/sitemanager.xml",
            "\(home)/.filezilla/sitemanager.xml"
        ]
        for path in filezillaPaths where fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            let count = (try? Data(contentsOf: url)).map { FileZillaImporter.parse(data: $0).count } ?? 0
            entries.append(ScannedToolEntry(
                id: "filezilla::\(path)",
                source: .filezilla,
                name: "FileZilla Site Manager",
                status: .readyToImport,
                detail: count > 0 ? "\(count) site(s) in sitemanager.xml" : path,
                url: url,
                estimatedCount: count > 0 ? count : nil
            ))
            break
        }

        // 4. Tabby (config.yaml)
        let tabbyPaths = [
            "\(home)/Library/Application Support/tabby/config.yaml",
            "\(home)/.config/tabby/config.yaml"
        ]
        for path in tabbyPaths where fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            let count = (try? String(contentsOf: url, encoding: .utf8)).map { TabbyImporter.parse(contents: $0).count } ?? 0
            if count > 0 {
                entries.append(ScannedToolEntry(
                    id: "tabby::\(path)",
                    source: .tabby,
                    name: "Tabby SSH Profiles",
                    status: .readyToImport,
                    detail: "\(count) SSH profile(s) in config.yaml",
                    url: url,
                    estimatedCount: count
                ))
            }
            break
        }

        // 5. Recent Export Files in ~/Downloads, ~/Desktop, ~/Documents
        let exportDirs = [
            "\(home)/Downloads",
            "\(home)/Desktop",
            "\(home)/Documents"
        ]
        var foundTermiusExport = false
        for dir in exportDirs {
            guard let files = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for file in files {
                let lower = file.lowercased()
                let fullPath = "\(dir)/\(file)"
                let url = URL(fileURLWithPath: fullPath)
                let shortDir = dir.replacingOccurrences(of: home, with: "~")

                if lower.hasPrefix("winscp") && lower.hasSuffix(".ini") {
                    let count = (try? String(contentsOf: url, encoding: .utf8)).map { WinSCPImporter.parse(contents: $0).count } ?? 0
                    entries.append(ScannedToolEntry(
                        id: "winscp-export::\(fullPath)",
                        source: .winscp,
                        name: "WinSCP Export",
                        status: .exportFound,
                        detail: count > 0 ? "\(count) session(s) in \(shortDir)/\(file)" : "\(shortDir)/\(file)",
                        url: url,
                        estimatedCount: count > 0 ? count : nil
                    ))
                } else if lower.contains("termius") && (lower.hasSuffix(".csv") || lower.hasSuffix(".json") || lower.contains("config")) {
                    foundTermiusExport = true
                    entries.append(ScannedToolEntry(
                        id: "termius-export::\(fullPath)",
                        source: .termius,
                        name: "Termius Export",
                        status: .exportFound,
                        detail: "\(shortDir)/\(file)",
                        url: url
                    ))
                }
            }
        }

        // 6. Termius Desktop (installed app / E2EE-protected DB + optional CLI)
        let termiusAppPath = "/Applications/Termius.app"
        let termiusSupportPath = "\(home)/Library/Application Support/Termius"
        let termiusCLI = findBinary(named: "termius")
        if fm.fileExists(atPath: termiusAppPath) || fm.fileExists(atPath: termiusSupportPath) || termiusCLI != nil {
            let canReadLocally = TermiusLocalImporter.isAvailable
            let detail: String
            if canReadLocally {
                detail = "Installed — macOS will ask for Keychain access when you import"
            } else if termiusCLI != nil {
                detail = "Installed + CLI found — ready to export"
            } else if foundTermiusExport {
                detail = "Installed (E2EE database) — export file also detected above"
            } else {
                detail = "Installed — open Termius and sign in, then scan again"
            }
            entries.append(ScannedToolEntry(
                id: "termius-app",
                source: .termius,
                name: "Termius",
                status: canReadLocally ? .permissionNeeded : .guidedExportNeeded,
                detail: detail,
                appURL: fm.fileExists(atPath: termiusAppPath) ? URL(fileURLWithPath: termiusAppPath) : nil,
                cliPath: termiusCLI,
                exportHint: "Open Termius and sign in on this Mac, then scan again. You can also choose a CSV, JSON, or SSH config file."
            ))
        }

        // 7. Other installed macOS SSH / SFTP apps (guided detection)
        let guidedApps: [(name: String, path: String, source: ImportSource, hint: String)] = [
            ("Transmit", "/Applications/Transmit.app", .transmit, "Export Favorites from Transmit, then import as XML/CSV."),
            ("ForkLift", "/Applications/ForkLift.app", .sshConfig, "Export favorites or use ~/.ssh/config."),
            ("Royal TSX", "/Applications/Royal TSX.app", .csv, "Export connections to CSV, then import here."),
            ("Core Shell", "/Applications/Core Shell.app", .sshConfig, "Export hosts to OpenSSH config format, then import here.")
        ]
        for app in guidedApps where fm.fileExists(atPath: app.path) {
            entries.append(ScannedToolEntry(
                id: "app::\(app.name)",
                source: app.source,
                name: app.name,
                status: .guidedExportNeeded,
                detail: "Installed — export hosts to import",
                appURL: URL(fileURLWithPath: app.path),
                exportHint: app.hint
            ))
        }

        return entries
    }

    /// Parses every directly importable entry and deduplicates across sources by (protocol, host, port, username).
    public static func importAll(from entries: [ScannedToolEntry]) -> [ImportedSession] {
        var merged: [ImportedSession] = []
        var seenKeys = Set<String>()

        for entry in entries where entry.isDirectlyImportable {
            guard let url = entry.url,
                  let items = try? SessionImporter.importFromURL(url, hint: entry.source) else {
                continue
            }
            for item in items {
                let p = item.profile
                let key = "\(p.protocolType.rawValue)|\(p.host.lowercased())|\(p.port)|\(p.username)"
                if seenKeys.contains(key) { continue }
                seenKeys.insert(key)
                merged.append(item)
            }
        }
        return merged
    }

    /// Runs `termius export-ssh-config` if the Termius CLI is installed on this Mac.
    public static func exportViaTermiusCLI(cliPath: String) throws -> [ImportedSession] {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NiscalaSCP-Termius-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let outFile = tempDir.appendingPathComponent("ssh_config")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: cliPath)
        proc.arguments = ["export-ssh-config", "--output", outFile.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        try proc.run()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0,
              FileManager.default.fileExists(atPath: outFile.path) else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Termius CLI export failed."
            throw MacSCPError.operationFailed(operation: "Termius CLI Export", message: errText)
        }

        let parsed = try SSHConfigImporter.load(from: outFile, defaultGroup: "Termius")
        return parsed.map { ImportedSession(profile: $0, secret: nil, source: .termius) }
    }

    private static func findBinary(named name: String) -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "/usr/bin"]
        for dir in dirs {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }
}

import Foundation

/// Resolves credentials dynamically from external Password Manager CLIs (Bitwarden `rbw`/`bw`,
/// 1Password `op`, KeePassXC `keepassxc-cli`, macOS Keychain `security`, Unix `pass`, or a custom command).
public enum PasswordManagerResolver {

    private static let searchPaths: [String] = {
        let home = NSHomeDirectory()
        var paths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.cargo/bin",
            "\(home)/.local/bin",
            "/Applications/KeePassXC.app/Contents/MacOS",
            "/usr/bin",
            "/bin"
        ]
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":").map(String.init) where !paths.contains(dir) {
                paths.append(dir)
            }
        }
        return paths
    }()

    // MARK: - CLI Discovery

    public static func findBinary(named name: String) -> String? {
        let fm = FileManager.default
        for dir in searchPaths {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func cliStatus(for provider: PasswordManagerProvider) -> PasswordManagerCLIStatus {
        switch provider {
        case .localVault:
            return PasswordManagerCLIStatus(isAvailable: true, binaryName: nil, binaryPath: nil, hint: "Encrypted locally in vault.enc")
        case .bitwarden:
            if let rbw = findBinary(named: "rbw") {
                return PasswordManagerCLIStatus(isAvailable: true, binaryName: "rbw", binaryPath: rbw, hint: "Using rbw (Bitwarden CLI)")
            }
            if let bw = findBinary(named: "bw") {
                return PasswordManagerCLIStatus(isAvailable: true, binaryName: "bw", binaryPath: bw, hint: "Using bw (Official Bitwarden CLI)")
            }
            return PasswordManagerCLIStatus(isAvailable: false, binaryName: nil, binaryPath: nil, hint: provider.installHint)
        case .onePassword:
            if let op = findBinary(named: "op") {
                return PasswordManagerCLIStatus(isAvailable: true, binaryName: "op", binaryPath: op, hint: "Using 1Password CLI (Touch ID supported)")
            }
            return PasswordManagerCLIStatus(isAvailable: false, binaryName: nil, binaryPath: nil, hint: provider.installHint)
        case .keepassXC:
            if let kp = findBinary(named: "keepassxc-cli") {
                return PasswordManagerCLIStatus(isAvailable: true, binaryName: "keepassxc-cli", binaryPath: kp, hint: "Using keepassxc-cli")
            }
            return PasswordManagerCLIStatus(isAvailable: false, binaryName: nil, binaryPath: nil, hint: provider.installHint)
        case .macOSKeychain:
            let sec = "/usr/bin/security"
            return PasswordManagerCLIStatus(isAvailable: FileManager.default.isExecutableFile(atPath: sec), binaryName: "security", binaryPath: sec, hint: provider.installHint)
        case .unixPass:
            if let pass = findBinary(named: "pass") {
                return PasswordManagerCLIStatus(isAvailable: true, binaryName: "pass", binaryPath: pass, hint: "Using pass")
            }
            return PasswordManagerCLIStatus(isAvailable: false, binaryName: nil, binaryPath: nil, hint: provider.installHint)
        case .customCommand:
            return PasswordManagerCLIStatus(isAvailable: true, binaryName: "zsh", binaryPath: "/bin/zsh", hint: provider.installHint)
        }
    }

    // MARK: - Bitwarden Unlock (in-memory BW_SESSION)

    public static func unlockBitwarden(masterPassword: String) throws -> String {
        guard let bw = findBinary(named: "bw") else {
            throw PasswordManagerError.cliNotFound(provider: .bitwarden, hint: PasswordManagerProvider.bitwarden.installHint)
        }
        let res = try runProcess(
            executable: bw,
            arguments: ["unlock", "--raw"],
            stdinText: masterPassword + "\n"
        )
        guard res.exitCode == 0 else {
            let msg = res.stderr.isEmpty ? res.stdout : res.stderr
            throw PasswordManagerError.executionFailed("Bitwarden unlock failed: \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        let token = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw PasswordManagerError.executionFailed("Bitwarden returned an empty session token.")
        }
        return token
    }

    // MARK: - Secret Resolution

    public static func resolve(
        reference ref: PasswordManagerReference,
        bitwardenSession: String? = nil,
        keepassMasterPassword: String? = nil
    ) throws -> String {
        let trimmedRef = ref.reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRef.isEmpty else {
            throw PasswordManagerError.emptyReference(provider: ref.provider)
        }

        switch ref.provider {
        case .localVault:
            return ""

        case .bitwarden:
            return try resolveBitwarden(ref: trimmedRef, fieldName: ref.fieldName, session: bitwardenSession)

        case .onePassword:
            guard let op = findBinary(named: "op") else {
                throw PasswordManagerError.cliNotFound(provider: .onePassword, hint: ref.provider.installHint)
            }
            let target = trimmedRef.hasPrefix("op://") ? trimmedRef : "op://\(trimmedRef)"
            let res = try runProcess(executable: op, arguments: ["read", target])
            guard res.exitCode == 0 else {
                throw PasswordManagerError.executionFailed(cleanError(res, fallback: "1Password lookup failed."))
            }
            return res.stdout.trimmingCharacters(in: .newlines)

        case .keepassXC:
            guard let kp = findBinary(named: "keepassxc-cli") else {
                throw PasswordManagerError.cliNotFound(provider: .keepassXC, hint: ref.provider.installHint)
            }
            let dbPath = (ref.databasePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !dbPath.isEmpty else {
                throw PasswordManagerError.missingDatabasePath
            }
            guard let master = keepassMasterPassword, !master.isEmpty else {
                throw PasswordManagerError.vaultLocked(provider: .keepassXC, databasePath: dbPath)
            }
            let expandedDB = NSString(string: dbPath).expandingTildeInPath
            let attr = (ref.fieldName?.isEmpty == false) ? ref.fieldName! : "Password"
            let res = try runProcess(
                executable: kp,
                arguments: ["show", "-q", "-a", attr, expandedDB, trimmedRef],
                stdinText: master + "\n"
            )
            guard res.exitCode == 0 else {
                let errText = cleanError(res, fallback: "KeePassXC lookup failed.")
                if errText.lowercased().contains("invalid credentials") || errText.lowercased().contains("decrypt") {
                    throw PasswordManagerError.vaultLocked(provider: .keepassXC, databasePath: dbPath)
                }
                throw PasswordManagerError.executionFailed(errText)
            }
            return res.stdout.trimmingCharacters(in: .newlines)

        case .macOSKeychain:
            let sec = "/usr/bin/security"
            // Try internet password first, then generic password by service, then by label
            let attempts: [[String]] = [
                ["find-internet-password", "-s", trimmedRef, "-w"],
                ["find-generic-password", "-s", trimmedRef, "-w"],
                ["find-generic-password", "-l", trimmedRef, "-w"]
            ]
            var lastErr = "Keychain item '\(trimmedRef)' not found."
            for args in attempts {
                let res = try runProcess(executable: sec, arguments: args)
                if res.exitCode == 0 {
                    return res.stdout.trimmingCharacters(in: .newlines)
                }
                let err = cleanError(res, fallback: lastErr)
                if !err.isEmpty { lastErr = err }
            }
            throw PasswordManagerError.executionFailed(lastErr)

        case .unixPass:
            guard let pass = findBinary(named: "pass") else {
                throw PasswordManagerError.cliNotFound(provider: .unixPass, hint: ref.provider.installHint)
            }
            let res = try runProcess(executable: pass, arguments: ["show", trimmedRef])
            guard res.exitCode == 0 else {
                throw PasswordManagerError.executionFailed(cleanError(res, fallback: "pass lookup failed."))
            }
            let firstLine = res.stdout.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return firstLine

        case .customCommand:
            let res = try runProcess(executable: "/bin/zsh", arguments: ["-lc", trimmedRef])
            guard res.exitCode == 0 else {
                throw PasswordManagerError.executionFailed(cleanError(res, fallback: "Custom command exited with code \(res.exitCode)."))
            }
            let firstLine = res.stdout.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func resolveBitwarden(ref: String, fieldName: String?, session: String?) throws -> String {
        if let rbw = findBinary(named: "rbw") {
            var args = ["get", ref]
            if let field = fieldName, !field.isEmpty {
                args = ["get", "--field", field, ref]
            }
            let res = try runProcess(executable: rbw, arguments: args)
            if res.exitCode == 0 {
                return res.stdout.trimmingCharacters(in: .newlines)
            }
            let msg = cleanError(res, fallback: "rbw lookup failed.")
            if msg.lowercased().contains("locked") {
                throw PasswordManagerError.executionFailed("Bitwarden (rbw) is locked. Run `rbw unlock` in Terminal or unlock via pinentry.")
            }
            throw PasswordManagerError.executionFailed(msg)
        }

        guard let bw = findBinary(named: "bw") else {
            throw PasswordManagerError.cliNotFound(provider: .bitwarden, hint: PasswordManagerProvider.bitwarden.installHint)
        }

        let effectiveSession = session ?? ProcessInfo.processInfo.environment["BW_SESSION"]
        guard let effectiveSession, !effectiveSession.isEmpty else {
            throw PasswordManagerError.vaultLocked(provider: .bitwarden, databasePath: nil)
        }

        let res = try runProcess(
            executable: bw,
            arguments: ["get", "password", ref, "--session", effectiveSession]
        )
        if res.exitCode == 0 {
            return res.stdout.trimmingCharacters(in: .newlines)
        }
        let msg = cleanError(res, fallback: "Bitwarden lookup failed.")
        if msg.lowercased().contains("vault is locked") || msg.lowercased().contains("not logged in") {
            throw PasswordManagerError.vaultLocked(provider: .bitwarden, databasePath: nil)
        }
        throw PasswordManagerError.executionFailed(msg)
    }

    // MARK: - Item Search (Bitwarden & 1Password)

    public static func searchItems(
        provider: PasswordManagerProvider,
        query: String,
        bitwardenSession: String? = nil
    ) throws -> [PasswordManagerItemSummary] {
        switch provider {
        case .bitwarden:
            if let rbw = findBinary(named: "rbw") {
                let res = try runProcess(executable: rbw, arguments: ["list", "--fields", "id,name,user"])
                guard res.exitCode == 0 else {
                    throw PasswordManagerError.executionFailed(cleanError(res, fallback: "rbw list failed."))
                }
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return res.stdout.split(whereSeparator: \.isNewline).compactMap { line in
                    let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    guard parts.count >= 2 else { return nil }
                    let id = parts[0]
                    let name = parts[1]
                    let user = parts.count >= 3 ? parts[2] : ""
                    if !q.isEmpty && !name.lowercased().contains(q) && !user.lowercased().contains(q) {
                        return nil
                    }
                    return PasswordManagerItemSummary(id: id, name: name, username: user, subtitle: user)
                }
            }
            guard let bw = findBinary(named: "bw") else {
                throw PasswordManagerError.cliNotFound(provider: .bitwarden, hint: provider.installHint)
            }
            let effectiveSession = bitwardenSession ?? ProcessInfo.processInfo.environment["BW_SESSION"]
            guard let effectiveSession, !effectiveSession.isEmpty else {
                throw PasswordManagerError.vaultLocked(provider: .bitwarden, databasePath: nil)
            }
            var args = ["list", "items", "--session", effectiveSession]
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                args.append(contentsOf: ["--search", q])
            }
            let res = try runProcess(executable: bw, arguments: args)
            guard res.exitCode == 0 else {
                let msg = cleanError(res, fallback: "Bitwarden search failed.")
                if msg.lowercased().contains("locked") {
                    throw PasswordManagerError.vaultLocked(provider: .bitwarden, databasePath: nil)
                }
                throw PasswordManagerError.executionFailed(msg)
            }
            return parseBitwardenItemsJSON(Data(res.stdout.utf8))

        case .onePassword:
            guard let op = findBinary(named: "op") else {
                throw PasswordManagerError.cliNotFound(provider: .onePassword, hint: provider.installHint)
            }
            let res = try runProcess(executable: op, arguments: ["item", "list", "--format", "json"])
            guard res.exitCode == 0 else {
                throw PasswordManagerError.executionFailed(cleanError(res, fallback: "1Password list failed."))
            }
            let all = parseOnePasswordItemsJSON(Data(res.stdout.utf8))
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return all }
            return all.filter { $0.name.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }

        default:
            return []
        }
    }

    // MARK: - JSON Parsers (Internal/Public for Unit Tests)

    public static func parseBitwardenItemsJSON(_ data: Data) -> [PasswordManagerItemSummary] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard let id = item["id"] as? String, let name = item["name"] as? String else { return nil }
            let login = item["login"] as? [String: Any]
            let user = login?["username"] as? String ?? ""
            return PasswordManagerItemSummary(id: id, name: name, username: user, subtitle: user)
        }
    }

    public static func parseOnePasswordItemsJSON(_ data: Data) -> [PasswordManagerItemSummary] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard (item["id"] as? String) != nil, let title = item["title"] as? String else { return nil }
            let vault = (item["vault"] as? [String: Any])?["name"] as? String ?? "Private"
            let ref = "op://\(vault)/\(title)/password"
            return PasswordManagerItemSummary(id: ref, name: title, username: "", subtitle: vault)
        }
    }

    // MARK: - Subprocess Execution

    private struct ProcessOutput {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        stdinText: String? = nil
    ) throws -> ProcessOutput {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPaths.joined(separator: ":")
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        if let stdinText {
            let inPipe = Pipe()
            proc.standardInput = inPipe
            try proc.run()
            if let data = stdinText.data(using: .utf8) {
                inPipe.fileHandleForWriting.write(data)
            }
            try? inPipe.fileHandleForWriting.close()
        } else {
            try proc.run()
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        return ProcessOutput(
            exitCode: proc.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }

    private static func cleanError(_ out: ProcessOutput, fallback: String) -> String {
        let text = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallback : text
    }
}

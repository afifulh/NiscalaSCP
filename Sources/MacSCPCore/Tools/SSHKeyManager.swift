import Foundation

public enum SSHKeyType: String, CaseIterable, Identifiable, Sendable {
    case ed25519 = "ed25519"
    case rsa4096 = "rsa"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ed25519: return "Ed25519 (Recommended)"
        case .rsa4096: return "RSA 4096-bit"
        }
    }
}

public struct SSHKeyEntry: Identifiable, Hashable, Sendable {
    public var id: String { publicKeyPath }
    public let name: String
    public let privateKeyPath: String
    public let publicKeyPath: String
    public let publicKeyContent: String
    public let fingerprint: String
    public let keyTypeSummary: String
}

public enum SSHKeyManagerError: LocalizedError, Equatable, Sendable {
    case invalidKeyName(String)
    case keyAlreadyExists(String)
    case invalidPublicKey
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKeyName(let n):
            return "Invalid key filename '\(n)'. Use letters, numbers, '.', '_', or '-'."
        case .keyAlreadyExists(let path):
            return "Key already exists at \(path). Choose another filename to avoid overwriting."
        case .invalidPublicKey:
            return "Public key format is invalid (expected ssh-ed25519, ssh-rsa, or ecdsa-sha2-*)."
        case .generationFailed(let msg):
            return "Key generation failed: \(msg)"
        }
    }
}

public enum SSHKeyManager {
    public static var defaultSSHDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(".ssh", isDirectory: true)
    }

    public static func validateKeyName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64, !trimmed.hasPrefix("."), !trimmed.contains("..") else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    /// Validates an OpenSSH public key line before copying to a remote `authorized_keys` file.
    public static func validatePublicKey(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("\n"), !trimmed.contains("\r") else { return nil }
        let parts = trimmed.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let allowedPrefixes: Set<String> = [
            "ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384",
            "ecdsa-sha2-nistp521", "sk-ssh-ed25519@openssh.com", "sk-ecdsa-sha2-nistp256@openssh.com"
        ]
        guard allowedPrefixes.contains(String(parts[0])), parts[1].count >= 32 else { return nil }
        return trimmed
    }

    public static func listKeys(in directory: URL = defaultSSHDirectory) -> [SSHKeyEntry] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        let pubFiles = files.filter { $0.pathExtension == "pub" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return pubFiles.compactMap { pubURL in
            guard let content = try? String(contentsOf: pubURL, encoding: .utf8) else { return nil }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let privURL = pubURL.deletingPathExtension()
            let fpInfo = fingerprint(forPublicKeyAt: pubURL.path)
            return SSHKeyEntry(
                name: privURL.lastPathComponent,
                privateKeyPath: privURL.path,
                publicKeyPath: pubURL.path,
                publicKeyContent: trimmed,
                fingerprint: fpInfo.fingerprint,
                keyTypeSummary: fpInfo.summary
            )
        }
    }

    /// Generates an SSH key pair safely via `/usr/bin/ssh-keygen` with 0700 dir and 0600 private key permissions.
    public static func generateKey(
        name: String,
        type: SSHKeyType,
        comment: String,
        passphrase: String = "",
        in directory: URL = defaultSSHDirectory
    ) throws -> SSHKeyEntry {
        guard let safeName = validateKeyName(name) else {
            throw SSHKeyManagerError.invalidKeyName(name)
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }

        let privURL = directory.appendingPathComponent(safeName)
        let pubURL = directory.appendingPathComponent("\(safeName).pub")
        if fm.fileExists(atPath: privURL.path) || fm.fileExists(atPath: pubURL.path) {
            throw SSHKeyManagerError.keyAlreadyExists(privURL.path)
        }

        let safeComment = String(comment.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F })
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var args = ["-t", type.rawValue]
        if type == .rsa4096 {
            args += ["-b", "4096"]
        }
        args += ["-f", privURL.path, "-N", passphrase]
        if !safeComment.isEmpty {
            args += ["-C", safeComment]
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = args
        let errPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errPipe
        try process.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errText = String(data: errData, encoding: .utf8) ?? "ssh-keygen exited with \(process.terminationStatus)"
            throw SSHKeyManagerError.generationFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: privURL.path)
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: pubURL.path)

        let pubContent = (try? String(contentsOf: pubURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fpInfo = fingerprint(forPublicKeyAt: pubURL.path)
        return SSHKeyEntry(
            name: safeName,
            privateKeyPath: privURL.path,
            publicKeyPath: pubURL.path,
            publicKeyContent: pubContent,
            fingerprint: fpInfo.fingerprint,
            keyTypeSummary: fpInfo.summary
        )
    }

    private static func fingerprint(forPublicKeyAt path: String) -> (fingerprint: String, summary: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-lf", path]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do {
            try process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) {
                let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
                if parts.count >= 2 {
                    let bits = String(parts[0])
                    let fp = String(parts[1])
                    let typeToken = parts.last.map(String.init) ?? ""
                    return (fp, "\(bits)-bit \(typeToken)")
                }
            }
        } catch {}
        return ("—", "")
    }
}

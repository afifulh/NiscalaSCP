import CryptoKit
import Foundation

/// Stores connection secrets locally using CryptoKit AES-256-GCM with 0600 file permissions,
/// avoiding macOS Keychain prompts on local rebuilds and GitHub auto-updates.
public final class EncryptedVaultStore: Sendable {
    public static let shared = EncryptedVaultStore()

    public let directoryURL: URL
    private let vaultURL: URL
    private let keyURL: URL

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.directoryURL = appSupport.appendingPathComponent("NiscalaSCP", isDirectory: true)
        }
        self.vaultURL = self.directoryURL.appendingPathComponent("vault.enc")
        self.keyURL = self.directoryURL.appendingPathComponent(".vault.key")
    }

    public func saveSecret(_ secret: String, for accountID: UUID) throws {
        var map = (try? loadAllSecrets()) ?? [:]
        map[accountID.uuidString] = secret
        try persistAllSecrets(map)
    }

    public func loadSecret(for accountID: UUID) -> String? {
        if let map = try? loadAllSecrets(), let found = map[accountID.uuidString] {
            return found
        }
        return nil
    }

    public func deleteSecret(for accountID: UUID) {
        var map = (try? loadAllSecrets()) ?? [:]
        map.removeValue(forKey: accountID.uuidString)
        try? persistAllSecrets(map)
    }

    private func loadOrCreateKey() throws -> SymmetricKey {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: keyURL.path) {
            let raw = try Data(contentsOf: keyURL)
            if raw.count == 32 {
                return SymmetricKey(data: raw)
            }
        }
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        try keyData.write(to: keyURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: keyURL.path)
        return newKey
    }

    private func loadAllSecrets() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: vaultURL.path) else {
            return [:]
        }
        let key = try loadOrCreateKey()
        let combined = try Data(contentsOf: vaultURL)
        let sealedBox = try AES.GCM.SealedBox(combined: combined)
        let plaintext = try AES.GCM.open(sealedBox, using: key)
        return try JSONDecoder().decode([String: String].self, from: plaintext)
    }

    private func persistAllSecrets(_ map: [String: String]) throws {
        let key = try loadOrCreateKey()
        let plaintext = try JSONEncoder().encode(map)
        let sealedBox = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealedBox.combined else {
            throw MacSCPError.ioError("Failed to seal credential vault.")
        }
        try combined.write(to: vaultURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: vaultURL.path)
    }
}

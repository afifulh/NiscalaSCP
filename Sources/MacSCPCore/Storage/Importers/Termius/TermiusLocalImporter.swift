import Foundation
import Security

public struct TermiusImportResult: Sendable {
    public let sessions: [ImportedSession]
    /// Hosts that exist in Termius but could not be read.
    public let skipped: Int
}

public enum TermiusImportError: LocalizedError {
    case databaseNotFound
    case keyNotFound
    case accessDenied
    case keychain(OSStatus)
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case .databaseNotFound:
            return "No local Termius data was found on this Mac. Open Termius and sign in first."
        case .keyNotFound:
            return "The Termius encryption key was not found in your Keychain."
        case .accessDenied:
            return "Keychain access was not allowed, so nothing was imported."
        case .keychain(let status):
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "code \(status)"
            return "Could not read the Termius key from your Keychain: \(reason)"
        case .unsupportedFormat:
            return "This Termius version stores its data in a format NiscalaSCP cannot read yet. Nothing was imported."
        }
    }
}

/// Imports hosts from the Termius desktop app on this Mac.
///
/// Termius encrypts each field with a key kept in the login Keychain, so macOS asks the user before
/// this works. The database is only read, and decrypted values are kept in memory.
/// The format is not documented by Termius and may change.
public enum TermiusLocalImporter {
    private struct Install {
        let supportPath: String
        let keychainService: String
    }

    private static let installs = [
        Install(supportPath: "Library/Application Support/Termius", keychainService: "Termius"),
        Install(supportPath: "Library/Containers/com.termius.mac/Data/Library/Application Support/Termius",
                keychainService: "Termius (MAS)")
    ]

    private static func databaseURL(_ install: Install) -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(install.supportPath)
            .appendingPathComponent("IndexedDB/file__0.indexeddb.leveldb", isDirectory: true)
    }

    private static var currentInstall: Install? {
        installs.first { FileManager.default.fileExists(atPath: databaseURL($0).path) }
    }

    public static var isAvailable: Bool { currentInstall != nil }

    /// Shows the macOS Keychain prompt and blocks until the user answers. Call it off the main thread,
    /// and only after the user asked for it.
    public static func importFromThisMac() throws -> TermiusImportResult {
        guard let install = currentInstall else { throw TermiusImportError.databaseNotFound }
        let key = try readKey(service: install.keychainService)
        return try load(databaseURL: databaseURL(install), key: key)
    }

    private static func readKey(service: String) throws -> Data {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "localKey",
            kSecReturnData: true
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: break
        case errSecItemNotFound: throw TermiusImportError.keyNotFound
        case errSecUserCanceled, errSecAuthFailed: throw TermiusImportError.accessDenied
        default: throw TermiusImportError.keychain(status)
        }
        guard let data = item as? Data, let key = Data(base64Encoded: data), key.count == SecretBox.keySize else {
            throw TermiusImportError.unsupportedFormat
        }
        return key
    }

    /// Reads a Termius database folder with an already known key.
    public static func load(
        databaseURL: URL,
        key: Data,
        sshDirectory: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh")
    ) throws -> TermiusImportResult {
        guard let database = try? IndexedDBReader(directory: databaseURL),
              database.hasDatabase("hosts"), database.hasDatabase("ssh_configs") else {
            throw TermiusImportError.unsupportedFormat
        }
        return try Joiner(database: database, key: [UInt8](key), keyFiles: publicKeyFiles(in: sshDirectory)).run()
    }

    /// Maps the "type base64" part of each public key to its private key path.
    private static func publicKeyFiles(in directory: URL) -> [String: String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var result: [String: String] = [:]
        for file in files where file.pathExtension == "pub" {
            let privatePath = file.deletingPathExtension().path
            guard FileManager.default.fileExists(atPath: privatePath),
                  let contents = try? String(contentsOf: file, encoding: .utf8),
                  let id = publicKeyID(contents) else { continue }
            result[id] = privatePath
        }
        return result
    }

    fileprivate static func publicKeyID(_ line: String) -> String? {
        let parts = line.split(whereSeparator: \.isWhitespace)
        return parts.count >= 2 ? "\(parts[0]) \(parts[1])" : nil
    }
}

private typealias Row = [String: V8Value]

private struct Table {
    let rows: [Row]
    let unreadable: Int
    private var byID: [Int: Row] = [:]
    private var byLocalID: [Int: Row] = [:]

    init(_ database: IndexedDBReader, _ name: String) {
        (rows, unreadable) = database.records(in: name, keyPath: "local_id")
        for row in rows {
            if let id = row["id"]?.int { byID[id] = row }
            if let id = row["local_id"]?.int { byLocalID[id] = row }
        }
    }

    /// Records link by server `id`, or by `local_id` when they were never synced.
    func resolve(_ reference: V8Value?) -> Row? {
        guard let link = reference?.object else { return nil }
        if let id = link["id"]?.int, let row = byID[id] { return row }
        if let id = link["local_id"]?.int { return byLocalID[id] }
        return nil
    }
}

private struct Joiner {
    let key: [UInt8]
    let keyFiles: [String: String]
    let hosts, groups, configs, links, identities, keys: Table

    init(database: IndexedDBReader, key: [UInt8], keyFiles: [String: String]) {
        self.key = key
        self.keyFiles = keyFiles
        hosts = Table(database, "hosts")
        groups = Table(database, "groups")
        configs = Table(database, "ssh_configs")
        links = Table(database, "ssh_config_identities")
        identities = Table(database, "ssh_identities")
        keys = Table(database, "keys")
    }

    func run() throws -> TermiusImportResult {
        var sessions: [ImportedSession] = []
        var skipped = hosts.unreadable
        for host in hosts.rows {
            // Telnet-only hosts have no SSH config, and NiscalaSCP has no Telnet client.
            guard host["ssh_config"]?.object != nil || host["telnet_config"]?.object == nil,
                  let address = decrypt(host["address"]), !address.isEmpty else {
                skipped += 1
                continue
            }
            sessions.append(makeSession(host, address: expandPackedIPv4(address)))
        }
        // Not one readable host means the format or key changed, which is not an empty account.
        if sessions.isEmpty, skipped > 0 { throw TermiusImportError.unsupportedFormat }
        sessions.sort { $0.profile.name.localizedCaseInsensitiveCompare($1.profile.name) == .orderedAscending }
        return TermiusImportResult(sessions: sessions, skipped: skipped)
    }

    private func makeSession(_ host: Row, address: String) -> ImportedSession {
        let ancestors = groupChain(host["group"])
        // Settings missing on the host are inherited from its group, then the parent group.
        let settings = ([host] + ancestors).compactMap { configs.resolve($0["ssh_config"]) }
        let port = settings.lazy.compactMap { $0["port"]?.int }.first { (1...65535).contains($0) } ?? 22
        let identity = settings.lazy.compactMap(identity(for:)).first
        let username = decrypt(identity?["username"]) ?? ""
        let password = decrypt(identity?["password"]) ?? ""

        var auth: AuthMethod = password.isEmpty ? .sshAgent : .password
        var secret = password
        var needsKey = false
        if let sshKey = keys.resolve(identity?["ssh_key"]) {
            // Private keys are never written to disk here. Reuse the user's own file when it matches.
            if let publicKey = decrypt(sshKey["public_key"]),
               let id = TermiusLocalImporter.publicKeyID(publicKey), let path = keyFiles[id] {
                auth = .privateKey(path: path)
                secret = decrypt(sshKey["passphrase"]) ?? ""
            } else {
                needsKey = true
            }
        }

        let label = decrypt(host["label"]) ?? ""
        let group = ancestors.reversed().compactMap { decrypt($0["label"]) }.filter { !$0.isEmpty }.joined(separator: " / ")
        let profile = ConnectionProfile(
            name: label.isEmpty ? address : label,
            group: group.isEmpty ? "Termius" : group,
            protocolType: .sftp,
            host: address,
            port: port,
            username: username,
            authMethod: auth
        )
        return ImportedSession(
            profile: profile,
            secret: secret.isEmpty ? nil : secret,
            source: .termius,
            needsKeyFile: needsKey
        )
    }

    private func identity(for config: Row) -> Row? {
        // Newer versions link identities through a join table; older records point to them directly.
        for link in links.rows {
            guard let target = configs.resolve(link["ssh_config"]), Self.isSame(target, config) else { continue }
            if let identity = identities.resolve(link["identity"]) { return identity }
        }
        return identities.resolve(config["identity"])
    }

    private static func isSame(_ a: Row, _ b: Row) -> Bool {
        if let left = a["id"]?.int, let right = b["id"]?.int { return left == right }
        if let left = a["local_id"]?.int, let right = b["local_id"]?.int { return left == right }
        return false
    }

    private func groupChain(_ reference: V8Value?) -> [Row] {
        var chain: [Row] = []
        var next = reference
        while let group = groups.resolve(next), !chain.contains(where: { Self.isSame($0, group) }) {
            chain.append(group)
            next = group["parent_group"]
        }
        return chain
    }

    /// Field layout: base64(04 01 | 24-byte nonce | secretbox).
    private func decrypt(_ value: V8Value?) -> String? {
        guard let text = value?.string, let data = Data(base64Encoded: text) else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count >= 2 + SecretBox.nonceSize + SecretBox.tagSize, bytes.starts(with: [4, 1]) else { return nil }
        let boxStart = 2 + SecretBox.nonceSize
        guard let plain = SecretBox.open(Array(bytes[boxStart...]), nonce: Array(bytes[2..<boxStart]), key: key) else {
            return nil
        }
        return String(bytes: plain, encoding: .utf8)
    }

    /// Some records store an IPv4 address as one 32-bit number.
    private func expandPackedIPv4(_ address: String) -> String {
        guard let packed = UInt32(address), packed > 0xff_ffff else { return address }
        return [24, 16, 8, 0].map { String(packed >> $0 & 0xff) }.joined(separator: ".")
    }
}

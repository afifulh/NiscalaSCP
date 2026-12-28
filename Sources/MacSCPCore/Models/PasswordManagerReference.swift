import Foundation

public enum PasswordManagerProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case localVault
    case bitwarden
    case onePassword
    case keepassXC
    case macOSKeychain
    case unixPass
    case customCommand

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localVault: return "NiscalaSCP Vault"
        case .bitwarden: return "Bitwarden / Vaultwarden"
        case .onePassword: return "1Password"
        case .keepassXC: return "KeePassXC"
        case .macOSKeychain: return "macOS Keychain"
        case .unixPass: return "Unix pass"
        case .customCommand: return "Custom Command"
        }
    }

    public var referencePlaceholder: String {
        switch self {
        case .localVault: return ""
        case .bitwarden: return "Item name or UUID (e.g. prod-web-01)"
        case .onePassword: return "op://Vault/Item/password"
        case .keepassXC: return "Entry path (e.g. Servers/prod-web-01)"
        case .macOSKeychain: return "Keychain service or label name"
        case .unixPass: return "Entry path (e.g. servers/prod-web)"
        case .customCommand: return "Shell command (e.g. gopass show -o prod/ssh)"
        }
    }

    public var installHint: String {
        switch self {
        case .localVault: return ""
        case .bitwarden: return "Install with: brew install bitwarden-cli (or brew install rbw)"
        case .onePassword: return "Install with: brew install --cask 1password-cli"
        case .keepassXC: return "Install KeePassXC: brew install --cask keepassxc"
        case .macOSKeychain: return "Built into macOS (/usr/bin/security)"
        case .unixPass: return "Install with: brew install pass"
        case .customCommand: return "Runs in /bin/zsh -lc"
        }
    }

    public var supportsItemBrowse: Bool {
        self == .bitwarden || self == .onePassword
    }
}

public struct PasswordManagerReference: Codable, Hashable, Sendable {
    public var provider: PasswordManagerProvider
    public var reference: String
    public var databasePath: String?
    public var fieldName: String?

    public init(
        provider: PasswordManagerProvider,
        reference: String,
        databasePath: String? = nil,
        fieldName: String? = nil
    ) {
        self.provider = provider
        self.reference = reference
        self.databasePath = databasePath
        self.fieldName = fieldName
    }
}

public struct PasswordManagerItemSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let username: String
    public let subtitle: String

    public init(id: String, name: String, username: String = "", subtitle: String = "") {
        self.id = id
        self.name = name
        self.username = username
        self.subtitle = subtitle
    }
}

public struct PasswordManagerCLIStatus: Sendable {
    public let isAvailable: Bool
    public let binaryName: String?
    public let binaryPath: String?
    public let hint: String

    public init(isAvailable: Bool, binaryName: String?, binaryPath: String?, hint: String) {
        self.isAvailable = isAvailable
        self.binaryName = binaryName
        self.binaryPath = binaryPath
        self.hint = hint
    }
}

public enum PasswordManagerError: LocalizedError, Equatable, Sendable {
    case cliNotFound(provider: PasswordManagerProvider, hint: String)
    case vaultLocked(provider: PasswordManagerProvider, databasePath: String?)
    case emptyReference(provider: PasswordManagerProvider)
    case missingDatabasePath
    case executionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cliNotFound(let provider, let hint):
            return "\(provider.displayName) CLI not found. \(hint)"
        case .vaultLocked(let provider, _):
            return "\(provider.displayName) vault is locked. Please unlock it to retrieve the password."
        case .emptyReference(let provider):
            return "Please enter a \(provider.displayName) item reference."
        case .missingDatabasePath:
            return "Please specify the KeePassXC .kdbx database file path."
        case .executionFailed(let msg):
            return msg
        }
    }
}

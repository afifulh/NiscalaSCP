import Foundation

/// Lightweight client for Interactive SSH Terminal-only sessions (ideal for network switches,
/// routers, firewalls, and appliances that do not expose SFTP or POSIX shells).
public actor SSHOnlyClient: RemoteFileSystem {
    public nonisolated let capabilities: ProtocolCapabilities = []
    public private(set) var currentDirectory: String = "/"

    private let profile: ConnectionProfile

    public init(profile: ConnectionProfile) {
        self.profile = profile
    }

    public func connect() async throws {
        guard !profile.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MacSCPError.invalidConfiguration("Host is required for SSH Terminal.")
        }
        currentDirectory = "/"
    }

    public func disconnect() async {}

    public func listDirectory(at path: String) async throws -> [FileEntry] {
        []
    }

    public func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only. Switch protocol to SCP or SFTP to transfer files.")
    }

    public func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only. Switch protocol to SCP or SFTP to transfer files.")
    }

    public func createDirectory(at path: String) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only.")
    }

    public func delete(path: String, isDirectory: Bool) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only.")
    }

    public func rename(from sourcePath: String, to destinationPath: String) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only.")
    }

    public func changePermissions(path: String, mode: UInt16) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only.")
    }

    public func changeOwnership(path: String, owner: String?, group: String?) async throws {
        throw MacSCPError.unsupportedOperation("SSH Terminal mode is CLI-only.")
    }
}

import Foundation

public struct TransferProgress: Sendable {
    public let bytesTransferred: Int64
    public let totalBytes: Int64
    public let bytesPerSecond: Double

    public init(bytesTransferred: Int64, totalBytes: Int64, bytesPerSecond: Double = 0) {
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(bytesTransferred) / Double(totalBytes)))
    }

    public var estimatedSecondsRemaining: Double? {
        guard bytesPerSecond > 1, totalBytes > bytesTransferred else { return nil }
        return Double(totalBytes - bytesTransferred) / bytesPerSecond
    }

    public var formattedSpeed: String {
        guard bytesPerSecond > 1 else { return "" }
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file)
        return "\(formatted)/s"
    }

    public var formattedETA: String {
        guard let sec = estimatedSecondsRemaining else { return "" }
        let total = Int(sec.rounded())
        let mins = total / 60
        let rem = total % 60
        if mins >= 60 {
            let hrs = mins / 60
            return String(format: "%d:%02d:%02d", hrs, mins % 60, rem)
        }
        return String(format: "%02d:%02d", mins, rem)
    }
}

public protocol RemoteFileSystem: Actor {
    nonisolated var capabilities: ProtocolCapabilities { get }
    var currentDirectory: String { get }

    func connect() async throws
    func disconnect() async
    func sendKeepAlive() async -> Bool
    func listDirectory(at path: String) async throws -> [FileEntry]
    func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func upload(
        localURL: URL,
        remotePath: String,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func download(
        remotePath: String,
        localURL: URL,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func createDirectory(at path: String) async throws
    func delete(path: String, isDirectory: Bool) async throws
    func rename(from sourcePath: String, to destinationPath: String) async throws
    func changePermissions(path: String, mode: UInt16) async throws
    func changeOwnership(path: String, owner: String?, group: String?) async throws
    func executeShellCommand(_ command: String) async throws -> String
    func executeShellCommand(_ command: String, onOutputChunk: @escaping @Sendable (String) -> Void) async throws -> String
    func generatePresignedURL(remotePath: String, expiresInSeconds: Int) async throws -> URL?
}

public extension RemoteFileSystem {
    func sendKeepAlive() async -> Bool { true }

    func executeShellCommand(_ command: String) async throws -> String {
        throw MacSCPError.unsupportedOperation("Shell execution is only supported over SFTP/SCP.")
    }

    func executeShellCommand(_ command: String, onOutputChunk: @escaping @Sendable (String) -> Void) async throws -> String {
        let out = try await executeShellCommand(command)
        if !out.isEmpty { onOutputChunk(out) }
        return out
    }

    func generatePresignedURL(remotePath: String, expiresInSeconds: Int) async throws -> URL? {
        nil
    }

    func upload(
        localURL: URL,
        remotePath: String,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        try await upload(localURL: localURL, remotePath: remotePath, onProgress: onProgress)
    }

    func download(
        remotePath: String,
        localURL: URL,
        resumeOffset: Int64,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws {
        try await download(remotePath: remotePath, localURL: localURL, onProgress: onProgress)
    }
}

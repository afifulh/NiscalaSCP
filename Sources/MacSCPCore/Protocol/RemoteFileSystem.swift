import Foundation

public struct TransferProgress: Sendable {
    public let bytesTransferred: Int64
    public let totalBytes: Int64

    public init(bytesTransferred: Int64, totalBytes: Int64) {
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(bytesTransferred) / Double(totalBytes)))
    }
}

public protocol RemoteFileSystem: Actor {
    nonisolated var capabilities: ProtocolCapabilities { get }
    var currentDirectory: String { get }

    func connect() async throws
    func disconnect() async
    func listDirectory(at path: String) async throws -> [FileEntry]
    func upload(
        localURL: URL,
        remotePath: String,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func download(
        remotePath: String,
        localURL: URL,
        onProgress: @escaping @Sendable (TransferProgress) -> Void
    ) async throws
    func createDirectory(at path: String) async throws
    func delete(path: String, isDirectory: Bool) async throws
    func rename(from sourcePath: String, to destinationPath: String) async throws
    func changePermissions(path: String, mode: UInt16) async throws
    func changeOwnership(path: String, owner: String?, group: String?) async throws
}

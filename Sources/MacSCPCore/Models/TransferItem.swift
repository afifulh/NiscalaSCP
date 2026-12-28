import Foundation

public enum TransferDirection: String, Sendable {
    case upload = "Upload"
    case download = "Download"
}

public enum TransferStatus: Equatable, Sendable {
    case queued
    case running
    case paused
    case completed
    case failed(String)
    case cancelled

    public var label: String {
        switch self {
        case .queued: return "Queued"
        case .running: return "Transferring"
        case .paused: return "Paused"
        case .completed: return "Done"
        case .failed(let msg): return "Failed: \(msg)"
        case .cancelled: return "Cancelled"
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        case .queued, .running, .paused: return false
        }
    }
}

public struct TransferItem: Identifiable, Sendable {
    public let id: UUID
    public let direction: TransferDirection
    public let fileName: String
    public let localURL: URL
    public let remotePath: String
    public let isDirectory: Bool
    public var status: TransferStatus
    public var progress: TransferProgress
    public var resumeOffset: Int64
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        direction: TransferDirection,
        fileName: String,
        localURL: URL,
        remotePath: String,
        isDirectory: Bool = false,
        status: TransferStatus = .queued,
        progress: TransferProgress = TransferProgress(bytesTransferred: 0, totalBytes: 0),
        resumeOffset: Int64 = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.direction = direction
        self.fileName = fileName
        self.localURL = localURL
        self.remotePath = remotePath
        self.isDirectory = isDirectory
        self.status = status
        self.progress = progress
        self.resumeOffset = resumeOffset
        self.createdAt = createdAt
    }
}

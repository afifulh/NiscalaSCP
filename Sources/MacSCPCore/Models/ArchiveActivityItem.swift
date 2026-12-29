import Foundation

public enum ArchiveOperationKind: String, Sendable {
    case compress = "Compress"
    case extract = "Extract"
}

public enum ArchiveActivityStatus: Equatable, Sendable {
    case running
    case completed
    case failed(String)

    public var isTerminal: Bool {
        switch self {
        case .running: return false
        case .completed, .failed: return true
        }
    }

    public var label: String {
        switch self {
        case .running: return "Running…"
        case .completed: return "Done"
        case .failed(let msg): return "Failed: \(msg)"
        }
    }
}

public struct ArchiveActivityItem: Identifiable, Sendable {
    public let id: UUID
    public let kind: ArchiveOperationKind
    public let archiveName: String
    public let remotePath: String
    public let detail: String
    public var status: ArchiveActivityStatus
    public var itemsProcessed: Int
    public var totalItems: Int
    public let startedAt: Date
    public var finishedAt: Date?

    public init(
        id: UUID = UUID(),
        kind: ArchiveOperationKind,
        archiveName: String,
        remotePath: String,
        detail: String,
        status: ArchiveActivityStatus = .running,
        itemsProcessed: Int = 0,
        totalItems: Int = 0,
        startedAt: Date = Date(),
        finishedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.archiveName = archiveName
        self.remotePath = remotePath
        self.detail = detail
        self.status = status
        self.itemsProcessed = itemsProcessed
        self.totalItems = totalItems
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    public var progressFraction: Double? {
        if status == .completed { return 1.0 }
        guard totalItems > 0 else { return nil }
        let raw = Double(itemsProcessed) / Double(totalItems)
        return min(0.99, max(0.0, raw))
    }

    public var formattedBytesProgress: String {
        if totalItems > 0 && itemsProcessed > 0 {
            return "\(min(itemsProcessed, totalItems)) / \(totalItems) files"
        }
        if itemsProcessed > 0 {
            return "\(itemsProcessed) files"
        }
        return ""
    }

    public var durationSeconds: TimeInterval? {
        guard let finishedAt else { return nil }
        return max(0, finishedAt.timeIntervalSince(startedAt))
    }
}

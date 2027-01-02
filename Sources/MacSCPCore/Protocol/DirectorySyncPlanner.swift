import Foundation

public enum SyncDirection: String, CaseIterable, Identifiable, Sendable {
    case localToRemote = "Local → Remote"
    case remoteToLocal = "Remote → Local"
    case bidirectional = "Both (Bidirectional)"
    public var id: String { rawValue }
}

public enum SyncOperationType: String, Sendable {
    case upload = "Upload"
    case download = "Download"
    case deleteRemote = "Delete Remote"
    case deleteLocal = "Delete Local"
}

public struct SyncActionItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let operation: SyncOperationType
    public let localPath: String
    public let remotePath: String
    public let reason: String
    public var isSelected: Bool

    public init(
        fileName: String,
        operation: SyncOperationType,
        localPath: String,
        remotePath: String,
        reason: String,
        isSelected: Bool = true
    ) {
        self.id = "\(operation.rawValue):\(fileName)"
        self.fileName = fileName
        self.operation = operation
        self.localPath = localPath
        self.remotePath = remotePath
        self.reason = reason
        self.isSelected = isSelected
    }
}

public enum DirectorySyncPlanner {
    /// Computes a diff plan between flat local and remote directory listings (files only, 2-second timestamp tolerance).
    public static func plan(
        localDir: String,
        localEntries: [FileEntry],
        remoteDir: String,
        remoteEntries: [FileEntry],
        direction: SyncDirection,
        deleteExtraneous: Bool
    ) -> [SyncActionItem] {
        let localFiles = Dictionary(uniqueKeysWithValues: localEntries.filter { !$0.isDirectory }.map { ($0.name, $0) })
        let remoteFiles = Dictionary(uniqueKeysWithValues: remoteEntries.filter { !$0.isDirectory && PathUtilities.isSafeFileName($0.name) }.map { ($0.name, $0) })
        let allNames = Set(localFiles.keys).union(remoteFiles.keys).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }

        let tolerance: TimeInterval = 2.0
        var actions: [SyncActionItem] = []

        for name in allNames {
            let lEntry = localFiles[name]
            let rEntry = remoteFiles[name]
            let localPath = URL(fileURLWithPath: localDir).appendingPathComponent(name).path
            let remotePath = PathUtilities.joinRemotePath(remoteDir, name)

            switch (lEntry, rEntry) {
            case let (l?, nil):
                if direction == .localToRemote || direction == .bidirectional {
                    actions.append(SyncActionItem(
                        fileName: name,
                        operation: .upload,
                        localPath: l.path,
                        remotePath: remotePath,
                        reason: "New on local"
                    ))
                } else if direction == .remoteToLocal && deleteExtraneous {
                    actions.append(SyncActionItem(
                        fileName: name,
                        operation: .deleteLocal,
                        localPath: l.path,
                        remotePath: remotePath,
                        reason: "Missing on remote"
                    ))
                }

            case let (nil, r?):
                if direction == .remoteToLocal || direction == .bidirectional {
                    actions.append(SyncActionItem(
                        fileName: name,
                        operation: .download,
                        localPath: localPath,
                        remotePath: r.path,
                        reason: "New on remote"
                    ))
                } else if direction == .localToRemote && deleteExtraneous {
                    actions.append(SyncActionItem(
                        fileName: name,
                        operation: .deleteRemote,
                        localPath: localPath,
                        remotePath: r.path,
                        reason: "Missing on local"
                    ))
                }

            case let (l?, r?):
                let lTime = l.modifiedDate?.timeIntervalSince1970 ?? 0
                let rTime = r.modifiedDate?.timeIntervalSince1970 ?? 0
                let sizeDiffers = l.size != r.size
                let localNewer = (lTime - rTime) > tolerance
                let remoteNewer = (rTime - lTime) > tolerance

                switch direction {
                case .localToRemote:
                    if localNewer || (sizeDiffers && !remoteNewer) {
                        actions.append(SyncActionItem(
                            fileName: name,
                            operation: .upload,
                            localPath: l.path,
                            remotePath: r.path,
                            reason: localNewer ? "Local is newer" : "Size differs"
                        ))
                    }
                case .remoteToLocal:
                    if remoteNewer || (sizeDiffers && !localNewer) {
                        actions.append(SyncActionItem(
                            fileName: name,
                            operation: .download,
                            localPath: l.path,
                            remotePath: r.path,
                            reason: remoteNewer ? "Remote is newer" : "Size differs"
                        ))
                    }
                case .bidirectional:
                    if localNewer {
                        actions.append(SyncActionItem(
                            fileName: name,
                            operation: .upload,
                            localPath: l.path,
                            remotePath: r.path,
                            reason: "Local is newer"
                        ))
                    } else if remoteNewer {
                        actions.append(SyncActionItem(
                            fileName: name,
                            operation: .download,
                            localPath: l.path,
                            remotePath: r.path,
                            reason: "Remote is newer"
                        ))
                    }
                }

            case (nil, nil):
                break
            }
        }

        return actions
    }
}

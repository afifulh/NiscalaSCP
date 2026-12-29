import Foundation

extension ConnectionProfile {
    /// Whether an imported profile is the same host as a saved one.
    public func isSameImportTarget(as other: ConnectionProfile) -> Bool {
        protocolType == other.protocolType
            && host.caseInsensitiveCompare(other.host) == .orderedSame
            && port == other.port
            && username == other.username
            && name.caseInsensitiveCompare(other.name) == .orderedSame
    }
}

/// What an import will do with the current selection, so the UI can say it before saving.
public struct ImportPlan: Sendable {
    /// Hosts that will be written, in list order.
    public let sessions: [ImportedSession]
    /// Items that match a saved host, or an earlier item in the same list.
    public let alreadyAddedIDs: Set<UUID>
    /// How many of `sessions` replace a saved host.
    public let replacing: Int
    /// Hosts left out only because they are already added.
    public let skipped: Int

    public init(
        items: [ImportedSession],
        selectedIDs: Set<UUID>,
        existing: [ConnectionProfile],
        skipDuplicates: Bool
    ) {
        var sessions: [ImportedSession] = []
        var alreadyAdded: Set<UUID> = []
        var earlier: [ConnectionProfile] = []
        var replacing = 0
        var skipped = 0

        for item in items {
            let isSaved = existing.contains { $0.isSameImportTarget(as: item.profile) }
            let isRepeat = earlier.contains { $0.isSameImportTarget(as: item.profile) }
            if isSaved || isRepeat { alreadyAdded.insert(item.id) }
            earlier.append(item.profile)

            if skipDuplicates, isSaved || isRepeat {
                skipped += 1
                continue
            }
            guard selectedIDs.contains(item.id) else { continue }
            // A repeated item overwrites the earlier one, so it is not another host.
            if let index = sessions.firstIndex(where: { $0.profile.isSameImportTarget(as: item.profile) }) {
                sessions[index] = item
            } else {
                sessions.append(item)
                if isSaved { replacing += 1 }
            }
        }

        self.sessions = sessions
        self.alreadyAddedIDs = alreadyAdded
        self.replacing = replacing
        self.skipped = skipped
    }
}

/// Result of saving imported hosts.
public struct ImportOutcome: Sendable, Equatable {
    public var imported: Int
    public var skipped: Int
    public var failed: Int
    public var passwordsSaved: Int
    public var passwordsFailed: Int
    public var failureReason: String?
    /// Names of imported hosts that still need an SSH key file.
    public var needKeyFile: [String]

    public init(
        imported: Int = 0,
        skipped: Int = 0,
        failed: Int = 0,
        passwordsSaved: Int = 0,
        passwordsFailed: Int = 0,
        failureReason: String? = nil,
        needKeyFile: [String] = []
    ) {
        self.imported = imported
        self.skipped = skipped
        self.failed = failed
        self.passwordsSaved = passwordsSaved
        self.passwordsFailed = passwordsFailed
        self.failureReason = failureReason
        self.needKeyFile = needKeyFile
    }
}

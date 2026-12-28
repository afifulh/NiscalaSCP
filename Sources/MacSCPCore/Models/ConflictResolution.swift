import Foundation

public enum ConflictAction: String, CaseIterable, Sendable {
    case overwrite = "Overwrite"
    case skip = "Skip"
    case keepBoth = "Keep Both (Rename)"
    case overwriteIfNewer = "Overwrite if Newer"
}

public struct TransferConflict: Identifiable, Sendable {
    public let id = UUID()
    public let fileName: String
    public let direction: TransferDirection
    public let sourceSize: Int64
    public let sourceModified: Date?
    public let destinationSize: Int64
    public let destinationModified: Date?

    public init(
        fileName: String,
        direction: TransferDirection,
        sourceSize: Int64,
        sourceModified: Date?,
        destinationSize: Int64,
        destinationModified: Date?
    ) {
        self.fileName = fileName
        self.direction = direction
        self.sourceSize = sourceSize
        self.sourceModified = sourceModified
        self.destinationSize = destinationSize
        self.destinationModified = destinationModified
    }
}

public enum ConflictNaming {
    /// Generates a non-colliding filename such as `report (1).pdf` or `notes (2)`.
    public static func autoRename(_ fileName: String, existingNames: Set<String>) -> String {
        if !existingNames.contains(fileName) { return fileName }
        let ns = NSString(string: fileName)
        let ext = ns.pathExtension
        let base = ext.isEmpty ? fileName : ns.deletingPathExtension

        var counter = 1
        while true {
            let candidate = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            if !existingNames.contains(candidate) {
                return candidate
            }
            counter += 1
        }
    }
}

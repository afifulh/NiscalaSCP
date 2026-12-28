import Foundation

public final class ProfileStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            let targetDir = appSupport.appendingPathComponent("NiscalaSCP", isDirectory: true)
            let targetFile = targetDir.appendingPathComponent("profiles.json")

            // One-time migration from legacy MacSCP profiles.json
            let legacyFile = appSupport
                .appendingPathComponent("MacSCP", isDirectory: true)
                .appendingPathComponent("profiles.json")
            if !FileManager.default.fileExists(atPath: targetFile.path),
               FileManager.default.fileExists(atPath: legacyFile.path) {
                try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: legacyFile, to: targetFile)
            }

            self.fileURL = targetFile
        }
    }

    public func loadProfiles() throws -> [ConnectionProfile] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([ConnectionProfile].self, from: data)
    }

    public func saveProfiles(_ profiles: [ConnectionProfile]) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profiles)
        try data.write(to: fileURL, options: .atomic)
    }

    public func upsert(_ profile: ConnectionProfile) throws -> [ConnectionProfile] {
        var profiles = (try? loadProfiles()) ?? []
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        try saveProfiles(profiles)
        return profiles
    }

    public func delete(id: UUID) throws -> [ConnectionProfile] {
        var profiles = (try? loadProfiles()) ?? []
        profiles.removeAll { $0.id == id }
        try saveProfiles(profiles)
        return profiles
    }
}

import Foundation
import MacSCPCore

/// Watches a local directory and triggers auto-uploads whenever files are added or modified
/// (WinSCP "Keep Remote Directory up to Date" feature).
@MainActor
public final class DirectorySyncWatcher {
    public private(set) var isActive = false
    public private(set) var localRoot: String = ""
    public private(set) var remoteRoot: String = ""

    private var snapshot: [String: Date] = [:]
    private var watchTask: Task<Void, Never>?

    public init() {}

    public func start(
        localRoot: String,
        remoteRoot: String,
        onFileChanged: @escaping @MainActor (URL, String) -> Void
    ) {
        stop()
        self.localRoot = localRoot
        self.remoteRoot = PathUtilities.normalizeRemotePath(remoteRoot)
        self.snapshot = scanDirectory(at: localRoot)
        self.isActive = true

        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, self.isActive else { break }
                let latest = self.scanDirectory(at: self.localRoot)
                for (relativePath, modDate) in latest {
                    let prevDate = self.snapshot[relativePath]
                    if prevDate == nil || modDate > prevDate! {
                        let localURL = URL(fileURLWithPath: self.localRoot).appendingPathComponent(relativePath)
                        let remotePath = PathUtilities.joinRemotePath(self.remoteRoot, relativePath)
                        onFileChanged(localURL, remotePath)
                    }
                }
                self.snapshot = latest
            }
        }
    }

    public func stop() {
        watchTask?.cancel()
        watchTask = nil
        snapshot.removeAll()
        isActive = false
    }

    private func scanDirectory(at rootPath: String) -> [String: Date] {
        var result: [String: Date] = [:]
        let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]

        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return result
        }

        let basePrefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                  vals.isDirectory != true,
                  let modDate = vals.contentModificationDate else { continue }

            let fullPath = fileURL.path
            if fullPath.hasPrefix(basePrefix) {
                let relative = String(fullPath.dropFirst(basePrefix.count))
                result[relative] = modDate
            }
        }
        return result
    }
}

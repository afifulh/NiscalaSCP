import AppKit
import Foundation

@MainActor
public final class RemoteEditManager {
    private struct WatchedFile {
        let localURL: URL
        let remotePath: String
        var lastModified: Date
    }

    private var watchedFiles: [String: WatchedFile] = [:]
    private var monitorTask: Task<Void, Never>?
    private let tempRoot: URL

    public var watchedCount: Int { watchedFiles.count }

    public init() {
        self.tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacSCP-RemoteEdit-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    }

    public func makeTempURL(for remotePath: String) throws -> URL {
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let safeFolder = UUID().uuidString.prefix(8)
        let dir = tempRoot.appendingPathComponent(String(safeFolder), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileName = URL(fileURLWithPath: remotePath).lastPathComponent
        return dir.appendingPathComponent(fileName)
    }

    public func beginWatching(
        localURL: URL,
        remotePath: String,
        onSave: @escaping @MainActor (URL, String) -> Void
    ) {
        let modDate = Self.modificationDate(of: localURL) ?? Date()
        watchedFiles[remotePath] = WatchedFile(localURL: localURL, remotePath: remotePath, lastModified: modDate)
        NSWorkspace.shared.open(localURL)
        startMonitorIfNeeded(onSave: onSave)
    }

    public func stopAll() {
        monitorTask?.cancel()
        monitorTask = nil
        watchedFiles.removeAll()
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func startMonitorIfNeeded(onSave: @escaping @MainActor (URL, String) -> Void) {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1200))
                guard let self else { break }
                if self.watchedFiles.isEmpty {
                    self.monitorTask = nil
                    break
                }
                for (key, item) in self.watchedFiles {
                    guard let currentMod = Self.modificationDate(of: item.localURL) else { continue }
                    if currentMod > item.lastModified {
                        self.watchedFiles[key]?.lastModified = currentMod
                        onSave(item.localURL, item.remotePath)
                    }
                }
            }
        }
    }

    private static func modificationDate(of url: URL) -> Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.modificationDate] as? Date
    }
}

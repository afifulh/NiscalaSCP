import Foundation
import MacSCPCore
import Observation

@MainActor
@Observable
public final class RemoteSessionTab: Identifiable {
    public let id = UUID()

    // Connection state
    public var profile: ConnectionProfile?
    public var isConnected = false
    public var isConnecting = false
    public var connectionLost = false
    public var remoteCapabilities: ProtocolCapabilities = []

    // Remote directory state
    public var remotePath: String = "/"
    public var remoteEntries: [FileEntry] = []
    public var remoteSelection: Set<String> = []
    public var remoteLoading = false

    // Per-tab watchers & embedded terminal
    public var isSyncWatching = false
    public let terminal = EmbeddedTerminalSession()
    public let remoteEditManager = RemoteEditManager()
    public let syncWatcher = DirectorySyncWatcher()

    public var client: (any RemoteFileSystem)?
    public var activeSecret: String = ""
    private var keepAliveTask: Task<Void, Never>?

    public init() {}

    public var title: String {
        if let profile {
            return profile.displayTitle
        }
        return "New Tab"
    }

    public var protocolBadge: String? {
        profile?.protocolType.displayName
    }

    public var canOpenSSHTerminal: Bool {
        guard isConnected, let proto = profile?.protocolType else { return false }
        return proto == .sftp || proto == .scp || proto == .ssh
    }

    public var selectedRemoteEntries: [FileEntry] {
        remoteEntries.filter { remoteSelection.contains($0.id) }
    }

    public func startKeepAlive() {
        stopKeepAlive()
        guard let client,
              let profile,
              profile.protocolType == .sftp,
              !profile.isNetworkDevice && !profile.isWindowsHost else { return }
        keepAliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, self.isConnected, !Task.isCancelled else { break }
                let alive = await client.sendKeepAlive()
                if !alive {
                    self.connectionLost = true
                    break
                }
            }
        }
    }

    public func stopKeepAlive() {
        keepAliveTask?.cancel()
        keepAliveTask = nil
    }

    public func disconnect(restartLocalTerminalAt localPath: String? = nil) async {
        stopKeepAlive()
        if isSyncWatching {
            syncWatcher.stop()
            isSyncWatching = false
        }
        remoteEditManager.stopAll()
        if let client {
            await client.disconnect()
        }
        self.client = nil
        self.profile = nil
        self.activeSecret = ""
        self.isConnected = false
        self.isConnecting = false
        self.connectionLost = false
        self.remoteCapabilities = []
        self.remoteEntries = []
        self.remoteSelection = []
        self.remotePath = "/"

        if let localPath {
            terminal.startLocalShell(directory: localPath)
        } else {
            terminal.stop(force: false)
        }
    }

    public func terminateImmediately() {
        stopKeepAlive()
        if isSyncWatching {
            syncWatcher.stop()
            isSyncWatching = false
        }
        remoteEditManager.stopAll()
        terminal.stop(force: true)

        if let activeClient = client {
            client = nil
            Task.detached {
                await activeClient.disconnect()
            }
        }
        profile = nil
        activeSecret = ""
        isConnected = false
        isConnecting = false
    }
}

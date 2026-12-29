import CryptoKit
import Foundation
import MacSCPCore
import Observation
import SwiftUI

public enum ActivePane: Sendable {
    case local
    case remote
}

public enum BottomDrawerTab: String, CaseIterable, Identifiable, Sendable {
    case terminal = "Terminal"
    case activity = "Activity"
    case preview = "Preview"
    case logs = "Log"
    public var id: String { rawValue }
}

public enum PreviewContent: Sendable {
    case idle
    case loading(fileName: String)
    case tooLarge(entry: FileEntry, pane: ActivePane, sizeBytes: Int64)
    case text(content: String, lineCount: Int, truncated: Bool, isEditable: Bool)
    case image(url: URL, pixelSize: String)
    case pdf(url: URL)
    case binary(sizeText: String, sha256: String?)
    case error(String)
}

public struct LogEntry: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let level: String
    public let message: String
}

public struct PendingHostKeyPrompt: Identifiable, Sendable {
    public let id = UUID()
    public let result: HostKeyVerificationResult
    public let profile: ConnectionProfile
    public let secret: String
    public let inNewTab: Bool?
}

public struct PendingConflictPrompt: Identifiable {
    public let id = UUID()
    public let conflict: TransferConflict
    let resolve: (ConflictAction, Bool) -> Void
}

public struct PendingVaultUnlockPrompt: Identifiable {
    public let id = UUID()
    public let provider: PasswordManagerProvider
    public let databasePath: String?
    public let onUnlocked: @MainActor () async -> Void
}

public enum PendingCloseSession: Identifiable, Sendable {
    case closeTab(id: UUID, title: String)
    case disconnectActive(title: String)

    public var id: String {
        switch self {
        case .closeTab(let id, _): return "close-\(id.uuidString)"
        case .disconnectActive(let title): return "disconnect-\(title)"
        }
    }

    public var sessionTitle: String {
        switch self {
        case .closeTab(_, let title), .disconnectActive(let title):
            return title
        }
    }

    public var isDisconnectOnly: Bool {
        if case .disconnectActive = self { return true }
        return false
    }
}

private struct QueuedTransferContext {
    let tabID: UUID
    let client: any RemoteFileSystem
}

public enum HostSortMode: String, CaseIterable, Identifiable, Sendable {
    case name
    case lastConnected

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .name: return "Name"
        case .lastConnected: return "Last Connected"
        }
    }
}

public struct TerminalSnippet: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var command: String

    public init(id: UUID = UUID(), title: String, command: String) {
        self.id = id
        self.title = title
        self.command = command
    }

    public static let defaults: [TerminalSnippet] = [
        TerminalSnippet(title: "Disk Usage", command: "df -h"),
        TerminalSnippet(title: "Memory Usage", command: "free -h || vm_stat"),
        TerminalSnippet(title: "Docker Containers", command: "docker ps"),
        TerminalSnippet(title: "Listening Ports", command: "ss -tulpn || lsof -iTCP -sTCP:LISTEN -nP"),
        TerminalSnippet(title: "Failed Services", command: "systemctl --failed"),
        TerminalSnippet(title: "Recent Logs", command: "journalctl -n 50 --no-pager")
    ]
}

@MainActor
@Observable
public final class AppState {
    private static let appearanceKey = "niscalascp.appearanceMode"
    private static let concurrencyKey = "niscalascp.maxConcurrency"
    private static let bandwidthKey = "niscalascp.bandwidthLimitKBps"
    private static let terminalFontSizeKey = "niscalascp.terminalFontSize"
    private static let terminalSnippetsKey = "niscalascp.terminalSnippets"
    private static let restoreSessionKey = "niscalascp.restoreLastSession"
    private static let lastLocalPathKey = "niscalascp.lastLocalPath"
    private static let lastOpenProfileIDsKey = "niscalascp.lastOpenProfileIDs"
    private static let hostSortModeKey = "niscalascp.hostSortMode"

    // Appearance
    public var appearanceMode: AppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceKey)
            let mode = appearanceMode
            DispatchQueue.main.async {
                mode.applyToApplication()
            }
        }
    }

    // Queue Settings
    public var maxConcurrentTransfers: Int {
        didSet {
            UserDefaults.standard.set(maxConcurrentTransfers, forKey: Self.concurrencyKey)
            scheduleQueueWorkers()
        }
    }
    public var bandwidthLimitKBps: Int { // 0 = Unlimited
        didSet {
            UserDefaults.standard.set(bandwidthLimitKBps, forKey: Self.bandwidthKey)
        }
    }

    // Terminal Font Size, Snippets & Session Restore
    public var terminalFontSize: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(terminalFontSize), forKey: Self.terminalFontSizeKey)
        }
    }
    public var terminalSnippets: [TerminalSnippet] {
        didSet {
            if let data = try? JSONEncoder().encode(terminalSnippets) {
                UserDefaults.standard.set(data, forKey: Self.terminalSnippetsKey)
            }
        }
    }
    public var restoreLastSession: Bool {
        didSet {
            UserDefaults.standard.set(restoreLastSession, forKey: Self.restoreSessionKey)
        }
    }
    public var hostSortMode: HostSortMode {
        didSet {
            UserDefaults.standard.set(hostSortMode.rawValue, forKey: Self.hostSortModeKey)
        }
    }
    private var hasRestoredSession = false

    // Saved Profiles
    public var profiles: [ConnectionProfile] = []

    // Multi-Tab Remote Sessions
    public var tabs: [RemoteSessionTab]
    public var activeTabID: UUID

    // Local Pane (shared across tabs)
    public var localPath: String = NSHomeDirectory()
    public var localEntries: [FileEntry] = []
    public var localSelection: Set<String> = []
    public var localLoading = false

    // Inline Pane Filters (⌘F) & Recursive Search
    public var showLocalFilter = false
    public var localFilterText = ""
    public var localRecursiveSearch = false
    public var localRecursiveResults: [FileEntry] = []
    public var showRemoteFilter = false
    public var remoteFilterText = ""
    public var remoteRecursiveSearch = false
    public var remoteRecursiveResults: [FileEntry] = []

    // UI State
    public var isHostsTabActive = true
    public var hostsTabShouldOpenNewForm = false
    public var activePane: ActivePane = .local
    public var showHiddenFiles = false
    public var autoFollowRemoteDir = false
    public var showConnectionSheet = false
    public var showImportSheet = false
    public var showSynchronizeSheet = false
    public var showUpdateSheet = false
    public var showAboutSheet = false
    public var showHelpSheet = false
    public var showTFTPServerSheet = false
    public var showDHCPServerSheet = false
    public var showSyslogServerSheet = false
    public var showSerialConsoleSheet = false
    public var showNetworkDiagnosticsSheet = false
    public var showSubnetCalculatorSheet = false
    public var showWakeOnLANSheet = false
    public var showSSHKeyManagerSheet = false
    public var showSSLInspectorSheet = false
    public var showBottomDrawer = true
    public var bottomDrawerTab: BottomDrawerTab = .terminal
    public var errorMessage: String?
    public var connectingStatusMessage: String?
    public var connectingProfileID: UUID?

    // Built-in TFTP Server State
    public var isTFTPServerRunning = false
    public var tftpBoundPort: UInt16 = 6969
    public var tftpServerPort: Int = 6969
    public var tftpServerRootPath: String = NSHomeDirectory()
    public var tftpServerAllowWrite = false
    public var tftpServerEvents: [TFTPServerEvent] = []
    private let tftpServer = TFTPServer()

    // Built-in DHCP Server State
    public var isDHCPServerRunning = false
    public var dhcpBoundPort: UInt16 = 67
    public var dhcpServerIP: String = "192.168.10.1"
    public var dhcpListenPort: Int = 1067
    public var dhcpPoolStart: String = "192.168.10.100"
    public var dhcpPoolEnd: String = "192.168.10.200"
    public var dhcpSubnetMask: String = "255.255.255.0"
    public var dhcpRouter: String = "192.168.10.1"
    public var dhcpDNS: String = "1.1.1.1, 8.8.8.8"
    public var dhcpLeaseSeconds: Int = 3600
    public var dhcpEnablePXE: Bool = false
    public var dhcpBootServer: String = ""
    public var dhcpBootFilename: String = "pxelinux.0"
    public var dhcpStaticReservations: [DHCPStaticReservation] = []
    public var dhcpLeases: [DHCPLease] = []
    public var dhcpEvents: [DHCPServerEvent] = []
    private let dhcpServer = DHCPServer()

    // Built-in Syslog Receiver State
    public var isSyslogServerRunning = false
    public var syslogBoundPort: UInt16 = 5514
    public var syslogListenPort: Int = 5514
    public var syslogPaused = false
    public var syslogMessages: [SyslogMessage] = []
    private let syslogServer = SyslogServer()

    // Dialog State
    public var pendingNewFolderPane: ActivePane?
    public var pendingRenameItem: (pane: ActivePane, entry: FileEntry)?
    public var pendingChmodItem: (pane: ActivePane, entry: FileEntry)?
    public var pendingChownItem: (pane: ActivePane, entry: FileEntry)?
    public var pendingDelete: (pane: ActivePane, entries: [FileEntry])?
    public var pendingHostKeyPrompt: PendingHostKeyPrompt?
    public var pendingConflictPrompt: PendingConflictPrompt?
    public var pendingVaultUnlockPrompt: PendingVaultUnlockPrompt?
    public var pendingFileDiff: PendingFileDiff?
    public var pendingCloseSession: PendingCloseSession?
    public var infoBannerMessage: String?

    // Bottom Drawer Inline File Preview / Editor State
    public var previewEntry: FileEntry?
    public var previewPane: ActivePane?
    public var previewLocalURL: URL?
    public var previewContent: PreviewContent = .idle
    public var previewEditableText: String = ""
    public var previewOriginalText: String = ""
    public var previewIsEditable: Bool = false
    public var isPreviewSaving: Bool = false
    public var previewSaveFeedback: String?
    public var pendingUnsavedPreviewSwitch: (entry: FileEntry, pane: ActivePane)?
    private var previewTask: Task<Void, Never>?

    public var isPreviewDirty: Bool {
        previewIsEditable && previewEditableText != previewOriginalText
    }

    // In-memory-only password manager unlock sessions (never written to disk)
    private var bitwardenSessionToken: String?
    private var keepassMasterPasswords: [String: String] = [:]

    // Activity (Transfer Queue + Archive Ops), Updater & Logs
    public var transferQueue: [TransferItem] = []
    public var archiveActivities: [ArchiveActivityItem] = []
    public var logs: [LogEntry] = []

    public var runningArchiveActivity: ArchiveActivityItem? {
        archiveActivities.first { $0.status == .running }
    }

    public var activeActivityCount: Int {
        let activeTransfers = transferQueue.filter { $0.status == .running || $0.status == .queued }.count
        let activeArchives = archiveActivities.filter { $0.status == .running }.count
        return activeTransfers + activeArchives
    }

    public var totalActivityCount: Int {
        transferQueue.count + archiveActivities.count
    }

    public var anyServerToolRunning: Bool {
        isTFTPServerRunning || isDHCPServerRunning || isSyslogServerRunning
    }
    public let updater = GitHubUpdater()

    private var transferContexts: [UUID: QueuedTransferContext] = [:]
    private var runningTasks: [UUID: Task<Void, Never>] = [:]
    private var applyToAllConflictAction: ConflictAction?
    private var hasCheckedStartupUpdate = false
    private let profileStore = ProfileStore()
    private let vault = EncryptedVaultStore.shared
    private let knownHosts = SSHKnownHostsManager.shared

    public init() {
        let initialTab = RemoteSessionTab()
        self.tabs = [initialTab]
        self.activeTabID = initialTab.id

        let savedMode = UserDefaults.standard.string(forKey: Self.appearanceKey) ?? AppearanceMode.auto.rawValue
        let mode = AppearanceMode(rawValue: savedMode) ?? .auto
        self.appearanceMode = mode
        mode.applyToApplication()

        let savedConcurrency = UserDefaults.standard.integer(forKey: Self.concurrencyKey)
        self.maxConcurrentTransfers = savedConcurrency > 0 ? min(4, savedConcurrency) : 2
        self.bandwidthLimitKBps = UserDefaults.standard.integer(forKey: Self.bandwidthKey)

        let savedFontSize = UserDefaults.standard.double(forKey: Self.terminalFontSizeKey)
        self.terminalFontSize = savedFontSize >= 9 ? CGFloat(min(24, savedFontSize)) : 12.5

        if let snippetData = UserDefaults.standard.data(forKey: Self.terminalSnippetsKey),
           let decoded = try? JSONDecoder().decode([TerminalSnippet].self, from: snippetData), !decoded.isEmpty {
            self.terminalSnippets = decoded
        } else {
            self.terminalSnippets = TerminalSnippet.defaults
        }

        if UserDefaults.standard.object(forKey: Self.restoreSessionKey) == nil {
            self.restoreLastSession = true
        } else {
            self.restoreLastSession = UserDefaults.standard.bool(forKey: Self.restoreSessionKey)
        }

        let savedHostSort = UserDefaults.standard.string(forKey: Self.hostSortModeKey) ?? HostSortMode.name.rawValue
        self.hostSortMode = HostSortMode(rawValue: savedHostSort) ?? .name

        if self.restoreLastSession,
           let savedLocal = UserDefaults.standard.string(forKey: Self.lastLocalPathKey),
           FileManager.default.fileExists(atPath: savedLocal) {
            self.localPath = savedLocal
        }

        loadSavedProfiles()
        refreshLocal()
    }

    public func zoomInTerminal() {
        terminalFontSize = min(24, terminalFontSize + 1)
    }

    public func zoomOutTerminal() {
        terminalFontSize = max(9, terminalFontSize - 1)
    }

    public func resetTerminalZoom() {
        terminalFontSize = 12.5
    }

    public func addTerminalSnippet(title: String, command: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !c.isEmpty else { return }
        terminalSnippets.append(TerminalSnippet(title: t, command: c))
    }

    public func removeTerminalSnippet(id: UUID) {
        terminalSnippets.removeAll { $0.id == id }
    }

    public func saveSessionStateForRestore() {
        UserDefaults.standard.set(localPath, forKey: Self.lastLocalPathKey)
        let openIDs = tabs.compactMap { $0.isConnected ? $0.profile?.id.uuidString : nil }
        UserDefaults.standard.set(openIDs, forKey: Self.lastOpenProfileIDsKey)
    }

    public func restorePreviousSessionIfNeeded() {
        guard restoreLastSession, !hasRestoredSession else { return }
        hasRestoredSession = true
        guard let savedIDs = UserDefaults.standard.stringArray(forKey: Self.lastOpenProfileIDsKey), !savedIDs.isEmpty else {
            return
        }
        let matchingProfiles = savedIDs.compactMap { raw in
            UUID(uuidString: raw).flatMap { id in profiles.first(where: { $0.id == id }) }
        }
        guard !matchingProfiles.isEmpty else { return }
        Task {
            for (idx, profile) in matchingProfiles.enumerated() {
                let sec = (profile.passwordSource == nil || profile.passwordSource?.provider == .localVault)
                    ? loadSecret(for: profile.id)
                    : ""
                await connect(profile: profile, secret: sec, inNewTab: idx > 0)
            }
        }
    }

    // MARK: - Active Tab Facade

    public var activeTab: RemoteSessionTab {
        tabs.first(where: { $0.id == activeTabID }) ?? tabs[0]
    }

    public var activeProfile: ConnectionProfile? { activeTab.profile }
    public var isConnected: Bool { activeTab.isConnected }
    public var isConnecting: Bool { activeTab.isConnecting }
    public var isConnectionLost: Bool { activeTab.connectionLost }
    public var remoteCapabilities: ProtocolCapabilities { activeTab.remoteCapabilities }
    public var remotePath: String {
        get { activeTab.remotePath }
        set { activeTab.remotePath = newValue }
    }
    public var remoteEntries: [FileEntry] { activeTab.remoteEntries }
    public var remoteSelection: Set<String> {
        get { activeTab.remoteSelection }
        set { activeTab.remoteSelection = newValue }
    }
    public var remoteLoading: Bool { activeTab.remoteLoading }
    public var isSyncWatching: Bool { activeTab.isSyncWatching }
    public var terminal: EmbeddedTerminalSession { activeTab.terminal }
    public var canOpenSSHTerminal: Bool { activeTab.canOpenSSHTerminal }
    public var selectedRemoteEntries: [FileEntry] { activeTab.selectedRemoteEntries }

    public var filteredLocalEntries: [FileEntry] {
        let q = localFilterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return localEntries }
        if localRecursiveSearch {
            return localRecursiveResults
        }
        return localEntries.filter { $0.name.lowercased().contains(q) }
    }

    public var filteredRemoteEntries: [FileEntry] {
        let q = remoteFilterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return remoteEntries }
        if remoteRecursiveSearch {
            return remoteRecursiveResults
        }
        return remoteEntries.filter { $0.name.lowercased().contains(q) }
    }

    public func runLocalRecursiveSearch() {
        let q = localFilterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard localRecursiveSearch, !q.isEmpty else {
            localRecursiveResults = []
            return
        }
        let rootURL = URL(fileURLWithPath: localPath, isDirectory: true)
        let includeHidden = showHiddenFiles
        var matches: [FileEntry] = []
        if let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
            options: includeHidden ? [] : [.skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                if url.lastPathComponent.lowercased().contains(q) {
                    let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey])
                    matches.append(FileEntry(
                        name: url.path.replacingOccurrences(of: localPath + "/", with: ""),
                        path: url.path,
                        isDirectory: vals?.isDirectory ?? false,
                        size: Int64(vals?.fileSize ?? 0),
                        modifiedDate: vals?.contentModificationDate,
                        createdDate: vals?.creationDate
                    ))
                    if matches.count >= 250 { break }
                }
            }
        }
        localRecursiveResults = matches
    }

    public func runRemoteRecursiveSearch() async {
        let q = remoteFilterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tab = activeTab
        guard remoteRecursiveSearch, !q.isEmpty, let client = tab.client, tab.isConnected else {
            remoteRecursiveResults = []
            return
        }
        var results: [FileEntry] = []
        var queue: [(path: String, depth: Int)] = [(tab.remotePath, 0)]
        while !queue.isEmpty && results.count < 200 {
            let (dir, depth) = queue.removeFirst()
            guard let items = try? await client.listDirectory(at: dir) else { continue }
            for item in items {
                if !showHiddenFiles && item.isHidden { continue }
                if item.name.lowercased().contains(q) {
                    results.append(item)
                }
                if item.isDirectory && depth < 3 {
                    queue.append((item.path, depth + 1))
                }
            }
        }
        remoteRecursiveResults = results
    }

    public var currentRemoteFavorites: [String] {
        activeTab.profile?.favoriteRemotePaths ?? []
    }

    public func toggleFavoriteRemotePath() {
        guard var profile = activeTab.profile else { return }
        let path = PathUtilities.normalizeRemotePath(activeTab.remotePath)
        if let idx = profile.favoriteRemotePaths.firstIndex(of: path) {
            profile.favoriteRemotePaths.remove(at: idx)
        } else {
            profile.favoriteRemotePaths.append(path)
        }
        activeTab.profile = profile
        if profiles.contains(where: { $0.id == profile.id }) {
            saveProfile(profile, secret: nil)
        }
    }

    public func reconnectActiveTab() async {
        guard let profile = activeTab.profile else { return }
        let secret = activeTab.activeSecret
        await connect(profile: profile, secret: secret, inNewTab: false, skipHostKeyCheck: true)
    }

    public func checkForUpdatesOnLaunch() {
        guard !hasCheckedStartupUpdate else { return }
        hasCheckedStartupUpdate = true
        Task { [weak self] in
            guard let self else { return }
            let shouldNotify = await self.updater.checkForUpdates(silent: true)
            if shouldNotify, case .updateAvailable(let version) = self.updater.state {
                self.log("New NiscalaSCP update available: v\(version)")
                self.showUpdateSheet = true
            }
        }
    }

    public func toggleFilterForActivePane() {
        if activePane == .local {
            showLocalFilter.toggle()
            if !showLocalFilter { localFilterText = "" }
        } else {
            showRemoteFilter.toggle()
            if !showRemoteFilter { remoteFilterText = "" }
        }
    }

    // MARK: - Multi-Tab Management

    @discardableResult
    public func addNewTab(openConnectionSheet: Bool = true) -> RemoteSessionTab {
        if openConnectionSheet {
            selectHostsTab(openNewHostForm: true)
            return activeTab
        }
        let newTab = RemoteSessionTab()
        tabs.append(newTab)
        activeTabID = newTab.id
        isHostsTabActive = false
        newTab.terminal.startLocalShell(directory: localPath)
        return newTab
    }

    public func selectHostsTab(openNewHostForm: Bool = false) {
        isHostsTabActive = true
        if openNewHostForm {
            hostsTabShouldOpenNewForm = true
        }
    }

    public func selectTab(id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        activeTabID = id
        isHostsTabActive = false
        let tab = activeTab
        if !tab.terminal.isRunning {
            tab.terminal.startLocalShell(directory: localPath)
        }
    }

    public func updateProfileIcon(profileID: UUID, icon: HostDeviceIcon, customIconPath: String? = nil) {
        guard var profile = profiles.first(where: { $0.id == profileID }) else { return }
        profile.deviceIcon = icon
        if icon == .custom {
            profile.customIconPath = customIconPath
        } else if customIconPath == nil {
            profile.customIconPath = nil
        }
        if let updated = try? profileStore.upsert(profile) {
            profiles = updated
        }
        for tab in tabs where tab.profile?.id == profileID {
            tab.profile?.deviceIcon = icon
            tab.profile?.customIconPath = profile.customIconPath
        }
    }

    public func selectTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        selectTab(id: tabs[index].id)
    }

    public func closeTab(id: UUID) async {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let closing = tabs[idx]

        if tabs.count == 1 {
            await closing.disconnect(restartLocalTerminalAt: localPath)
            log("Reset tab.")
            return
        }

        await closing.disconnect(restartLocalTerminalAt: nil)
        tabs.remove(at: idx)

        if activeTabID == id {
            let nextIdx = min(idx, tabs.count - 1)
            activeTabID = tabs[nextIdx].id
        }
        log("Closed tab '\(closing.title)'.")
    }

    // MARK: - Computed Status

    public var runningTransfer: TransferItem? {
        transferQueue.first { $0.status == .running }
    }

    public var existingGroups: [String] {
        let unique = Set(profiles.map { $0.group.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        return unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: - Logging

    public func log(_ message: String, level: String = "INFO") {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 500 {
            logs.removeFirst(logs.count - 500)
        }
    }

    // MARK: - Profiles & Encrypted Local Vault

    public func loadSavedProfiles() {
        do {
            profiles = try profileStore.loadProfiles()
        } catch {
            log("Failed to load profiles: \(error.localizedDescription)", level: "WARN")
        }
    }

    public func saveProfile(_ profile: ConnectionProfile, secret: String?) {
        do {
            profiles = try profileStore.upsert(profile)
            if let secret, !secret.isEmpty {
                try vault.saveSecret(secret, for: profile.id)
            }
            log("Saved profile '\(profile.displayTitle)'")
        } catch {
            errorMessage = error.localizedDescription
            log("Failed to save profile: \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func deleteProfile(_ profile: ConnectionProfile) {
        do {
            profiles = try profileStore.delete(id: profile.id)
            vault.deleteSecret(for: profile.id)
            log("Deleted profile '\(profile.displayTitle)'")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func duplicateProfile(_ profile: ConnectionProfile) -> ConnectionProfile? {
        var copy = profile
        copy.id = UUID()
        copy.name = "\(profile.displayTitle) (Copy)"
        copy.lastConnectedAt = nil
        do {
            profiles = try profileStore.upsert(copy)
            if (profile.passwordSource == nil || profile.passwordSource?.provider == .localVault),
               let savedSecret = vault.loadSecret(for: profile.id),
               !savedSecret.isEmpty {
                try? vault.saveSecret(savedSecret, for: copy.id)
            }
            log("Duplicated profile '\(profile.displayTitle)' → '\(copy.displayTitle)'")
            return copy
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func loadSecret(for profileID: UUID) -> String {
        vault.loadSecret(for: profileID) ?? ""
    }

    public func isDuplicateProfile(_ candidate: ConnectionProfile) -> Bool {
        profiles.contains { $0.isSameImportTarget(as: candidate) }
    }

    @discardableResult
    public func commitImportedSessions(
        _ items: [ImportedSession],
        includeSecrets: Bool,
        groupOverride: String? = nil,
        overwriteDuplicates: Bool = false
    ) -> ImportOutcome {
        let trimmedGroup = groupOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var outcome = ImportOutcome()

        for item in items {
            var profile = item.profile
            if !trimmedGroup.isEmpty {
                profile.group = trimmedGroup
            }

            if let existing = profiles.first(where: { $0.isSameImportTarget(as: profile) }) {
                if overwriteDuplicates {
                    profile.id = existing.id
                } else {
                    outcome.skipped += 1
                    continue
                }
            }

            do {
                profiles = try profileStore.upsert(profile)
                outcome.imported += 1
                if item.needsKeyFile { outcome.needKeyFile.append(profile.displayTitle) }
            } catch {
                outcome.failed += 1
                outcome.failureReason = error.localizedDescription
                log("Failed to import \(profile.displayTitle): \(error.localizedDescription)", level: "ERROR")
                continue
            }

            if includeSecrets, let sec = item.secret, !sec.isEmpty {
                do {
                    try vault.saveSecret(sec, for: profile.id)
                    outcome.passwordsSaved += 1
                } catch {
                    outcome.passwordsFailed += 1
                    log("Failed to save the password for \(profile.displayTitle): \(error.localizedDescription)", level: "ERROR")
                }
            }
        }

        if outcome.imported > 0 {
            log("Imported \(outcome.imported) session(s)\(outcome.skipped > 0 ? ", skipped \(outcome.skipped) duplicate(s)" : "")")
        }
        return outcome
    }

    public func exportProfilesJSON() -> Data? {
        try? SessionImporter.exportProfilesToJSON(profiles)
    }

    public func exportProfilesSSHConfig() -> String {
        SessionImporter.exportProfilesToSSHConfig(profiles)
    }

    @discardableResult
    public func importSSHConfig() -> Int {
        let imported = SSHConfigImporter.loadDefaultSSHConfig()
        guard !imported.isEmpty else {
            log("No hosts found in ~/.ssh/config", level: "WARN")
            return 0
        }
        var addedCount = 0
        for candidate in imported {
            let exists = profiles.contains {
                $0.protocolType == .sftp && $0.name == candidate.name && $0.host == candidate.host
            }
            if !exists {
                do {
                    profiles = try profileStore.upsert(candidate)
                    addedCount += 1
                } catch {
                    log("Failed to import \(candidate.name): \(error.localizedDescription)", level: "ERROR")
                }
            }
        }
        log("Imported \(addedCount) SSH host(s) from ~/.ssh/config")
        return addedCount
    }

    // MARK: - External Password Manager Resolution (In-Memory Only)

    public func resolveSecret(for profile: ConnectionProfile, fallbackSecret: String) async throws -> String {
        guard let source = profile.passwordSource, source.provider != .localVault else {
            return fallbackSecret
        }
        let bwToken = bitwardenSessionToken
        let kpMaster = source.databasePath.flatMap { keepassMasterPasswords[$0] }
        return try await Task.detached(priority: .userInitiated) {
            try PasswordManagerResolver.resolve(
                reference: source,
                bitwardenSession: bwToken,
                keepassMasterPassword: kpMaster
            )
        }.value
    }

    public func unlockPasswordManager(
        provider: PasswordManagerProvider,
        databasePath: String?,
        masterPassword: String
    ) async throws {
        switch provider {
        case .bitwarden:
            let token = try await Task.detached(priority: .userInitiated) {
                try PasswordManagerResolver.unlockBitwarden(masterPassword: masterPassword)
            }.value
            self.bitwardenSessionToken = token
            log("Unlocked Bitwarden CLI session (stored in RAM only)")
        case .keepassXC:
            if let db = databasePath, !db.isEmpty {
                self.keepassMasterPasswords[db] = masterPassword
                log("Cached KeePassXC master password in RAM for current session")
            }
        default:
            break
        }
    }

    public func testPasswordManagerFetch(reference: PasswordManagerReference) async throws -> Int {
        let bwToken = bitwardenSessionToken
        let kpMaster = reference.databasePath.flatMap { keepassMasterPasswords[$0] }
        let secret = try await Task.detached(priority: .userInitiated) {
            try PasswordManagerResolver.resolve(
                reference: reference,
                bitwardenSession: bwToken,
                keepassMasterPassword: kpMaster
            )
        }.value
        return secret.count
    }

    public func searchPasswordManagerItems(
        provider: PasswordManagerProvider,
        query: String
    ) async throws -> [PasswordManagerItemSummary] {
        let bwToken = bitwardenSessionToken
        return try await Task.detached(priority: .userInitiated) {
            try PasswordManagerResolver.searchItems(
                provider: provider,
                query: query,
                bitwardenSession: bwToken
            )
        }.value
    }

    // MARK: - Connection Lifecycle (with SSH Host Key Verification)

    public func presentError(_ message: String) {
        // Avoid stacking/re-presenting repeated alerts while one is already displayed.
        if errorMessage == message { return }
        errorMessage = message
    }

    public func connect(profile: ConnectionProfile, secret: String, inNewTab: Bool? = nil, skipHostKeyCheck: Bool = false) async {
        // Prevent duplicate concurrent connects to the same host (e.g. impatient double-clicks).
        guard connectingProfileID != profile.id else { return }
        connectingProfileID = profile.id
        connectingStatusMessage = "Connecting to \(profile.displayTitle) (\(profile.protocolType.displayName))…"

        // Clear connecting state on early exits (PM error, host-key prompt, etc.)
        var handedOffToTab = false
        defer {
            if !handedOffToTab {
                connectingProfileID = nil
                connectingStatusMessage = nil
            }
        }

        // Resolve dynamic secret from external password manager if configured
        var resolvedSecret = secret
        if let source = profile.passwordSource, source.provider != .localVault, resolvedSecret.isEmpty {
            connectingStatusMessage = "Fetching credentials for \(profile.displayTitle) from \(source.provider.displayName)…"
            log("Fetching secret for \(profile.displayTitle) from \(source.provider.displayName)...")
            do {
                resolvedSecret = try await resolveSecret(for: profile, fallbackSecret: secret)
            } catch let pmError as PasswordManagerError {
                if case let .vaultLocked(provider, dbPath) = pmError {
                    pendingVaultUnlockPrompt = PendingVaultUnlockPrompt(
                        provider: provider,
                        databasePath: dbPath
                    ) { [weak self] in
                        await self?.connect(profile: profile, secret: "", inNewTab: inNewTab, skipHostKeyCheck: skipHostKeyCheck)
                    }
                    return
                }
                presentError(pmError.localizedDescription)
                log("Password Manager error: \(pmError.localizedDescription)", level: "ERROR")
                return
            } catch {
                presentError(error.localizedDescription)
                log("Password Manager error: \(error.localizedDescription)", level: "ERROR")
                return
            }
        }

        // Verify SSH host key fingerprint before authenticating
        if !skipHostKeyCheck && (profile.protocolType == .sftp || profile.protocolType == .scp) {
            connectingStatusMessage = "Verifying host key for \(profile.host)…"
            let host = profile.host
            let port = profile.port
            do {
                let probed = try await Task.detached(priority: .userInitiated) {
                    try SSHKnownHostsManager.probeHostKey(host: host, port: port)
                }.value
                let verification = knownHosts.verify(info: probed)
                switch verification {
                case .matched:
                    break
                case .unknown, .mismatched:
                    pendingHostKeyPrompt = PendingHostKeyPrompt(
                        result: verification,
                        profile: profile,
                        secret: resolvedSecret,
                        inNewTab: inNewTab
                    )
                    return
                }
            } catch {
                // Let normal connection report the detailed error if probe fails
                log("Host key probe note: \(error.localizedDescription)", level: "WARN")
            }
        }

        let shouldOpenNewTab = inNewTab ?? activeTab.isConnected
        let targetTab: RemoteSessionTab
        if shouldOpenNewTab {
            targetTab = addNewTab(openConnectionSheet: false)
        } else {
            targetTab = activeTab
            isHostsTabActive = false
            await targetTab.disconnect(restartLocalTerminalAt: nil)
        }

        handedOffToTab = true
        targetTab.profile = profile
        targetTab.isConnecting = true
        connectingProfileID = profile.id
        connectingStatusMessage = "Connecting to \(profile.displayTitle) (\(profile.protocolType.displayName))…"
        errorMessage = nil
        log("Connecting to \(profile.displayTitle) via \(profile.protocolType.displayName)...")

        let client = ClientFactory.makeClient(
            profile: profile,
            credentials: ConnectionCredentials(secret: resolvedSecret)
        )

        do {
            try await client.connect()
            targetTab.client = client
            targetTab.profile = profile
            targetTab.activeSecret = resolvedSecret
            targetTab.remoteCapabilities = client.capabilities
            targetTab.isConnected = true
            targetTab.isConnecting = false
            targetTab.connectionLost = false
            connectingProfileID = nil
            connectingStatusMessage = nil
            targetTab.remotePath = await client.currentDirectory
            targetTab.startKeepAlive()

            if !profile.initialLocalPath.isEmpty,
               FileManager.default.fileExists(atPath: profile.initialLocalPath) {
                self.localPath = profile.initialLocalPath
                refreshLocal()
            }

            log("Connected to \(profile.displayTitle) (remote path: \(targetTab.remotePath))")
            // Record lastConnectedAt for saved profiles
            if var saved = profiles.first(where: { $0.id == profile.id }) {
                saved.lastConnectedAt = Date()
                if let updated = try? profileStore.upsert(saved) {
                    profiles = updated
                }
            }
            await refreshRemote(for: targetTab)
            if profile.protocolType == .sftp || profile.protocolType == .scp || profile.protocolType == .ssh {
                showBottomDrawer = true
                bottomDrawerTab = .terminal
                targetTab.terminal.startRemoteSSH(profile: profile, remotePath: targetTab.remotePath, secret: resolvedSecret)
            }
        } catch {
            targetTab.isConnecting = false
            targetTab.isConnected = false
            targetTab.client = nil
            targetTab.profile = nil
            targetTab.activeSecret = ""
            targetTab.remoteCapabilities = []
            targetTab.remotePath = "/"
            connectingProfileID = nil
            connectingStatusMessage = nil
            if shouldOpenNewTab && tabs.count > 1, let idx = tabs.firstIndex(where: { $0.id == targetTab.id }) {
                targetTab.terminateImmediately()
                tabs.remove(at: idx)
                if activeTabID == targetTab.id {
                    activeTabID = tabs[min(idx, tabs.count - 1)].id
                }
                isHostsTabActive = true
            }
            presentError(error.localizedDescription)
            log("Connection failed: \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func trustHostKeyAndConnect(_ prompt: PendingHostKeyPrompt) async {
        switch prompt.result {
        case .unknown(let info), .mismatched(_, let info):
            do {
                try knownHosts.trust(info: info)
                log("Trusted SSH host key for \(info.hostKeyIdentifier) (\(info.sha256Fingerprint))")
            } catch {
                log("Failed to save known host: \(error.localizedDescription)", level: "WARN")
            }
        case .matched:
            break
        }
        pendingHostKeyPrompt = nil
        await connect(profile: prompt.profile, secret: prompt.secret, inNewTab: prompt.inNewTab, skipHostKeyCheck: true)
    }

    public func disconnect() async {
        await activeTab.disconnect(restartLocalTerminalAt: localPath)
        log("Disconnected.")
    }

    public var activeConnectedTabCount: Int {
        tabs.filter { $0.isConnected || $0.isConnecting }.count
    }

    public func requestCloseTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if tab.isConnected || tab.isConnecting {
            pendingCloseSession = .closeTab(id: id, title: tab.title)
        } else {
            Task { await closeTab(id: id) }
        }
    }

    public func requestDisconnectActive() {
        let tab = activeTab
        if tab.isConnected || tab.isConnecting {
            pendingCloseSession = .disconnectActive(title: tab.title)
        }
    }

    public func confirmCloseSession(_ pending: PendingCloseSession) async {
        pendingCloseSession = nil
        switch pending {
        case .closeTab(let id, _):
            await closeTab(id: id)
        case .disconnectActive:
            await disconnect()
        }
    }

    public func terminateAllSessionsSync() {
        saveSessionStateForRestore()
        bitwardenSessionToken = nil
        keepassMasterPasswords.removeAll()
        tftpServer.stop()
        isTFTPServerRunning = false
        dhcpServer.stop()
        isDHCPServerRunning = false
        syslogServer.stop()
        isSyslogServerRunning = false
        for (_, task) in runningTasks {
            task.cancel()
        }
        runningTasks.removeAll()
        for tab in tabs {
            tab.terminateImmediately()
        }
    }

    // MARK: - Built-in TFTP Server & TFTP GET by Filename

    public func startTFTPServer() {
        let rootURL = URL(fileURLWithPath: tftpServerRootPath.isEmpty ? localPath : tftpServerRootPath)
        let port = UInt16(clamping: max(1, min(65535, tftpServerPort)))
        let config = TFTPServerConfig(
            rootDirectory: rootURL,
            port: port,
            allowWrite: tftpServerAllowWrite
        )
        do {
            try tftpServer.start(config: config) { [weak self] event in
                Task { @MainActor in
                    guard let self else { return }
                    self.tftpServerEvents.append(event)
                    if self.tftpServerEvents.count > 200 {
                        self.tftpServerEvents.removeFirst(self.tftpServerEvents.count - 200)
                    }
                    self.log("TFTP Server [\(event.direction)] \(event.clientIP) \(event.filename): \(event.status)", level: event.isError ? "WARN" : "INFO")
                }
            }
            isTFTPServerRunning = true
            tftpBoundPort = tftpServer.boundPort
            log("Built-in TFTP Server started on UDP :\(tftpBoundPort) (root: \(rootURL.path))")
        } catch {
            errorMessage = error.localizedDescription
            log("TFTP Server start failed: \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func stopTFTPServer() {
        tftpServer.stop()
        isTFTPServerRunning = false
        log("Built-in TFTP Server stopped.")
    }

    // MARK: - Built-in DHCP Server

    public func startDHCPServer() {
        let port = UInt16(clamping: max(1, min(65535, dhcpListenPort)))
        let dnsList = dhcpDNS
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
        let config = DHCPServerConfig(
            serverIP: dhcpServerIP.trimmingCharacters(in: .whitespacesAndNewlines),
            listenPort: port,
            replyPort: 68,
            poolStart: dhcpPoolStart.trimmingCharacters(in: .whitespacesAndNewlines),
            poolEnd: dhcpPoolEnd.trimmingCharacters(in: .whitespacesAndNewlines),
            subnetMask: dhcpSubnetMask.trimmingCharacters(in: .whitespacesAndNewlines),
            router: dhcpRouter.trimmingCharacters(in: .whitespacesAndNewlines),
            dnsServers: dnsList,
            leaseSeconds: UInt32(max(60, min(86400 * 30, dhcpLeaseSeconds))),
            bootServer: dhcpEnablePXE ? dhcpBootServer.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            bootFilename: dhcpEnablePXE ? dhcpBootFilename.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            staticReservations: dhcpStaticReservations
        )
        do {
            try dhcpServer.start(config: config) { [weak self] event, leases in
                Task { @MainActor in
                    guard let self else { return }
                    self.dhcpLeases = leases
                    self.dhcpEvents.append(event)
                    if self.dhcpEvents.count > 500 {
                        self.dhcpEvents.removeFirst(self.dhcpEvents.count - 500)
                    }
                    self.log("DHCP [\(event.messageType)] \(event.macAddress) -> \(event.ipAddress): \(event.detail)")
                }
            }
            isDHCPServerRunning = true
            dhcpBoundPort = dhcpServer.boundPort
            log("Built-in DHCP Server started on UDP :\(dhcpBoundPort) (pool \(config.poolStart)–\(config.poolEnd))")
        } catch {
            errorMessage = error.localizedDescription
            log("DHCP Server start failed: \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func stopDHCPServer() {
        dhcpServer.stop()
        isDHCPServerRunning = false
        log("Built-in DHCP Server stopped.")
    }

    // MARK: - Built-in Syslog Receiver

    public func startSyslogServer() {
        let port = UInt16(clamping: max(1, min(65535, syslogListenPort)))
        do {
            try syslogServer.start(port: port) { [weak self] msg in
                Task { @MainActor in
                    guard let self, !self.syslogPaused else { return }
                    self.syslogMessages.append(msg)
                    if self.syslogMessages.count > 1000 {
                        self.syslogMessages.removeFirst(self.syslogMessages.count - 1000)
                    }
                }
            }
            isSyslogServerRunning = true
            syslogBoundPort = syslogServer.boundPort
            log("Syslog Receiver started on UDP :\(syslogBoundPort)")
        } catch {
            errorMessage = error.localizedDescription
            log("Syslog Receiver start failed: \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func stopSyslogServer() {
        syslogServer.stop()
        isSyslogServerRunning = false
        log("Syslog Receiver stopped.")
    }

    // MARK: - Wake-on-LAN & SSH Public Key Deploy

    public func wakeHost(mac: String, broadcast: String = "255.255.255.255", port: UInt16 = 9) {
        do {
            try WakeOnLAN.send(mac: mac, broadcastAddress: broadcast, port: port)
            infoBannerMessage = "Sent Wake-on-LAN Magic Packet to \(mac)"
            log("Sent Wake-on-LAN packet to \(mac) via \(broadcast):\(port)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deploySSHPublicKey(_ rawPublicKey: String) async throws {
        guard let validKey = SSHKeyManager.validatePublicKey(rawPublicKey) else {
            throw SSHKeyManagerError.invalidPublicKey
        }
        guard let client = activeTab.client, activeTab.isConnected else {
            throw MacSCPError.notConnected
        }
        let quotedKey = PathUtilities.posixShellQuote(validKey)
        let cmd = "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && (grep -qxF \(quotedKey) ~/.ssh/authorized_keys || printf '%s\\n' \(quotedKey) >> ~/.ssh/authorized_keys)"
        _ = try await client.executeShellCommand(cmd)
        log("Deployed SSH public key to \(activeTab.title)")
    }

    public func downloadDirectSCP(remotePath: String) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected else { return }
        let cleaned = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let fileName = URL(fileURLWithPath: cleaned).lastPathComponent
        let safeFileName = fileName.isEmpty || fileName == "/" ? "scp-download.bin" : fileName
        let localURL = URL(fileURLWithPath: localPath, isDirectory: true).appendingPathComponent(safeFileName)
        let item = TransferItem(direction: .download, fileName: safeFileName, localURL: localURL, remotePath: cleaned)
        transferContexts[item.id] = QueuedTransferContext(tabID: tab.id, client: client)
        transferQueue.append(item)
        scheduleQueueWorkers()
    }

    public func downloadTFTPByFilename(_ filename: String) {
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let remoteFullPath = PathUtilities.joinRemotePath(activeTab.remotePath, trimmed)
        let syntheticEntry = FileEntry(
            name: PathUtilities.lastPathComponent(remoteFullPath),
            path: remoteFullPath,
            isDirectory: false
        )
        downloadRemoteEntries([syntheticEntry])
    }

    // MARK: - Local Filesystem & Quick Look

    public func refreshLocal() {
        localLoading = true
        let targetPath = localPath
        let includeHidden = showHiddenFiles

        do {
            let url = URL(fileURLWithPath: targetPath, isDirectory: true)
            let keys: [URLResourceKey] = [
                .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
                .contentModificationDateKey, .creationDateKey
            ]
            let contents = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: includeHidden ? [] : [.skipsHiddenFiles]
            )

            let items: [FileEntry] = contents.compactMap { itemURL in
                let values = try? itemURL.resourceValues(forKeys: Set(keys))
                let attrs = try? FileManager.default.attributesOfItem(atPath: itemURL.path)
                let perms = (attrs?[.posixPermissions] as? NSNumber)?.uint16Value
                let ownerName = attrs?[.ownerAccountName] as? String
                let groupName = attrs?[.groupOwnerAccountName] as? String
                return FileEntry(
                    name: itemURL.lastPathComponent,
                    path: itemURL.path,
                    isDirectory: values?.isDirectory ?? false,
                    isSymlink: values?.isSymbolicLink ?? false,
                    size: Int64(values?.fileSize ?? 0),
                    modifiedDate: values?.contentModificationDate,
                    createdDate: values?.creationDate,
                    permissions: perms,
                    owner: ownerName,
                    group: groupName
                )
            }
            localEntries = items
            localSelection.removeAll()
        } catch {
            errorMessage = "Local folder error: \(error.localizedDescription)"
            log("Local list failed: \(error.localizedDescription)", level: "ERROR")
        }
        localLoading = false
    }

    public func navigateLocal(to path: String) {
        let expanded = NSString(string: path).expandingTildeInPath
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
            localPath = expanded
            refreshLocal()
        } else {
            errorMessage = "Local directory not found: \(expanded)"
        }
    }

    public func navigateLocalUp() {
        let parent = URL(fileURLWithPath: localPath).deletingLastPathComponent().path
        navigateLocal(to: parent)
    }

    public func quickLookSelectedFile() {
        if activePane == .remote, let first = selectedRemoteEntries.first, !first.isDirectory {
            quickLookRemoteFile(first)
            return
        }
        quickLookSelectedLocalFile()
    }

    public func quickLookSelectedLocalFile() {
        guard let first = selectedLocalEntries.first else { return }
        launchQuickLook(path: first.path)
    }

    public func quickLookRemoteFile(_ entry: FileEntry) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected, !entry.isDirectory else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let previewDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("NiscalaSCP-QuickLook", isDirectory: true)
                try FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
                let localTemp = previewDir.appendingPathComponent(entry.name)
                self.log("Downloading '\(entry.name)' for Quick Look...")
                try await client.download(remotePath: entry.path, localURL: localTemp) { _ in }
                self.launchQuickLook(path: localTemp.path)
            } catch {
                self.errorMessage = "Quick Look failed: \(error.localizedDescription)"
            }
        }
    }

    private func launchQuickLook(path: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        proc.arguments = ["-p", path]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
    }

    // MARK: - Side-by-Side Diff (Local vs Remote)

    public func compareSelectedFiles() {
        guard let local = selectedLocalEntries.first(where: { !$0.isDirectory }),
              let remote = selectedRemoteEntries.first(where: { !$0.isDirectory }) else {
            errorMessage = "Select one file in Local and one file in Remote to compare."
            return
        }
        compareFiles(localEntry: local, remoteEntry: remote)
    }

    public func compareRemoteWithMatchingLocal(_ remoteEntry: FileEntry) {
        if let local = selectedLocalEntries.first(where: { !$0.isDirectory })
            ?? localEntries.first(where: { !$0.isDirectory && $0.name == remoteEntry.name }) {
            compareFiles(localEntry: local, remoteEntry: remoteEntry)
        } else {
            errorMessage = "No matching '\(remoteEntry.name)' found in Local pane. Select a local file to compare."
        }
    }

    public func compareLocalWithMatchingRemote(_ localEntry: FileEntry) {
        if let remote = selectedRemoteEntries.first(where: { !$0.isDirectory })
            ?? remoteEntries.first(where: { !$0.isDirectory && $0.name == localEntry.name }) {
            compareFiles(localEntry: localEntry, remoteEntry: remote)
        } else {
            errorMessage = "No matching '\(localEntry.name)' found in Remote pane. Select a remote file to compare."
        }
    }

    public func compareFiles(localEntry: FileEntry, remoteEntry: FileEntry) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let localText = try String(contentsOfFile: localEntry.path, encoding: .utf8)
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("NiscalaSCP-Diff-\(UUID().uuidString)-\(remoteEntry.name)")
                defer { try? FileManager.default.removeItem(at: tempURL) }
                try await client.download(remotePath: remoteEntry.path, localURL: tempURL) { _ in }
                let remoteText = try String(contentsOf: tempURL, encoding: .utf8)
                let diff = LineDiffEngine.diff(left: localText, right: remoteText)
                self.pendingFileDiff = PendingFileDiff(localEntry: localEntry, remoteEntry: remoteEntry, diff: diff)
            } catch {
                self.errorMessage = "Compare failed (text/UTF-8 files only): \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Remote Archive, Folder Size, Clipboard & S3 Pre-signed URLs

    public func compressRemoteEntries(_ entries: [FileEntry], format: String) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected, !entries.isEmpty else { return }
        let parentDir = tab.remotePath
        let baseName = entries.count == 1 ? entries[0].name : "archive"
        let archiveName = format == "zip" ? "\(baseName).zip" : "\(baseName).tar.gz"
        let quotedParent = PathUtilities.posixShellQuote(parentDir)
        let quotedArchive = PathUtilities.posixShellQuote(archiveName)
        let quotedNames = entries.map { PathUtilities.posixShellQuote($0.name) }.joined(separator: " ")

        let cmd = format == "zip"
            ? "cd \(quotedParent) && zip -r \(quotedArchive) \(quotedNames) 2>&1"
            : "cd \(quotedParent) && tar -czvf \(quotedArchive) \(quotedNames) 2>&1"

        let activity = ArchiveActivityItem(
            kind: .compress,
            archiveName: archiveName,
            remotePath: parentDir,
            detail: "\(entries.count) item(s) • \(format == "zip" ? "zip" : "tar.gz")",
            totalItems: entries.count
        )
        archiveActivities.append(activity)
        if !showBottomDrawer {
            showBottomDrawer = true
            bottomDrawerTab = .activity
        } else if bottomDrawerTab != .terminal {
            bottomDrawerTab = .activity
        }

        Task { [weak self] in
            guard let self else { return }

            // Count exact total files/folders to compress for accurate 0% -> 100% progress
            if let countOut = try? await client.executeShellCommand("cd \(quotedParent) && find \(quotedNames) 2>/dev/null | wc -l"),
               let count = Int(countOut.trimmingCharacters(in: .whitespacesAndNewlines)),
               count > 0,
               let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }) {
                self.archiveActivities[idx].totalItems = count
            }

            do {
                self.log("Compressing \(entries.count) item(s) to \(archiveName)...")
                _ = try await client.executeShellCommand(cmd) { [weak self] chunk in
                    let newlineCount = chunk.utf8.filter { $0 == 0x0A }.count
                    guard newlineCount > 0 else { return }
                    Task { @MainActor [weak self] in
                        guard let self,
                              let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }),
                              self.archiveActivities[idx].status == .running else { return }
                        self.archiveActivities[idx].itemsProcessed += newlineCount
                    }
                }
                if let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }) {
                    self.archiveActivities[idx].itemsProcessed = self.archiveActivities[idx].totalItems
                    self.archiveActivities[idx].status = .completed
                    self.archiveActivities[idx].finishedAt = Date()
                }
                self.log("Created archive \(archiveName)")
                await self.refreshRemote()
            } catch {
                if let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }) {
                    self.archiveActivities[idx].status = .failed(error.localizedDescription)
                    self.archiveActivities[idx].finishedAt = Date()
                }
                self.errorMessage = "Compress failed: \(error.localizedDescription)"
            }
        }
    }

    public func extractRemoteArchive(_ entry: FileEntry) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected, !entry.isDirectory else { return }
        let parentDir = tab.remotePath
        let quotedParent = PathUtilities.posixShellQuote(parentDir)
        let quotedFile = PathUtilities.posixShellQuote(entry.name)
        let lower = entry.name.lowercased()

        let cmd: String
        let formatLabel: String
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
            cmd = "cd \(quotedParent) && tar -xzf \(quotedFile)"
            formatLabel = "tar.gz"
        } else if lower.hasSuffix(".tar.bz2") {
            cmd = "cd \(quotedParent) && tar -xjf \(quotedFile)"
            formatLabel = "tar.bz2"
        } else if lower.hasSuffix(".tar.xz") {
            cmd = "cd \(quotedParent) && tar -xJf \(quotedFile)"
            formatLabel = "tar.xz"
        } else if lower.hasSuffix(".tar") {
            cmd = "cd \(quotedParent) && tar -xf \(quotedFile)"
            formatLabel = "tar"
        } else if lower.hasSuffix(".zip") {
            cmd = "cd \(quotedParent) && unzip -o \(quotedFile)"
            formatLabel = "zip"
        } else {
            errorMessage = "Unsupported archive format: \(entry.name)"
            return
        }

        let activity = ArchiveActivityItem(
            kind: .extract,
            archiveName: entry.name,
            remotePath: parentDir,
            detail: formatLabel
        )
        archiveActivities.append(activity)
        if !showBottomDrawer {
            showBottomDrawer = true
            bottomDrawerTab = .activity
        } else if bottomDrawerTab != .terminal {
            bottomDrawerTab = .activity
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                self.log("Extracting \(entry.name)...")
                _ = try await client.executeShellCommand(cmd)
                if let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }) {
                    self.archiveActivities[idx].status = .completed
                    self.archiveActivities[idx].finishedAt = Date()
                }
                self.log("Extracted \(entry.name)")
                await self.refreshRemote()
            } catch {
                if let idx = self.archiveActivities.firstIndex(where: { $0.id == activity.id }) {
                    self.archiveActivities[idx].status = .failed(error.localizedDescription)
                    self.archiveActivities[idx].finishedAt = Date()
                }
                self.errorMessage = "Extract failed: \(error.localizedDescription)"
            }
        }
    }

    public func calculateRemoteFolderSize(_ entry: FileEntry) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected else { return }
        let quoted = PathUtilities.posixShellQuote(entry.path)
        Task { [weak self] in
            guard let self else { return }
            do {
                let output = try await client.executeShellCommand("du -sh \(quoted)")
                let sizeToken = output.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? output.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = "Size of '\(entry.name)': \(sizeToken)"
                self.infoBannerMessage = msg
                self.log(msg)
            } catch {
                self.errorMessage = "Calculate size failed: \(error.localizedDescription)"
            }
        }
    }

    public func copyPathToClipboard(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        log("Copied path: \(path)")
    }

    public func copySCPCommand(for entry: FileEntry) {
        guard let profile = activeProfile else { return }
        let userPart = profile.username.isEmpty ? "" : "\(profile.username)@"
        let portFlag = profile.port != 22 ? "-P \(profile.port) " : ""
        let recFlag = entry.isDirectory ? "-r " : ""
        let quotedPath = PathUtilities.posixShellQuote(entry.path)
        let cmd = "scp \(portFlag)\(recFlag)\(userPart)\(profile.host):\(quotedPath) ."
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        log("Copied SCP command: \(cmd)")
    }

    public func copyS3PresignedURL(for entry: FileEntry, expiresInSeconds: Int) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected, !entry.isDirectory else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                if let url = try await client.generatePresignedURL(remotePath: entry.path, expiresInSeconds: expiresInSeconds) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    let hrs = expiresInSeconds / 3600
                    let msg = "Copied S3 Pre-signed URL for '\(entry.name)' (valid \(hrs)h)"
                    self.infoBannerMessage = msg
                    self.log(msg)
                }
            } catch {
                self.errorMessage = "Pre-signed URL failed: \(error.localizedDescription)"
            }
        }
    }

    public func copyFinderURLsToLocal(_ urls: [URL]) {
        let destDir = URL(fileURLWithPath: localPath, isDirectory: true)
        for src in urls {
            let dst = destDir.appendingPathComponent(src.lastPathComponent)
            if src.standardizedFileURL == dst.standardizedFileURL { continue }
            do {
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: src, to: dst)
                log("Copied '\(src.lastPathComponent)' to \(localPath)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        refreshLocal()
    }

    // MARK: - Remote Filesystem

    public func refreshRemote(for specificTab: RemoteSessionTab? = nil) async {
        let tab = specificTab ?? activeTab
        guard let client = tab.client, tab.isConnected else { return }
        tab.remoteLoading = true
        let target = tab.remotePath
        let includeHidden = showHiddenFiles

        do {
            let items = try await client.listDirectory(at: target)
            tab.remoteEntries = includeHidden ? items : items.filter { !$0.isHidden }
            tab.remoteSelection.removeAll()
        } catch {
            errorMessage = error.localizedDescription
            log("Remote list failed at \(target): \(error.localizedDescription)", level: "ERROR")
        }
        tab.remoteLoading = false
    }

    public func navigateRemote(to path: String) async {
        activeTab.remotePath = PathUtilities.normalizeRemotePath(path)
        await refreshRemote(for: activeTab)
        if autoFollowRemoteDir && canOpenSSHTerminal && activeTab.terminal.sessionLabel.hasPrefix("SSH:") {
            activeTab.terminal.changeDirectory(activeTab.remotePath)
        }
    }

    public func navigateRemoteUp() async {
        let parent = PathUtilities.parentRemotePath(activeTab.remotePath)
        await navigateRemote(to: parent)
    }

    // MARK: - Transfer Queue (Conflict Check, Parallel Workers, Pause/Resume, Bandwidth Throttle)

    public func uploadLocalEntries(_ entries: [FileEntry]) {
        let urls = entries.map { URL(fileURLWithPath: $0.path) }
        uploadLocalURLs(urls, toRemoteDir: activeTab.remotePath)
    }

    public func uploadLocalURLs(_ urls: [URL], toRemoteDir targetDir: String? = nil) {
        let tab = activeTab
        guard tab.isConnected, let client = tab.client else {
            errorMessage = "Connect to a remote server first."
            return
        }
        let destDir = PathUtilities.normalizeRemotePath(targetDir ?? tab.remotePath)

        Task {
            applyToAllConflictAction = nil
            var existingNames = Set(tab.remoteEntries.map(\.name))

            for url in urls {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
                var finalName = url.lastPathComponent

                if !isDir.boolValue, let existing = tab.remoteEntries.first(where: { $0.name == finalName && !$0.isDirectory }) {
                    let localAttrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                    let localSize = (localAttrs?[.size] as? Int64) ?? 0
                    let localMod = localAttrs?[.modificationDate] as? Date
                    let conflict = TransferConflict(
                        fileName: finalName,
                        direction: .upload,
                        sourceSize: localSize,
                        sourceModified: localMod,
                        destinationSize: existing.size,
                        destinationModified: existing.modifiedDate
                    )
                    let action = await resolveConflict(conflict)
                    switch action {
                    case .skip:
                        log("Skipped upload of '\(finalName)'")
                        continue
                    case .overwrite:
                        break
                    case .overwriteIfNewer:
                        let lTime = localMod?.timeIntervalSince1970 ?? 0
                        let rTime = existing.modifiedDate?.timeIntervalSince1970 ?? 0
                        if lTime <= rTime {
                            log("Skipped '\(finalName)' (remote is newer or same)")
                            continue
                        }
                    case .keepBoth:
                        finalName = ConflictNaming.autoRename(finalName, existingNames: existingNames)
                        existingNames.insert(finalName)
                    }
                }

                let targetRemote = PathUtilities.joinRemotePath(destDir, finalName)
                let item = TransferItem(
                    direction: .upload,
                    fileName: finalName,
                    localURL: url,
                    remotePath: targetRemote,
                    isDirectory: isDir.boolValue
                )
                transferContexts[item.id] = QueuedTransferContext(tabID: tab.id, client: client)
                transferQueue.append(item)
            }
            applyToAllConflictAction = nil
            scheduleQueueWorkers()
        }
    }

    public func downloadRemoteEntries(_ entries: [FileEntry], toLocalDir targetDir: String? = nil) {
        let tab = activeTab
        guard tab.isConnected, let client = tab.client else { return }
        let destDir = URL(fileURLWithPath: targetDir ?? localPath, isDirectory: true)

        Task {
            applyToAllConflictAction = nil
            var existingNames = Set((try? FileManager.default.contentsOfDirectory(atPath: destDir.path)) ?? [])

            for entry in entries {
                var finalName = entry.name
                let candidateDest = destDir.appendingPathComponent(finalName)

                if !entry.isDirectory, FileManager.default.fileExists(atPath: candidateDest.path) {
                    let localAttrs = try? FileManager.default.attributesOfItem(atPath: candidateDest.path)
                    let localSize = (localAttrs?[.size] as? Int64) ?? 0
                    let localMod = localAttrs?[.modificationDate] as? Date
                    let conflict = TransferConflict(
                        fileName: finalName,
                        direction: .download,
                        sourceSize: entry.size,
                        sourceModified: entry.modifiedDate,
                        destinationSize: localSize,
                        destinationModified: localMod
                    )
                    let action = await resolveConflict(conflict)
                    switch action {
                    case .skip:
                        log("Skipped download of '\(finalName)'")
                        continue
                    case .overwrite:
                        break
                    case .overwriteIfNewer:
                        let rTime = entry.modifiedDate?.timeIntervalSince1970 ?? 0
                        let lTime = localMod?.timeIntervalSince1970 ?? 0
                        if rTime <= lTime {
                            log("Skipped '\(finalName)' (local is newer or same)")
                            continue
                        }
                    case .keepBoth:
                        finalName = ConflictNaming.autoRename(finalName, existingNames: existingNames)
                        existingNames.insert(finalName)
                    }
                }

                let localDest = destDir.appendingPathComponent(finalName)
                let item = TransferItem(
                    direction: .download,
                    fileName: finalName,
                    localURL: localDest,
                    remotePath: entry.path,
                    isDirectory: entry.isDirectory,
                    progress: TransferProgress(bytesTransferred: 0, totalBytes: entry.size)
                )
                transferContexts[item.id] = QueuedTransferContext(tabID: tab.id, client: client)
                transferQueue.append(item)
            }
            applyToAllConflictAction = nil
            scheduleQueueWorkers()
        }
    }

    private func resolveConflict(_ conflict: TransferConflict) async -> ConflictAction {
        if let remembered = applyToAllConflictAction {
            return remembered
        }
        return await withCheckedContinuation { continuation in
            self.pendingConflictPrompt = PendingConflictPrompt(conflict: conflict) { [weak self] action, applyAll in
                if applyAll {
                    self?.applyToAllConflictAction = action
                }
                self?.pendingConflictPrompt = nil
                continuation.resume(returning: action)
            }
        }
    }

    public func executeSyncActions(_ actions: [SyncActionItem]) {
        let tab = activeTab
        guard tab.isConnected, let client = tab.client else { return }
        let selected = actions.filter(\.isSelected)
        guard !selected.isEmpty else { return }

        Task {
            for action in selected {
                switch action.operation {
                case .upload:
                    let item = TransferItem(
                        direction: .upload,
                        fileName: action.fileName,
                        localURL: URL(fileURLWithPath: action.localPath),
                        remotePath: action.remotePath
                    )
                    transferContexts[item.id] = QueuedTransferContext(tabID: tab.id, client: client)
                    transferQueue.append(item)
                case .download:
                    let item = TransferItem(
                        direction: .download,
                        fileName: action.fileName,
                        localURL: URL(fileURLWithPath: action.localPath),
                        remotePath: action.remotePath
                    )
                    transferContexts[item.id] = QueuedTransferContext(tabID: tab.id, client: client)
                    transferQueue.append(item)
                case .deleteRemote:
                    do {
                        try await client.delete(path: action.remotePath, isDirectory: false)
                        log("Sync deleted remote '\(action.fileName)'")
                    } catch {
                        log("Sync delete remote failed: \(error.localizedDescription)", level: "ERROR")
                    }
                case .deleteLocal:
                    do {
                        try FileManager.default.removeItem(atPath: action.localPath)
                        log("Sync deleted local '\(action.fileName)'")
                    } catch {
                        log("Sync delete local failed: \(error.localizedDescription)", level: "ERROR")
                    }
                }
            }
            refreshLocal()
            await refreshRemote(for: tab)
            scheduleQueueWorkers()
        }
    }

    public func pauseTransferItem(id: UUID) {
        guard let idx = transferQueue.firstIndex(where: { $0.id == id }) else { return }
        if transferQueue[idx].status == .running {
            transferQueue[idx].resumeOffset = transferQueue[idx].progress.bytesTransferred
            runningTasks[id]?.cancel()
            runningTasks.removeValue(forKey: id)
            transferQueue[idx].status = .paused
            scheduleQueueWorkers()
        } else if transferQueue[idx].status == .queued {
            transferQueue[idx].status = .paused
        }
    }

    public func resumeTransferItem(id: UUID) {
        guard let idx = transferQueue.firstIndex(where: { $0.id == id }) else { return }
        if transferQueue[idx].status == .paused {
            transferQueue[idx].status = .queued
            scheduleQueueWorkers()
        }
    }

    public func pauseAllTransfers() {
        for item in transferQueue where item.status == .running || item.status == .queued {
            pauseTransferItem(id: item.id)
        }
    }

    public func resumeAllTransfers() {
        for idx in transferQueue.indices where transferQueue[idx].status == .paused {
            transferQueue[idx].status = .queued
        }
        scheduleQueueWorkers()
    }

    public func retryTransfer(id: UUID) {
        guard let idx = transferQueue.firstIndex(where: { $0.id == id }) else { return }
        if transferContexts[id] == nil, let client = activeTab.client {
            transferContexts[id] = QueuedTransferContext(tabID: activeTab.id, client: client)
        }
        transferQueue[idx].status = .queued
        transferQueue[idx].progress = TransferProgress(bytesTransferred: 0, totalBytes: transferQueue[idx].progress.totalBytes)
        scheduleQueueWorkers()
    }

    public func cancelTransferItem(id: UUID) {
        guard let idx = transferQueue.firstIndex(where: { $0.id == id }) else { return }
        if transferQueue[idx].status == .running {
            runningTasks[id]?.cancel()
            runningTasks.removeValue(forKey: id)
            transferQueue[idx].status = .cancelled
            scheduleQueueWorkers()
        } else if transferQueue[idx].status == .queued || transferQueue[idx].status == .paused {
            transferQueue[idx].status = .cancelled
        }
    }

    public func clearCompletedTransfers() {
        let terminalIDs = Set(transferQueue.filter { $0.status.isTerminal }.map(\.id))
        transferQueue.removeAll { terminalIDs.contains($0.id) }
        for id in terminalIDs {
            transferContexts.removeValue(forKey: id)
        }
        archiveActivities.removeAll { $0.status.isTerminal }
    }

    private func scheduleQueueWorkers() {
        let maxSlots = max(1, maxConcurrentTransfers)
        while runningTasks.count < maxSlots {
            guard let nextIndex = transferQueue.firstIndex(where: { $0.status == .queued }) else {
                break
            }
            let item = transferQueue[nextIndex]
            let itemID = item.id
            guard let ctx = transferContexts[itemID] else {
                transferQueue[nextIndex].status = .failed("Session closed")
                continue
            }

            transferQueue[nextIndex].status = .running
            let limitKBps = bandwidthLimitKBps
            let startTime = Date()

            let task = Task { [weak self] in
                guard let self else { return }
                do {
                    switch item.direction {
                    case .upload:
                        try await self.executeUpload(client: ctx.client, item: item, itemID: itemID, limitKBps: limitKBps, startTime: startTime)
                    case .download:
                        try await self.executeDownload(client: ctx.client, item: item, itemID: itemID, limitKBps: limitKBps, startTime: startTime)
                    }
                    if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }), self.transferQueue[idx].status == .running {
                        self.transferQueue[idx].status = .completed
                    }
                    if item.direction == .upload {
                        if let tab = self.tabs.first(where: { $0.id == ctx.tabID }) {
                            await self.refreshRemote(for: tab)
                        }
                    } else {
                        self.refreshLocal()
                    }
                } catch is CancellationError {
                    if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }), self.transferQueue[idx].status == .running {
                        self.transferQueue[idx].status = .cancelled
                    }
                } catch {
                    if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }), self.transferQueue[idx].status == .running {
                        self.transferQueue[idx].status = .failed(error.localizedDescription)
                    }
                    self.log("Transfer failed (\(item.fileName)): \(error.localizedDescription)", level: "ERROR")
                }
                self.runningTasks.removeValue(forKey: itemID)
                self.scheduleQueueWorkers()
            }
            runningTasks[itemID] = task
        }
    }

    private func applyBandwidthThrottleIfNeeded(bytesTransferred: Int64, limitKBps: Int, startTime: Date) {
        guard limitKBps > 0, bytesTransferred > 0 else { return }
        let bytesPerSecond = Double(limitKBps) * 1024.0
        let expectedElapsed = Double(bytesTransferred) / bytesPerSecond
        let actualElapsed = Date().timeIntervalSince(startTime)
        if expectedElapsed > actualElapsed {
            let sleepSeconds = min(0.5, expectedElapsed - actualElapsed)
            usleep(useconds_t(sleepSeconds * 1_000_000))
        }
    }

    private func executeUpload(client: any RemoteFileSystem, item: TransferItem, itemID: UUID, limitKBps: Int, startTime: Date) async throws {
        if item.isDirectory {
            try await uploadDirectoryRecursive(client: client, localURL: item.localURL, remotePath: item.remotePath, itemID: itemID, limitKBps: limitKBps, startTime: startTime)
        } else {
            log("Uploading \(item.fileName) -> \(item.remotePath)" + (item.resumeOffset > 0 ? " (resuming from \(item.resumeOffset) B)" : ""))
            try await client.upload(localURL: item.localURL, remotePath: item.remotePath, resumeOffset: item.resumeOffset) { progress in
                if limitKBps > 0 {
                    let bps = Double(limitKBps) * 1024.0
                    let expected = Double(progress.bytesTransferred) / bps
                    let actual = Date().timeIntervalSince(startTime)
                    if expected > actual {
                        usleep(useconds_t(min(0.4, expected - actual) * 1_000_000))
                    }
                }
                Task { @MainActor in
                    if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }) {
                        self.transferQueue[idx].progress = progress
                    }
                }
            }
            log("Uploaded \(item.fileName)")
        }
    }

    private func uploadDirectoryRecursive(
        client: any RemoteFileSystem,
        localURL: URL,
        remotePath: String,
        itemID: UUID,
        limitKBps: Int,
        startTime: Date
    ) async throws {
        try? await client.createDirectory(at: remotePath)
        let children = try FileManager.default.contentsOfDirectory(at: localURL, includingPropertiesForKeys: [.isDirectoryKey])
        for child in children {
            try Task.checkCancellation()
            let vals = try? child.resourceValues(forKeys: [.isDirectoryKey])
            let childRemote = PathUtilities.joinRemotePath(remotePath, child.lastPathComponent)
            if vals?.isDirectory == true {
                try await uploadDirectoryRecursive(client: client, localURL: child, remotePath: childRemote, itemID: itemID, limitKBps: limitKBps, startTime: startTime)
            } else {
                try await client.upload(localURL: child, remotePath: childRemote) { progress in
                    Task { @MainActor in
                        if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }) {
                            self.transferQueue[idx].progress = progress
                        }
                    }
                }
            }
        }
    }

    private func executeDownload(client: any RemoteFileSystem, item: TransferItem, itemID: UUID, limitKBps: Int, startTime: Date) async throws {
        if item.isDirectory {
            try await downloadDirectoryRecursive(client: client, remotePath: item.remotePath, localURL: item.localURL, itemID: itemID)
        } else {
            log("Downloading \(item.remotePath) -> \(item.localURL.path)" + (item.resumeOffset > 0 ? " (resuming from \(item.resumeOffset) B)" : ""))
            try await client.download(remotePath: item.remotePath, localURL: item.localURL, resumeOffset: item.resumeOffset) { progress in
                if limitKBps > 0 {
                    let bps = Double(limitKBps) * 1024.0
                    let expected = Double(progress.bytesTransferred) / bps
                    let actual = Date().timeIntervalSince(startTime)
                    if expected > actual {
                        usleep(useconds_t(min(0.4, expected - actual) * 1_000_000))
                    }
                }
                Task { @MainActor in
                    if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }) {
                        self.transferQueue[idx].progress = progress
                    }
                }
            }
            log("Downloaded \(item.fileName)")
        }
    }

    private func downloadDirectoryRecursive(
        client: any RemoteFileSystem,
        remotePath: String,
        localURL: URL,
        itemID: UUID
    ) async throws {
        try FileManager.default.createDirectory(at: localURL, withIntermediateDirectories: true)
        let children = try await client.listDirectory(at: remotePath)
        for child in children {
            try Task.checkCancellation()
            let childLocal = localURL.appendingPathComponent(child.name)
            if child.isDirectory {
                try await downloadDirectoryRecursive(client: client, remotePath: child.path, localURL: childLocal, itemID: itemID)
            } else {
                try await client.download(remotePath: child.path, localURL: childLocal) { progress in
                    Task { @MainActor in
                        if let idx = self.transferQueue.firstIndex(where: { $0.id == itemID }) {
                            self.transferQueue[idx].progress = progress
                        }
                    }
                }
            }
        }
    }

    // MARK: - Inline Bottom-Drawer File Preview

    public func previewInBottomPanel(entry: FileEntry, pane: ActivePane) {
        guard !entry.isDirectory else { return }
        showBottomDrawer = true
        bottomDrawerTab = .preview
        requestPreview(entry: entry, pane: pane, forceLoadLarge: false)
    }

    public func refreshPreviewForActiveSelection() {
        guard showBottomDrawer, bottomDrawerTab == .preview else { return }
        let selected = activePane == .remote ? selectedRemoteEntries : selectedLocalEntries
        if selected.count == 1, let first = selected.first, !first.isDirectory {
            requestPreview(entry: first, pane: activePane, forceLoadLarge: false)
        }
    }

    public func reloadCurrentPreview(forceLoadLarge: Bool = false) {
        guard let entry = previewEntry, let pane = previewPane else { return }
        requestPreview(entry: entry, pane: pane, forceLoadLarge: forceLoadLarge, bypassCache: true)
    }

    public func requestPreview(
        entry: FileEntry,
        pane: ActivePane,
        forceLoadLarge: Bool = false,
        bypassCache: Bool = false,
        ignoreDirty: Bool = false
    ) {
        guard !entry.isDirectory else { return }
        guard showBottomDrawer, bottomDrawerTab == .preview else { return }

        if !ignoreDirty && !bypassCache && isPreviewDirty {
            if let current = previewEntry, current.path == entry.path && previewPane == pane {
                return
            }
            pendingUnsavedPreviewSwitch = (entry, pane)
            return
        }

        previewTask?.cancel()
        previewEntry = entry
        previewPane = pane
        previewSaveFeedback = nil
        previewIsEditable = false
        previewEditableText = ""
        previewOriginalText = ""

        let ext = URL(fileURLWithPath: entry.name).pathExtension.lowercased()
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "ico"]
        let isImage = imageExts.contains(ext)
        let isPDF = ext == "pdf"
        let maxTextBytes: Int64 = 2 * 1024 * 1024   // 2 MB auto-preview guard
        let maxMediaBytes: Int64 = 25 * 1024 * 1024 // 25 MB image/PDF guard

        let limit = (isImage || isPDF) ? maxMediaBytes : maxTextBytes
        if !forceLoadLarge && entry.size > limit {
            previewContent = .tooLarge(entry: entry, pane: pane, sizeBytes: entry.size)
            return
        }

        if pane == .local {
            let localURL = URL(fileURLWithPath: entry.path)
            previewLocalURL = localURL
            previewContent = .loading(fileName: entry.name)
            previewTask = Task { [weak self] in
                let content = await Task.detached(priority: .userInitiated) {
                    Self.buildPreviewContent(from: localURL, isImage: isImage, isPDF: isPDF)
                }.value
                guard !Task.isCancelled else { return }
                self?.applyPreviewContent(content)
            }
        } else {
            let tab = activeTab
            guard let client = tab.client, tab.isConnected else {
                previewContent = .error("Not connected to a remote server.")
                return
            }

            let cacheDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("NiscalaSCP-Preview", isDirectory: true)
                .appendingPathComponent(tab.id.uuidString, isDirectory: true)
            let safeName = entry.path
                .replacingOccurrences(of: "/", with: "_")
                .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            let cachedURL = cacheDir.appendingPathComponent("\(entry.size)-\(safeName.isEmpty ? entry.name : safeName)")

            if !bypassCache, FileManager.default.fileExists(atPath: cachedURL.path) {
                previewLocalURL = cachedURL
                previewContent = .loading(fileName: entry.name)
                previewTask = Task { [weak self] in
                    let content = await Task.detached(priority: .userInitiated) {
                        Self.buildPreviewContent(from: cachedURL, isImage: isImage, isPDF: isPDF)
                    }.value
                    guard !Task.isCancelled else { return }
                    self?.applyPreviewContent(content)
                }
                return
            }

            previewContent = .loading(fileName: entry.name)
            previewTask = Task { [weak self] in
                do {
                    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
                    try await client.download(remotePath: entry.path, localURL: cachedURL) { _ in }
                    guard !Task.isCancelled else { return }
                    self?.previewLocalURL = cachedURL
                    let content = await Task.detached(priority: .userInitiated) {
                        Self.buildPreviewContent(from: cachedURL, isImage: isImage, isPDF: isPDF)
                    }.value
                    guard !Task.isCancelled else { return }
                    self?.applyPreviewContent(content)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.previewContent = .error(error.localizedDescription)
                }
            }
        }
    }

    private func applyPreviewContent(_ content: PreviewContent) {
        previewContent = content
        if case let .text(text, _, _, isEditable) = content {
            previewEditableText = text
            previewOriginalText = text
            previewIsEditable = isEditable
        } else {
            previewEditableText = ""
            previewOriginalText = ""
            previewIsEditable = false
        }
    }

    public func savePreviewEdits() async {
        guard isPreviewDirty, let entry = previewEntry, let pane = previewPane, let localURL = previewLocalURL else { return }
        isPreviewSaving = true
        previewSaveFeedback = nil
        let textToSave = previewEditableText
        do {
            try textToSave.write(to: localURL, atomically: true, encoding: .utf8)
            if pane == .remote {
                guard let client = activeTab.client, activeTab.isConnected else {
                    throw MacSCPError.notConnected
                }
                try await client.upload(localURL: localURL, remotePath: entry.path) { _ in }
                await refreshRemote()
                log("Saved & uploaded '\(entry.name)' from inline editor.")
            } else {
                refreshLocal()
                log("Saved '\(entry.name)' from inline editor.")
            }
            previewOriginalText = textToSave
            let lines = textToSave.split(separator: "\n", omittingEmptySubsequences: false).count
            previewContent = .text(content: textToSave, lineCount: lines, truncated: false, isEditable: true)
            previewSaveFeedback = "Saved"
            isPreviewSaving = false
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if self?.previewSaveFeedback == "Saved" {
                    self?.previewSaveFeedback = nil
                }
            }
        } catch {
            isPreviewSaving = false
            previewSaveFeedback = nil
            errorMessage = "Save failed: \(error.localizedDescription)"
            log("Inline editor save failed for '\(entry.name)': \(error.localizedDescription)", level: "ERROR")
        }
    }

    public func discardAndContinuePreviewSwitch() {
        guard let pending = pendingUnsavedPreviewSwitch else { return }
        pendingUnsavedPreviewSwitch = nil
        requestPreview(entry: pending.entry, pane: pending.pane, ignoreDirty: true)
    }

    public func saveAndContinuePreviewSwitch() async {
        guard let pending = pendingUnsavedPreviewSwitch else { return }
        await savePreviewEdits()
        guard !isPreviewDirty else { return }
        pendingUnsavedPreviewSwitch = nil
        requestPreview(entry: pending.entry, pane: pending.pane, ignoreDirty: true)
    }

    private nonisolated static func buildPreviewContent(from url: URL, isImage: Bool, isPDF: Bool) -> PreviewContent {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return .error("Unable to read file metadata.")
        }
        let sizeBytes = (attrs[.size] as? Int64) ?? 0
        let sizeText = ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)

        if isPDF {
            return .pdf(url: url)
        }

        if isImage {
            if let img = NSImage(contentsOf: url) {
                let rep = img.representations.first
                let dims = (rep != nil && rep!.pixelsWide > 0)
                    ? "\(rep!.pixelsWide) × \(rep!.pixelsHigh) px"
                    : "\(Int(img.size.width)) × \(Int(img.size.height)) pt"
                return .image(url: url, pixelSize: dims)
            }
            return .binary(sizeText: sizeText, sha256: nil)
        }

        let maxDisplayBytes = 512 * 1024 // Cap inline text display at 512 KB for smooth scrolling
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return .error("Unable to open file for reading.")
        }
        defer { try? handle.close() }
        let sampleData = (try? handle.read(upToCount: maxDisplayBytes)) ?? Data()
        let truncated = sizeBytes > Int64(maxDisplayBytes)

        // Binary check: look for NUL byte in sample
        if sampleData.contains(0x00) {
            let hash: String?
            if sizeBytes <= 20 * 1024 * 1024, let full = try? Data(contentsOf: url) {
                hash = SHA256.hash(data: full).map { String(format: "%02x", $0) }.joined()
            } else {
                hash = nil
            }
            return .binary(sizeText: sizeText, sha256: hash)
        }

        if let text = String(data: sampleData, encoding: .utf8) ?? String(data: sampleData, encoding: .isoLatin1) {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
            let isUTF8 = String(data: sampleData, encoding: .utf8) != nil
            return .text(content: text, lineCount: lines, truncated: truncated, isEditable: !truncated && isUTF8)
        }

        return .binary(sizeText: sizeText, sha256: nil)
    }

    // MARK: - Local & Remote File Open / Edit & Keep Remote Up to Date

    public func openLocalFile(_ entry: FileEntry) {
        guard !entry.isDirectory else { return }
        let url = URL(fileURLWithPath: entry.path)
        NSWorkspace.shared.open(url)
        log("Opened local file '\(entry.name)'")
    }

    public func editRemoteFile(_ entry: FileEntry) {
        let tab = activeTab
        guard let client = tab.client, tab.isConnected, !entry.isDirectory else { return }
        let tabID = tab.id
        Task { [weak self] in
            guard let self else { return }
            do {
                let tempURL = try tab.remoteEditManager.makeTempURL(for: entry.path)
                self.log("Opening remote file '\(entry.name)' for editing...")
                try await client.download(remotePath: entry.path, localURL: tempURL) { _ in }
                tab.remoteEditManager.beginWatching(localURL: tempURL, remotePath: entry.path) { [weak self] changedURL, targetRemote in
                    guard let self else { return }
                    self.log("Detected save on '\(changedURL.lastPathComponent)', auto-uploading to \(targetRemote)")
                    let item = TransferItem(
                        direction: .upload,
                        fileName: "\(changedURL.lastPathComponent) (auto-save)",
                        localURL: changedURL,
                        remotePath: targetRemote
                    )
                    self.transferContexts[item.id] = QueuedTransferContext(tabID: tabID, client: client)
                    self.transferQueue.append(item)
                    self.scheduleQueueWorkers()
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.log("Remote edit failed: \(error.localizedDescription)", level: "ERROR")
            }
        }
    }

    public func toggleKeepRemoteUpToDate() {
        let tab = activeTab
        if tab.isSyncWatching {
            tab.syncWatcher.stop()
            tab.isSyncWatching = false
            log("Keep Remote Up to Date disabled for \(tab.title).")
        } else {
            guard tab.isConnected, let client = tab.client else {
                errorMessage = "Connect to a remote server before enabling Keep Remote Up to Date."
                return
            }
            let localDir = localPath
            let remoteDir = tab.remotePath
            let tabID = tab.id
            tab.syncWatcher.start(localRoot: localDir, remoteRoot: remoteDir) { [weak self] changedURL, targetRemote in
                guard let self else { return }
                self.log("Sync detected change: \(changedURL.lastPathComponent) -> \(targetRemote)")
                let item = TransferItem(
                    direction: .upload,
                    fileName: "\(changedURL.lastPathComponent) (sync)",
                    localURL: changedURL,
                    remotePath: targetRemote
                )
                self.transferContexts[item.id] = QueuedTransferContext(tabID: tabID, client: client)
                self.transferQueue.append(item)
                self.scheduleQueueWorkers()
            }
            tab.isSyncWatching = true
            log("Keep Remote Up to Date ENABLED (\(localDir) -> \(remoteDir))")
        }
    }

    // MARK: - SSH Terminal

    public func reconnectEmbeddedSSHTerminal() {
        let tab = activeTab
        guard let profile = tab.profile else { return }
        tab.terminal.startRemoteSSH(profile: profile, remotePath: tab.remotePath, secret: tab.activeSecret)
    }

    public func openSSHTerminal() {
        let tab = activeTab
        guard let profile = tab.profile else { return }
        do {
            try SSHTerminalLauncher.openTerminal(profile: profile, remotePath: tab.remotePath)
            log("Opened Terminal.app at \(tab.remotePath)")
        } catch {
            errorMessage = error.localizedDescription
            log("SSH Terminal failed: \(error.localizedDescription)", level: "ERROR")
        }
    }

    // MARK: - File Operations (mkdir, rename, delete, chmod, chown)

    public func createFolder(name: String, in pane: ActivePane) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        switch pane {
        case .local:
            let dest = URL(fileURLWithPath: localPath).appendingPathComponent(trimmed)
            do {
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                log("Created local folder \(trimmed)")
                refreshLocal()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .remote:
            let tab = activeTab
            guard let client = tab.client else { return }
            let dest = PathUtilities.joinRemotePath(tab.remotePath, trimmed)
            do {
                try await client.createDirectory(at: dest)
                log("Created remote folder \(dest)")
                await refreshRemote(for: tab)
            } catch {
                errorMessage = error.localizedDescription
                log("Create folder failed: \(error.localizedDescription)", level: "ERROR")
            }
        }
    }

    public func rename(entry: FileEntry, newName: String, in pane: ActivePane) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != entry.name else { return }

        switch pane {
        case .local:
            let src = URL(fileURLWithPath: entry.path)
            let dst = src.deletingLastPathComponent().appendingPathComponent(trimmed)
            do {
                try FileManager.default.moveItem(at: src, to: dst)
                log("Renamed local '\(entry.name)' -> '\(trimmed)'")
                refreshLocal()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .remote:
            let tab = activeTab
            guard let client = tab.client else { return }
            let parent = PathUtilities.parentRemotePath(entry.path)
            let dst = PathUtilities.joinRemotePath(parent, trimmed)
            do {
                try await client.rename(from: entry.path, to: dst)
                log("Renamed remote '\(entry.name)' -> '\(trimmed)'")
                await refreshRemote(for: tab)
            } catch {
                errorMessage = error.localizedDescription
                log("Rename failed: \(error.localizedDescription)", level: "ERROR")
            }
        }
    }

    public func delete(entries: [FileEntry], in pane: ActivePane) async {
        switch pane {
        case .local:
            for entry in entries {
                do {
                    try FileManager.default.removeItem(atPath: entry.path)
                    log("Deleted local '\(entry.name)'")
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            refreshLocal()
        case .remote:
            let tab = activeTab
            guard let client = tab.client else { return }
            for entry in entries {
                do {
                    try await client.delete(path: entry.path, isDirectory: entry.isDirectory)
                    log("Deleted remote '\(entry.path)'")
                } catch {
                    errorMessage = error.localizedDescription
                    log("Delete failed for \(entry.name): \(error.localizedDescription)", level: "ERROR")
                }
            }
            await refreshRemote(for: tab)
        }
    }

    public func changePermissions(entry: FileEntry, mode: UInt16, in pane: ActivePane) async {
        switch pane {
        case .local:
            do {
                try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: mode)], ofItemAtPath: entry.path)
                log("Changed local permissions on '\(entry.name)' to \(String(format: "%04o", mode))")
                refreshLocal()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .remote:
            let tab = activeTab
            guard let client = tab.client else { return }
            do {
                try await client.changePermissions(path: entry.path, mode: mode)
                log("Changed remote permissions on '\(entry.name)' to \(String(format: "%04o", mode))")
                await refreshRemote(for: tab)
            } catch {
                errorMessage = error.localizedDescription
                log("Chmod failed: \(error.localizedDescription)", level: "ERROR")
            }
        }
    }

    public func changeOwnership(entry: FileEntry, owner: String?, group: String?, in pane: ActivePane) async {
        switch pane {
        case .local:
            var attrs: [FileAttributeKey: Any] = [:]
            if let owner, !owner.isEmpty { attrs[.ownerAccountName] = owner }
            if let group, !group.isEmpty { attrs[.groupOwnerAccountName] = group }
            guard !attrs.isEmpty else { return }
            do {
                try FileManager.default.setAttributes(attrs, ofItemAtPath: entry.path)
                log("Changed local owner on '\(entry.name)' to \(owner ?? ""):\(group ?? "")")
                refreshLocal()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .remote:
            let tab = activeTab
            guard let client = tab.client else { return }
            do {
                try await client.changeOwnership(path: entry.path, owner: owner, group: group)
                log("Changed remote owner on '\(entry.name)' to \(owner ?? ""):\(group ?? "")")
                await refreshRemote(for: tab)
            } catch {
                errorMessage = error.localizedDescription
                log("Chown failed: \(error.localizedDescription)", level: "ERROR")
            }
        }
    }

    // MARK: - Selection Helpers

    public var selectedLocalEntries: [FileEntry] {
        localEntries.filter { localSelection.contains($0.id) }
    }

    public var activeSelectedEntries: [FileEntry] {
        activePane == .local ? selectedLocalEntries : selectedRemoteEntries
    }
}

import MacSCPCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var appState: AppState
    @State private var tftpGetFilename = ""
    @State private var directSCPPath = ""

    private var isFullScreenSSHTab: Bool {
        appState.isConnected && appState.activeProfile?.protocolType == .ssh
    }

    var body: some View {
        VStack(spacing: 0) {
            SessionTabBar(appState: appState)

            if appState.isHostsTabActive {
                HostsTabView(appState: appState)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isFullScreenSSHTab {
                EmbeddedTerminalView(appState: appState, isFullWindowSSH: true)
                    .clipShape(RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius)
                            .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                    )
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VSplitView {
                HSplitView {
                    // Left Pane Card: Local macOS Filesystem
                    VStack(spacing: 0) {
                        PathBarView(
                            title: "LOCAL",
                            badge: nil,
                            path: $appState.localPath,
                            canCreateFolder: true,
                            onNewFolder: { appState.pendingNewFolderPane = .local },
                            onActivate: { appState.activePane = .local },
                            onSubmit: { appState.navigateLocal(to: $0) },
                            onUp: { appState.navigateLocalUp() },
                            onRefresh: { appState.refreshLocal() }
                        )
                        Divider()
                        if appState.showLocalFilter {
                            paneFilterBar(
                                text: $appState.localFilterText,
                                recursive: $appState.localRecursiveSearch,
                                onSearchSubmit: { appState.runLocalRecursiveSearch() }
                            ) {
                                appState.showLocalFilter = false
                                appState.localFilterText = ""
                                appState.localRecursiveSearch = false
                                appState.localRecursiveResults = []
                            }
                            Divider()
                        }
                        FilePaneView(
                            pane: .local,
                            currentPath: appState.localPath,
                            entries: appState.filteredLocalEntries,
                            selection: $appState.localSelection,
                            isLoading: appState.localLoading,
                            isActive: appState.activePane == .local,
                            supportsChmod: true,
                            supportsChown: true,
                            onActivate: { appState.activePane = .local },
                            onOpenDirectory: { appState.navigateLocal(to: $0.path) },
                            onTransferSelected: { appState.uploadLocalEntries($0) },
                            onOpenFile: { appState.openLocalFile($0) },
                            onQuickLook: { _ in appState.quickLookSelectedLocalFile() },
                            onPreviewInPanel: { appState.previewInBottomPanel(entry: $0, pane: .local) },
                            onSelectionSingleFile: { appState.requestPreview(entry: $0, pane: .local) },
                            onCompare: appState.isConnected ? { appState.compareLocalWithMatchingRemote($0) } : nil,
                            onCopyPath: { appState.copyPathToClipboard($0.path) },
                            onNewFolder: { appState.pendingNewFolderPane = .local },
                            onRename: { appState.pendingRenameItem = (.local, $0) },
                            onChmod: { appState.pendingChmodItem = (.local, $0) },
                            onChown: { appState.pendingChownItem = (.local, $0) },
                            onDelete: { appState.pendingDelete = (.local, $0) },
                            onDropItems: { lines, folderPath in
                                handleDropOnLocal(lines, targetDir: folderPath)
                            },
                            onDropFinderURLs: { urls, folderPath in
                                if let folderPath {
                                    let prev = appState.localPath
                                    appState.localPath = folderPath
                                    appState.copyFinderURLsToLocal(urls)
                                    appState.localPath = prev
                                    appState.refreshLocal()
                                } else {
                                    appState.copyFinderURLsToLocal(urls)
                                }
                                return true
                            }
                        )
                    }
                    .background(MaterialTheme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius)
                            .stroke(
                                appState.activePane == .local ? MaterialTheme.primary.opacity(0.45) : MaterialTheme.outlineVariant,
                                lineWidth: appState.activePane == .local ? 1.5 : 1
                            )
                    )
                    .padding(.trailing, 4)
                    .frame(minWidth: 380)

                    // Right Pane Card: Remote Server Filesystem
                    VStack(spacing: 0) {
                        PathBarView(
                            title: "REMOTE",
                            badge: appState.activeProfile?.protocolType.displayName,
                            path: $appState.remotePath,
                            canCreateFolder: appState.isConnected && appState.remoteCapabilities.contains(.folders),
                            favorites: appState.currentRemoteFavorites,
                            onToggleFavorite: appState.isConnected ? { appState.toggleFavoriteRemotePath() } : nil,
                            onSelectFavorite: appState.isConnected ? { fav in Task { await appState.navigateRemote(to: fav) } } : nil,
                            onNewFolder: { appState.pendingNewFolderPane = .remote },
                            onActivate: { appState.activePane = .remote },
                            onSubmit: { path in Task { await appState.navigateRemote(to: path) } },
                            onUp: { Task { await appState.navigateRemoteUp() } },
                            onRefresh: { Task { await appState.refreshRemote() } }
                        )
                        Divider()

                        if appState.isConnected {
                            if appState.isConnectionLost {
                                HStack(spacing: 8) {
                                    Image(systemName: "wifi.exclamationmark")
                                        .foregroundStyle(.orange)
                                    Text("SSH keep-alive detected a dropped connection.")
                                        .font(.caption.weight(.medium))
                                    Spacer()
                                    Button("Reconnect") {
                                        Task { await appState.reconnectActiveTab() }
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.borderedProminent)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.14))
                                Divider()
                            }
                            if appState.activeProfile?.protocolType == .tftp {
                                tftpGetBar
                                Divider()
                            } else if appState.activeProfile?.protocolType == .scp && (appState.activeProfile?.isNetworkDevice == true || appState.remoteEntries.isEmpty) {
                                directSCPBar
                                Divider()
                            }
                            if appState.showRemoteFilter {
                                paneFilterBar(
                                    text: $appState.remoteFilterText,
                                    recursive: $appState.remoteRecursiveSearch,
                                    onSearchSubmit: { Task { await appState.runRemoteRecursiveSearch() } }
                                ) {
                                    appState.showRemoteFilter = false
                                    appState.remoteFilterText = ""
                                    appState.remoteRecursiveSearch = false
                                    appState.remoteRecursiveResults = []
                                }
                                Divider()
                            }
                            remoteConnectedPane
                        } else {
                            remoteDisconnectedPlaceholder
                        }
                    }
                    .background(MaterialTheme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius)
                            .stroke(
                                appState.activePane == .remote ? MaterialTheme.primary.opacity(0.45) : MaterialTheme.outlineVariant,
                                lineWidth: appState.activePane == .remote ? 1.5 : 1
                            )
                    )
                    .padding(.leading, 4)
                    .frame(minWidth: 380)
                }
                .frame(minHeight: 300)
                .padding(.bottom, appState.showBottomDrawer ? 4 : 0)

                if appState.showBottomDrawer {
                    BottomPanelView(appState: appState)
                        .padding(.top, 4)
                        .frame(minHeight: 170, idealHeight: 230)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            }

            if !isFullScreenSSHTab && !appState.isHostsTabActive {
                TransferStatusBar(appState: appState)
            }
        }
        .background(MaterialTheme.surfaceBackground)
        .tint(MaterialTheme.primary)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    appState.selectHostsTab(openNewHostForm: true)
                } label: {
                    Label("Connect", systemImage: "plus.circle")
                }
                .help("New Connection / Saved Sessions (⌘N)")

                if appState.isConnected {
                    Button {
                        appState.requestDisconnectActive()
                    } label: {
                        Label("Disconnect", systemImage: "eject")
                    }
                    .help("Disconnect active session")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if !isFullScreenSSHTab {
                    Button {
                        appState.uploadLocalEntries(appState.selectedLocalEntries)
                    } label: {
                        Label("Upload", systemImage: "arrow.up.circle")
                    }
                    .disabled(!appState.isConnected || appState.selectedLocalEntries.isEmpty)
                    .help("Upload selected local items to remote (⌘U)")

                    Button {
                        appState.downloadRemoteEntries(appState.selectedRemoteEntries)
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                    .disabled(!appState.isConnected || appState.selectedRemoteEntries.isEmpty)
                    .help("Download selected remote items to local (⌘D)")

                    Divider()
                }

                Menu {
                    Section("Network Servers") {
                        Button {
                            appState.showTFTPServerSheet = true
                        } label: {
                            Label(
                                appState.isTFTPServerRunning
                                    ? "TFTP Server (Running :\(String(appState.tftpBoundPort)))"
                                    : "TFTP Server…",
                                systemImage: "antenna.radiowaves.left.and.right"
                            )
                        }

                        Button {
                            appState.showDHCPServerSheet = true
                        } label: {
                            Label(
                                appState.isDHCPServerRunning
                                    ? "DHCP Server (Running :\(String(appState.dhcpBoundPort)))"
                                    : "DHCP Server…",
                                systemImage: "network"
                            )
                        }

                        Button {
                            appState.showSyslogServerSheet = true
                        } label: {
                            Label(
                                appState.isSyslogServerRunning
                                    ? "Syslog Receiver (Running :\(String(appState.syslogBoundPort)))"
                                    : "Syslog Receiver…",
                                systemImage: "tray.full"
                            )
                        }
                    }

                    Divider()

                    Section("Console & Diagnostics") {
                        Button {
                            appState.showSerialConsoleSheet = true
                        } label: {
                            Label("Serial Console (RS-232)…", systemImage: "cable.connector.horizontal")
                        }

                        Button {
                            appState.showNetworkDiagnosticsSheet = true
                        } label: {
                            Label("Network Diagnostics…", systemImage: "stethoscope")
                        }

                        Button {
                            appState.showSubnetCalculatorSheet = true
                        } label: {
                            Label("Subnet / CIDR Calculator…", systemImage: "square.grid.3x3")
                        }

                        Button {
                            appState.showSSLInspectorSheet = true
                        } label: {
                            Label("HTTP / SSL Inspector…", systemImage: "lock.shield")
                        }
                    }

                    Divider()

                    Section("Host Utilities") {
                        Button {
                            appState.showSSHKeyManagerSheet = true
                        } label: {
                            Label("SSH Key Manager…", systemImage: "key")
                        }

                        Button {
                            appState.showWakeOnLANSheet = true
                        } label: {
                            Label("Wake-on-LAN…", systemImage: "power.circle")
                        }
                    }
                } label: {
                    Label(
                        "Tools",
                        systemImage: appState.anyServerToolRunning ? "wrench.and.screwdriver.fill" : "wrench.and.screwdriver"
                    )
                }
                .help("Sysadmin Tools (TFTP, DHCP, Syslog, Serial, Diagnostics, Subnet, SSL, SSH Keys, WoL)")

                if !isFullScreenSSHTab {
                    Button {
                        appState.showSynchronizeSheet = true
                    } label: {
                        Label("Synchronize", systemImage: "arrow.left.arrow.right.circle")
                    }
                    .disabled(!appState.isConnected)
                    .help("Synchronize Local & Remote Directories with Preview")

                    Button {
                        appState.toggleKeepRemoteUpToDate()
                    } label: {
                        Label("Keep Remote Up to Date", systemImage: appState.isSyncWatching ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                    }
                    .disabled(!appState.isConnected)
                    .help("Auto-upload local folder changes to remote (⌥⌘U)")

                    Button {
                        appState.openSSHTerminal()
                    } label: {
                        Label("Terminal", systemImage: "apple.terminal")
                    }
                    .disabled(!appState.canOpenSSHTerminal)
                    .help("Open SSH Terminal in current remote directory")

                    Button {
                        appState.pendingNewFolderPane = appState.activePane
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                    .disabled(appState.activePane == .remote && !appState.isConnected)
                    .help("New Folder in active pane (⇧⌘N)")

                    Toggle(isOn: $appState.showHiddenFiles) {
                        Label("Hidden Files", systemImage: "eye")
                    }
                    .help("Toggle hidden files (⇧⌘.)")
                    .onChange(of: appState.showHiddenFiles) { _, _ in
                        appState.refreshLocal()
                        Task { await appState.refreshRemote() }
                    }
                }

                if case .updateAvailable(let ver) = appState.updater.state {
                    Button {
                        appState.showUpdateSheet = true
                    } label: {
                        Label("v\(ver)", systemImage: "arrow.down.app.fill")
                    }
                    .help("New NiscalaSCP update available!")
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.showHelpSheet = true
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                }
                .help("NiscalaSCP Help Center (⌘?)")
            }

            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Theme", selection: $appState.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.iconName)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Image(systemName: appState.appearanceMode.iconName)
                        .accessibilityLabel("Theme: \(appState.appearanceMode.displayName)")
                }
                .help("Theme: \(appState.appearanceMode.displayName) (Auto / Light / Dark)")
            }
        }
        .sheet(isPresented: $appState.showConnectionSheet) {
            ConnectionSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showImportSheet) {
            ImportSessionsSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showSynchronizeSheet) {
            SynchronizeSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showUpdateSheet) {
            UpdateSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showAboutSheet) {
            AboutSheet()
        }
        .sheet(isPresented: $appState.showHelpSheet) {
            HelpSheet()
        }
        .sheet(isPresented: $appState.showTFTPServerSheet) {
            TFTPServerSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showDHCPServerSheet) {
            DHCPServerSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showSyslogServerSheet) {
            SyslogServerSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showSerialConsoleSheet) {
            SerialConsoleSheet()
        }
        .sheet(isPresented: $appState.showNetworkDiagnosticsSheet) {
            NetworkDiagnosticsSheet()
        }
        .sheet(isPresented: $appState.showSubnetCalculatorSheet) {
            SubnetCalculatorSheet()
        }
        .sheet(isPresented: $appState.showWakeOnLANSheet) {
            WakeOnLANSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showSSHKeyManagerSheet) {
            SSHKeyManagerSheet(appState: appState)
        }
        .sheet(isPresented: $appState.showSSLInspectorSheet) {
            SSLInspectorSheet()
        }
        .sheet(item: $appState.pendingHostKeyPrompt) { prompt in
            HostKeyVerificationSheet(
                prompt: prompt,
                onTrust: {
                    Task { await appState.trustHostKeyAndConnect(prompt) }
                },
                onCancel: {
                    appState.pendingHostKeyPrompt = nil
                }
            )
        }
        .sheet(item: $appState.pendingConflictPrompt) { prompt in
            ConflictSheet(prompt: prompt)
        }
        .sheet(item: $appState.pendingVaultUnlockPrompt) { prompt in
            VaultUnlockSheet(appState: appState, prompt: prompt)
        }
        .sheet(item: $appState.pendingFileDiff) { diffItem in
            FileDiffSheet(
                item: diffItem,
                onUploadLocal: { appState.uploadLocalEntries([diffItem.localEntry]) },
                onDownloadRemote: { appState.downloadRemoteEntries([diffItem.remoteEntry]) }
            )
        }
        .sheet(isPresented: Binding(
            get: { appState.pendingNewFolderPane != nil },
            set: { if !$0 { appState.pendingNewFolderPane = nil } }
        )) {
            if let pane = appState.pendingNewFolderPane {
                InputNameSheet(
                    title: pane == .local ? "New Local Folder" : "New Remote Folder",
                    label: "Folder Name",
                    confirmLabel: "Create",
                    value: ""
                ) { name in
                    Task { await appState.createFolder(name: name, in: pane) }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { appState.pendingRenameItem != nil },
            set: { if !$0 { appState.pendingRenameItem = nil } }
        )) {
            if let item = appState.pendingRenameItem {
                InputNameSheet(
                    title: "Rename",
                    label: "New Name",
                    confirmLabel: "Rename",
                    value: item.entry.name
                ) { newName in
                    Task { await appState.rename(entry: item.entry, newName: newName, in: item.pane) }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { appState.pendingChmodItem != nil },
            set: { if !$0 { appState.pendingChmodItem = nil } }
        )) {
            if let item = appState.pendingChmodItem {
                ChmodSheet(entry: item.entry) { mode in
                    Task { await appState.changePermissions(entry: item.entry, mode: mode, in: item.pane) }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { appState.pendingChownItem != nil },
            set: { if !$0 { appState.pendingChownItem = nil } }
        )) {
            if let item = appState.pendingChownItem {
                ChownSheet(entry: item.entry) { owner, group in
                    Task { await appState.changeOwnership(entry: item.entry, owner: owner, group: group, in: item.pane) }
                }
            }
        }
        .confirmationDialog(
            "Delete Selected Items?",
            isPresented: Binding(
                get: { appState.pendingDelete != nil },
                set: { if !$0 { appState.pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = appState.pendingDelete {
                Button("Delete \(pending.entries.count) item(s)", role: .destructive) {
                    Task { await appState.delete(entries: pending.entries, in: pending.pane) }
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            if let pending = appState.pendingDelete {
                Text("This will permanently delete \(pending.entries.map(\.name).joined(separator: ", ")).")
            }
        }
        .confirmationDialog(
            appState.pendingCloseSession?.isDisconnectOnly == true
                ? "Disconnect from '\(appState.pendingCloseSession?.sessionTitle ?? "Session")'?"
                : "Close Session '\(appState.pendingCloseSession?.sessionTitle ?? "Session")'?",
            isPresented: Binding(
                get: { appState.pendingCloseSession != nil },
                set: { if !$0 { appState.pendingCloseSession = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = appState.pendingCloseSession {
                Button(pending.isDisconnectOnly ? "Disconnect" : "Close Session", role: .destructive) {
                    Task { await appState.confirmCloseSession(pending) }
                }
                Button("Cancel", role: .cancel) {
                    appState.pendingCloseSession = nil
                }
            }
        } message: {
            Text("Active transfers and the embedded SSH terminal for this session will be terminated.")
        }
        .alert("Error", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { newValue in
                if !newValue {
                    DispatchQueue.main.async {
                        appState.errorMessage = nil
                    }
                }
            }
        )) {
            Button("OK") {
                appState.errorMessage = nil
            }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        .alert("NiscalaSCP", isPresented: Binding(
            get: { appState.infoBannerMessage != nil },
            set: { if !$0 { appState.infoBannerMessage = nil } }
        )) {
            Button("OK") { appState.infoBannerMessage = nil }
        } message: {
            Text(appState.infoBannerMessage ?? "")
        }
        .frame(minWidth: 1020, minHeight: 640)
        .onAppear {
            appState.appearanceMode.applyToApplication()
            if !appState.terminal.isRunning {
                appState.terminal.startLocalShell(directory: appState.localPath)
            }
            appState.restorePreviousSessionIfNeeded()
            appState.checkForUpdatesOnLaunch()
        }
    }

    private var tftpGetBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .font(.caption)
                .foregroundStyle(MaterialTheme.primary)
            TextField("TFTP GET filename (e.g. firmware.bin or running-config)…", text: $tftpGetFilename)
                .textFieldStyle(.plain)
                .font(.callout)
                .onSubmit {
                    triggerTFTPGet()
                }
            Button("GET") {
                triggerTFTPGet()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .disabled(tftpGetFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(MaterialTheme.primaryContainer.opacity(0.45))
    }

    private func triggerTFTPGet() {
        let name = tftpGetFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        appState.downloadTFTPByFilename(name)
        tftpGetFilename = ""
    }

    private var directSCPBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "network")
                .font(.caption)
                .foregroundStyle(MaterialTheme.primary)
            TextField("Direct SCP path (e.g. /cfg/running-config or /os/primary)…", text: $directSCPPath)
                .textFieldStyle(.plain)
                .font(.callout)
                .onSubmit {
                    triggerDirectSCPGet()
                }
            Button("GET") {
                triggerDirectSCPGet()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .disabled(directSCPPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(MaterialTheme.primaryContainer.opacity(0.45))
    }

    private func triggerDirectSCPGet() {
        let path = directSCPPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        appState.downloadDirectSCP(remotePath: path)
        directSCPPath = ""
    }

    private func paneFilterBar(
        text: Binding<String>,
        recursive: Binding<Bool>,
        onSearchSubmit: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Filter files…", text: text)
                .textFieldStyle(.plain)
                .font(.callout)
                .onSubmit(onSearchSubmit)
            Toggle("Subfolders", isOn: recursive)
                .toggleStyle(.checkbox)
                .font(.caption)
                .onChange(of: recursive.wrappedValue) { _, _ in
                    onSearchSubmit()
                }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close Filter")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(MaterialTheme.surfaceContainerHigh)
    }

    private var remoteConnectedPane: some View {
        FilePaneView(
            pane: .remote,
            currentPath: appState.remotePath,
            entries: appState.filteredRemoteEntries,
            selection: $appState.remoteSelection,
            isLoading: appState.remoteLoading,
            isActive: appState.activePane == .remote,
            supportsChmod: appState.remoteCapabilities.contains(.chmod),
            supportsChown: appState.remoteCapabilities.contains(.chown),
            supportsSSHCommands: appState.activeProfile?.protocolType == .sftp || appState.activeProfile?.protocolType == .scp,
            supportsS3Presign: appState.activeProfile?.protocolType == .s3,
            onActivate: { appState.activePane = .remote },
            onOpenDirectory: { entry in
                Task { await appState.navigateRemote(to: entry.path) }
            },
            onTransferSelected: { appState.downloadRemoteEntries($0) },
            onOpenFile: { appState.editRemoteFile($0) },
            onQuickLook: { appState.quickLookRemoteFile($0) },
            onPreviewInPanel: { appState.previewInBottomPanel(entry: $0, pane: .remote) },
            onSelectionSingleFile: { appState.requestPreview(entry: $0, pane: .remote) },
            onCompare: { appState.compareRemoteWithMatchingLocal($0) },
            onCopyPath: { appState.copyPathToClipboard($0.path) },
            onCopySCPCommand: { appState.copySCPCommand(for: $0) },
            onCalculateSize: { appState.calculateRemoteFolderSize($0) },
            onCompress: { appState.compressRemoteEntries($0, format: $1) },
            onExtract: { appState.extractRemoteArchive($0) },
            onCopyPresignedURL: { appState.copyS3PresignedURL(for: $0, expiresInSeconds: $1) },
            onNewFolder: { appState.pendingNewFolderPane = .remote },
            onRename: { appState.pendingRenameItem = (.remote, $0) },
            onChmod: { appState.pendingChmodItem = (.remote, $0) },
            onChown: { appState.pendingChownItem = (.remote, $0) },
            onDelete: { appState.pendingDelete = (.remote, $0) },
            onDropItems: { lines, folderPath in
                handleDropOnRemote(lines, targetDir: folderPath)
            },
            onDropFinderURLs: { urls, folderPath in
                appState.uploadLocalURLs(urls, toRemoteDir: folderPath)
                return true
            }
        )
    }

    private var remoteDisconnectedPlaceholder: some View {
        Group {
            if appState.isConnecting {
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                    Text(appState.connectingStatusMessage ?? "Connecting to host…")
                        .font(.title3.weight(.semibold))
                    Text("Authenticating and initializing remote session. This may take a few seconds.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(MaterialTheme.primaryContainer)
                            .frame(width: 68, height: 68)
                        Image(systemName: "externaldrive.connected.to.line.below")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(MaterialTheme.onPrimaryContainer)
                    }
                    Text("Not Connected")
                        .font(.title3.weight(.semibold))
                    Text("Connect via SFTP, SCP, FTP/FTPS, WebDAV, or Amazon S3.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        appState.selectHostsTab(openNewHostForm: true)
                    } label: {
                        Label("New Connection", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handleDropOnRemote(_ lines: [String], targetDir: String?) -> Bool {
        guard let first = lines.first, first.hasPrefix("LOCAL:") else { return false }
        var paths = lines
        paths[0] = String(first.dropFirst("LOCAL:".count))
        let urls = paths.map { URL(fileURLWithPath: $0) }
        appState.uploadLocalURLs(urls, toRemoteDir: targetDir)
        return true
    }

    private func handleDropOnLocal(_ lines: [String], targetDir: String?) -> Bool {
        guard let first = lines.first, first.hasPrefix("REMOTE:") else { return false }
        var paths = lines
        paths[0] = String(first.dropFirst("REMOTE:".count))
        let entries = appState.remoteEntries.filter { paths.contains($0.path) }
        guard !entries.isEmpty else { return false }
        appState.downloadRemoteEntries(entries, toLocalDir: targetDir)
        return true
    }
}

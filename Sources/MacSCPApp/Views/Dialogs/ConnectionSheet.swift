import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

struct ConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var selectedProfileID: UUID?
    @State private var searchQuery = ""
    @State private var importFeedback: String?

    @State private var name = ""
    @State private var group = ""
    @State private var protocolType: ProtocolType = .sftp
    @State private var host = ""
    @State private var port = 22
    @State private var username = ""
    @State private var secret = ""
    @State private var rememberPassword = true
    @State private var pmProvider: PasswordManagerProvider = .localVault
    @State private var pmReference = ""
    @State private var pmDatabasePath = ""
    @State private var pmTestResult: String?
    @State private var pmTestSucceeded = false
    @State private var pmIsTesting = false
    @State private var showPMBrowsePopover = false
    @State private var pmBrowseQuery = ""
    @State private var pmBrowseItems: [PasswordManagerItemSummary] = []
    @State private var pmBrowseError: String?
    @State private var pmIsBrowsing = false
    @State private var localUnlockPrompt: PendingVaultUnlockPrompt?
    @State private var sshAuthKind = 0 // 0 = password, 1 = key, 2 = agent
    @State private var privateKeyPath = "~/.ssh/id_ed25519"
    @State private var jumpHost = ""
    @State private var sshTunnels: [SSHTunnelRule] = []
    @State private var isNetworkDevice = false
    @State private var allowLegacySSH = false
    @State private var newTunnelDirection: TunnelDirection = .local
    @State private var newTunnelLocalPort = 5432
    @State private var newTunnelRemoteHost = "127.0.0.1"
    @State private var newTunnelRemotePort = 5432
    @State private var ftpTLSMode: FTPTLSMode = .explicit
    @State private var useHTTPS = true
    @State private var allowInsecureCerts = false
    @State private var initialRemotePath = "/"

    // S3 fields
    @State private var s3AccessKeyId = ""
    @State private var s3Region = "us-east-1"
    @State private var s3Bucket = ""
    @State private var s3Endpoint = ""

    private var groupedProfiles: [(group: String, items: [ConnectionProfile])] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [ConnectionProfile]
        if query.isEmpty {
            filtered = appState.profiles
        } else {
            filtered = appState.profiles.filter { p in
                p.displayTitle.lowercased().contains(query)
                    || p.host.lowercased().contains(query)
                    || p.normalizedGroup.lowercased().contains(query)
                    || p.protocolType.displayName.lowercased().contains(query)
            }
        }

        let dict = Dictionary(grouping: filtered, by: \.normalizedGroup)
        let sortedKeys = dict.keys.sorted { lhs, rhs in
            if appState.hostSortMode == .lastConnected {
                let lhsLatest = (dict[lhs] ?? []).compactMap(\.lastConnectedAt).max() ?? .distantPast
                let rhsLatest = (dict[rhs] ?? []).compactMap(\.lastConnectedAt).max() ?? .distantPast
                if lhsLatest != rhsLatest {
                    return lhsLatest > rhsLatest
                }
            }
            if lhs == "Ungrouped" { return false }
            if rhs == "Ungrouped" { return true }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
        return sortedKeys.map { key in
            let sortedItems = (dict[key] ?? []).sorted { lhs, rhs in
                if appState.hostSortMode == .lastConnected {
                    let lDate = lhs.lastConnectedAt ?? .distantPast
                    let rDate = rhs.lastConnectedAt ?? .distantPast
                    if lDate != rDate {
                        return lDate > rDate
                    }
                }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
            return (group: key, items: sortedItems)
        }
    }

    var body: some View {
        HSplitView {
            // Left: Grouped Saved Sessions + Search + SSH Config Import
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Saved Sessions")
                        .font(.headline)
                    Spacer()
                    Button {
                        appState.hostSortMode = appState.hostSortMode == .name ? .lastConnected : .name
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: appState.hostSortMode == .name ? "textformat.abc" : "clock.arrow.circlepath")
                                .font(.caption)
                            Text(appState.hostSortMode == .name ? "A–Z" : "Recent")
                                .font(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Sort hosts by Name (A–Z) or Last Connected")

                    Button {
                        resetForm()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("New Session")
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter hosts or groups…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)

                Divider()

                List(selection: $selectedProfileID) {
                    ForEach(groupedProfiles, id: \.group) { section in
                        Section {
                            ForEach(section.items) { profile in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.displayTitle)
                                            .font(.body.weight(.medium))
                                        Text("\(profile.protocolType.displayName) • \(profile.host)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .tag(profile.id)
                                .simultaneousGesture(
                                    TapGesture(count: 2).onEnded {
                                        let sec = appState.loadSecret(for: profile.id)
                                        let openNewTab = appState.isConnected
                                        dismiss()
                                        Task {
                                            await appState.connect(profile: profile, secret: sec, inNewTab: openNewTab)
                                        }
                                    }
                                )
                                .contextMenu {
                                    Button("Connect in New Tab") {
                                        let sec = appState.loadSecret(for: profile.id)
                                        dismiss()
                                        Task {
                                            await appState.connect(profile: profile, secret: sec, inNewTab: true)
                                        }
                                    }
                                    Divider()
                                    Button("Delete Session", role: .destructive) {
                                        appState.deleteProfile(profile)
                                        if selectedProfileID == profile.id {
                                            resetForm()
                                        }
                                    }
                                }
                            }
                        } header: {
                            Label(section.group, systemImage: "folder")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onChange(of: selectedProfileID) { _, newID in
                    if let newID, let p = appState.profiles.first(where: { $0.id == newID }) {
                        loadIntoForm(p)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Button {
                            dismiss()
                            DispatchQueue.main.async {
                                appState.showImportSheet = true
                            }
                        } label: {
                            Label("Import…", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)
                        .help("Import from Termius, WinSCP, FileZilla, Cyberduck, SSH Config, CSV, or JSON")

                        Menu {
                            Button {
                                exportProfilesAsJSON()
                            } label: {
                                Label("Export as JSON (.json)…", systemImage: "curlybraces")
                            }
                            Button {
                                exportProfilesAsSSHConfig()
                            } label: {
                                Label("Export as SSH Config…", systemImage: "doc.text")
                            }
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .controlSize(.small)
                        .disabled(appState.profiles.isEmpty)
                        .help("Export saved sessions to JSON or OpenSSH Config")
                    }

                    if let feedback = importFeedback {
                        Text(feedback)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(8)
            }
            .frame(minWidth: 235, maxWidth: 280)

            // Right: Connection Form
            VStack(spacing: 0) {
                Form {
                    Section("General") {
                        TextField("Session Name (optional)", text: $name)
                        HStack {
                            TextField("Host Group", text: $group)
                            if !appState.existingGroups.isEmpty {
                                Menu {
                                    ForEach(appState.existingGroups, id: \.self) { g in
                                        Button(g) { group = g }
                                    }
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                .help("Choose existing group")
                            }
                        }
                        Picker("Protocol", selection: $protocolType) {
                            ForEach(ProtocolType.allCases) { proto in
                                Text(proto.displayName).tag(proto)
                            }
                        }
                        .onChange(of: protocolType) { _, newProto in
                            port = newProto.defaultPort
                        }
                    }

                    if protocolType == .s3 {
                        Section("Amazon S3 / S3-Compatible") {
                            TextField("Bucket Name", text: $s3Bucket)
                            TextField("Region (e.g. us-east-1, auto)", text: $s3Region)
                            TextField("Custom Endpoint (optional, e.g. R2/MinIO)", text: $s3Endpoint)
                            TextField("Access Key ID", text: $s3AccessKeyId)
                            SecureField("Secret Access Key", text: $secret)
                        }
                    } else if protocolType == .tftp {
                        Section("TFTP Server (UDP, No Authentication)") {
                            HStack {
                                TextField("Host name or IP", text: $host)
                                TextField("Port", value: $port, format: .number.grouping(.never))
                                    .frame(width: 72)
                            }
                            Text("TFTP uses UDP (default port 69) with no login. Use Drag & Drop to PUT files or the GET bar to download by filename.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Section("Server") {
                            HStack {
                                TextField(protocolType == .webdav ? "Host or https:// URL" : "Host name", text: $host)
                                TextField("Port", value: $port, format: .number.grouping(.never))
                                    .frame(width: 72)
                            }
                            TextField("Username", text: $username)
                                .textContentType(.username)

                            if protocolType == .sftp || protocolType == .scp || protocolType == .ssh {
                                Picker("Authentication", selection: $sshAuthKind) {
                                    Text("Password").tag(0)
                                    Text("Private Key").tag(1)
                                    Text("SSH Agent").tag(2)
                                }
                                .pickerStyle(.segmented)

                                if sshAuthKind == 0 {
                                    passwordSourceControls(fieldLabel: "Password")
                                } else if sshAuthKind == 1 {
                                    TextField("Private Key Path", text: $privateKeyPath)
                                    passwordSourceControls(fieldLabel: "Key Passphrase (optional)")
                                }
                            } else if protocolType == .ftp || protocolType == .ftps {
                                passwordSourceControls(fieldLabel: "Password (leave blank for anonymous)")
                                Picker("TLS Encryption", selection: $ftpTLSMode) {
                                    ForEach(FTPTLSMode.allCases, id: \.self) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                Toggle("Allow self-signed / insecure TLS certificates", isOn: $allowInsecureCerts)
                            } else if protocolType == .webdav {
                                passwordSourceControls(fieldLabel: "Password")
                                Toggle("Use HTTPS", isOn: $useHTTPS)
                                Toggle("Allow self-signed TLS certificates", isOn: $allowInsecureCerts)
                            }
                        }
                    }

                    Section("Paths") {
                        TextField("Initial Remote Directory", text: $initialRemotePath)
                    }

                    if protocolType == .sftp || protocolType == .scp || protocolType == .ssh {
                        Section("SSH Jump Host, Tunnels & Network Devices") {
                            Toggle("Network Device / Switch Mode (interactive SSH, no POSIX ls/cd)", isOn: $isNetworkDevice)
                                .toggleStyle(.checkbox)
                            Toggle("Allow Legacy SSH Algorithms (ssh-rsa / SHA-1 KEX for older switches)", isOn: $allowLegacySSH)
                                .toggleStyle(.checkbox)

                            TextField("Jump Host / Bastion (optional, e.g. user@bastion:22)", text: $jumpHost)

                            ForEach($sshTunnels) { $rule in
                                HStack(spacing: 8) {
                                    Toggle("", isOn: $rule.enabled)
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)
                                    Text(rule.summary)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button {
                                        sshTunnels.removeAll { $0.id == rule.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack(spacing: 6) {
                                Picker("", selection: $newTunnelDirection) {
                                    ForEach(TunnelDirection.allCases) { dir in
                                        Text(dir.displayName).tag(dir)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 105)

                                TextField("Local", value: $newTunnelLocalPort, format: .number.grouping(.never))
                                    .frame(width: 58)
                                Text("→")
                                    .foregroundStyle(.secondary)
                                TextField("Remote Host", text: $newTunnelRemoteHost)
                                TextField("Port", value: $newTunnelRemotePort, format: .number.grouping(.never))
                                    .frame(width: 58)

                                Button("Add") {
                                    let hostTrim = newTunnelRemoteHost.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !hostTrim.isEmpty, newTunnelLocalPort > 0, newTunnelRemotePort > 0 else { return }
                                    sshTunnels.append(SSHTunnelRule(
                                        direction: newTunnelDirection,
                                        localPort: newTunnelLocalPort,
                                        remoteHost: hostTrim,
                                        remotePort: newTunnelRemotePort
                                    ))
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .formStyle(.grouped)

                Divider()

                HStack {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)

                    Spacer()

                    Button("Save") {
                        let profile = buildProfile()
                        appState.saveProfile(profile, secret: pmProvider == .localVault ? secret : nil)
                        selectedProfileID = profile.id
                    }
                    .disabled(!isFormValid)

                    if appState.isConnected {
                        Button("Connect in New Tab") {
                            let profile = buildProfile()
                            let currentSecret = pmProvider == .localVault ? secret : ""
                            if pmProvider == .localVault, rememberPassword, selectedProfileID != nil, !currentSecret.isEmpty {
                                appState.saveProfile(profile, secret: currentSecret)
                            }
                            dismiss()
                            Task {
                                await appState.connect(profile: profile, secret: currentSecret, inNewTab: true)
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(!isFormValid)
                    } else {
                        Button("Connect") {
                            let profile = buildProfile()
                            let currentSecret = pmProvider == .localVault ? secret : ""
                            if pmProvider == .localVault, rememberPassword, selectedProfileID != nil, !currentSecret.isEmpty {
                                appState.saveProfile(profile, secret: currentSecret)
                            }
                            dismiss()
                            Task {
                                await appState.connect(profile: profile, secret: currentSecret, inNewTab: false)
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(!isFormValid)
                    }
                }
                .padding(12)
            }
            .frame(minWidth: 450)
        }
        .frame(width: 750, height: 550)
        .sheet(item: $localUnlockPrompt) { prompt in
            VaultUnlockSheet(appState: appState, prompt: prompt)
        }
    }

    private var isFormValid: Bool {
        if protocolType == .s3 {
            return !s3Bucket.trimmingCharacters(in: .whitespaces).isEmpty && !s3AccessKeyId.isEmpty
        }
        return !host.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func buildProfile() -> ConnectionProfile {
        let auth: AuthMethod
        switch protocolType {
        case .sftp, .scp, .ssh:
            if sshAuthKind == 1 {
                auth = .privateKey(path: privateKeyPath)
            } else if sshAuthKind == 2 {
                auth = .sshAgent
            } else {
                auth = .password
            }
        case .ftp, .ftps:
            auth = username.isEmpty ? .anonymous : .password
        case .webdav:
            auth = .password
        case .tftp:
            auth = .anonymous
        case .s3:
            auth = .awsCredentials(
                accessKeyId: s3AccessKeyId,
                region: s3Region,
                bucket: s3Bucket,
                endpoint: s3Endpoint.isEmpty ? nil : s3Endpoint
            )
        }

        let builtPasswordSource: PasswordManagerReference? = pmProvider == .localVault
            ? nil
            : PasswordManagerReference(
                provider: pmProvider,
                reference: pmReference.trimmingCharacters(in: .whitespacesAndNewlines),
                databasePath: pmProvider == .keepassXC ? pmDatabasePath.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            )

        return ConnectionProfile(
            id: selectedProfileID ?? UUID(),
            name: name,
            group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            protocolType: protocolType,
            host: protocolType == .s3 ? (s3Endpoint.isEmpty ? "s3.\(s3Region).amazonaws.com" : s3Endpoint) : host,
            port: port,
            username: username,
            authMethod: auth,
            initialRemotePath: initialRemotePath.isEmpty ? "/" : initialRemotePath,
            initialLocalPath: appState.localPath,
            ftpTLSMode: ftpTLSMode,
            useHTTPS: useHTTPS,
            allowInsecureCerts: allowInsecureCerts,
            passwordSource: builtPasswordSource,
            jumpHost: jumpHost.trimmingCharacters(in: .whitespacesAndNewlines),
            sshTunnels: sshTunnels,
            isNetworkDevice: isNetworkDevice,
            allowLegacySSH: allowLegacySSH,
            lastConnectedAt: appState.profiles.first(where: { $0.id == selectedProfileID })?.lastConnectedAt
        )
    }

    private func loadIntoForm(_ p: ConnectionProfile) {
        name = p.name
        group = p.group
        protocolType = p.protocolType
        host = p.host
        port = p.port
        username = p.username
        initialRemotePath = p.initialRemotePath
        ftpTLSMode = p.ftpTLSMode
        useHTTPS = p.useHTTPS
        allowInsecureCerts = p.allowInsecureCerts
        jumpHost = p.jumpHost
        sshTunnels = p.sshTunnels
        isNetworkDevice = p.isNetworkDevice
        allowLegacySSH = p.allowLegacySSH
        pmTestResult = nil

        if let source = p.passwordSource, source.provider != .localVault {
            pmProvider = source.provider
            pmReference = source.reference
            pmDatabasePath = source.databasePath ?? ""
            secret = ""
        } else {
            pmProvider = .localVault
            pmReference = ""
            pmDatabasePath = ""
            secret = appState.loadSecret(for: p.id)
        }

        switch p.authMethod {
        case .password, .anonymous:
            sshAuthKind = 0
        case .privateKey(let keyPath):
            sshAuthKind = 1
            privateKeyPath = keyPath
        case .sshAgent:
            sshAuthKind = 2
        case let .awsCredentials(ak, reg, bkt, ep):
            s3AccessKeyId = ak
            s3Region = reg
            s3Bucket = bkt
            s3Endpoint = ep ?? ""
        }
    }

    private func resetForm() {
        selectedProfileID = nil
        name = ""
        group = ""
        host = ""
        port = protocolType.defaultPort
        username = ""
        secret = ""
        pmProvider = .localVault
        pmReference = ""
        pmDatabasePath = ""
        pmTestResult = nil
        jumpHost = ""
        sshTunnels = []
        isNetworkDevice = false
        allowLegacySSH = false
        initialRemotePath = "/"
        s3AccessKeyId = ""
        s3Bucket = ""
        s3Endpoint = ""
    }

    @ViewBuilder
    private func passwordSourceControls(fieldLabel: String) -> some View {
        Picker("Password Source", selection: $pmProvider) {
            ForEach(PasswordManagerProvider.allCases) { provider in
                Text(provider.displayName).tag(provider)
            }
        }
        .onChange(of: pmProvider) { _, _ in
            pmTestResult = nil
        }

        if pmProvider == .localVault {
            SecureField(fieldLabel, text: $secret)
                .textContentType(.password)
            Toggle("Remember password in Encrypted Vault", isOn: $rememberPassword)
                .toggleStyle(.checkbox)
                .font(.caption)
        } else {
            let status = PasswordManagerResolver.cliStatus(for: pmProvider)
            HStack(spacing: 6) {
                Image(systemName: status.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(status.isAvailable ? .green : .orange)
                Text(status.hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if pmProvider == .keepassXC {
                HStack {
                    TextField("KeePassXC .kdbx path", text: $pmDatabasePath)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.title = "Select KeePassXC Database (.kdbx)"
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        if panel.runModal() == .OK, let url = panel.url {
                            pmDatabasePath = url.path
                        }
                    }
                    .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                TextField(pmProvider.referencePlaceholder, text: $pmReference)

                if pmProvider.supportsItemBrowse {
                    Button("Browse…") {
                        showPMBrowsePopover = true
                        runPMBrowse()
                    }
                    .controlSize(.small)
                    .disabled(!status.isAvailable)
                    .popover(isPresented: $showPMBrowsePopover, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Search \(pmProvider.displayName)…", text: $pmBrowseQuery)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { runPMBrowse() }
                                Button("Search") { runPMBrowse() }
                                    .controlSize(.small)
                            }
                            if pmIsBrowsing {
                                ProgressView("Loading items…")
                                    .frame(maxWidth: .infinity, minHeight: 100)
                            } else if let pmBrowseError {
                                Text(pmBrowseError)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else if pmBrowseItems.isEmpty {
                                Text("No items found.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 80)
                            } else {
                                List(pmBrowseItems) { item in
                                    Button {
                                        pmReference = pmProvider == .onePassword ? item.id : item.name
                                        if username.isEmpty && !item.username.isEmpty {
                                            username = item.username
                                        }
                                        showPMBrowsePopover = false
                                    } label: {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.name).font(.callout.weight(.medium))
                                            if !item.subtitle.isEmpty {
                                                Text(item.subtitle).font(.caption2).foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .frame(height: 180)
                            }
                        }
                        .padding(10)
                        .frame(width: 320)
                    }
                }

                Button {
                    runPMTestFetch()
                } label: {
                    if pmIsTesting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("Test")
                    }
                }
                .controlSize(.small)
                .disabled(pmReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pmIsTesting)
            }

            if let pmTestResult {
                Text(pmTestResult)
                    .font(.caption2)
                    .foregroundStyle(pmTestSucceeded ? .green : .red)
            }
        }
    }

    private func runPMTestFetch() {
        let ref = PasswordManagerReference(
            provider: pmProvider,
            reference: pmReference.trimmingCharacters(in: .whitespacesAndNewlines),
            databasePath: pmProvider == .keepassXC ? pmDatabasePath.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        )
        pmIsTesting = true
        pmTestResult = nil
        Task {
            do {
                let length = try await appState.testPasswordManagerFetch(reference: ref)
                pmTestSucceeded = true
                pmTestResult = "✓ Secret retrieved (\(length) chars) — not stored on disk."
            } catch let pmErr as PasswordManagerError {
                if case let .vaultLocked(provider, dbPath) = pmErr {
                    localUnlockPrompt = PendingVaultUnlockPrompt(
                        provider: provider,
                        databasePath: dbPath
                    ) {
                        localUnlockPrompt = nil
                        runPMTestFetch()
                    }
                } else {
                    pmTestSucceeded = false
                    pmTestResult = pmErr.localizedDescription
                }
            } catch {
                pmTestSucceeded = false
                pmTestResult = error.localizedDescription
            }
            pmIsTesting = false
        }
    }

    private func runPMBrowse() {
        pmIsBrowsing = true
        pmBrowseError = nil
        let provider = pmProvider
        let query = pmBrowseQuery
        Task {
            do {
                pmBrowseItems = try await appState.searchPasswordManagerItems(provider: provider, query: query)
            } catch let pmErr as PasswordManagerError {
                if case let .vaultLocked(p, db) = pmErr {
                    showPMBrowsePopover = false
                    localUnlockPrompt = PendingVaultUnlockPrompt(
                        provider: p,
                        databasePath: db
                    ) {
                        localUnlockPrompt = nil
                        showPMBrowsePopover = true
                        runPMBrowse()
                    }
                } else {
                    pmBrowseError = pmErr.localizedDescription
                }
            } catch {
                pmBrowseError = error.localizedDescription
            }
            pmIsBrowsing = false
        }
    }

    private func exportProfilesAsJSON() {
        guard let data = appState.exportProfilesJSON() else { return }
        let panel = NSSavePanel()
        panel.title = "Export Sessions (JSON)"
        panel.nameFieldStringValue = "niscalascp-sessions.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                importFeedback = "Exported \(appState.profiles.count) session(s) to \(url.lastPathComponent)"
            } catch {
                importFeedback = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportProfilesAsSSHConfig() {
        let sshText = appState.exportProfilesSSHConfig()
        let panel = NSSavePanel()
        panel.title = "Export Sessions (OpenSSH Config)"
        panel.nameFieldStringValue = "niscalascp_ssh_config"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try sshText.write(to: url, atomically: true, encoding: .utf8)
                let sshCount = appState.profiles.filter { $0.protocolType == .sftp || $0.protocolType == .scp }.count
                importFeedback = "Exported \(sshCount) SSH/SFTP host(s) to \(url.lastPathComponent)"
            } catch {
                importFeedback = "Export failed: \(error.localizedDescription)"
            }
        }
    }
}

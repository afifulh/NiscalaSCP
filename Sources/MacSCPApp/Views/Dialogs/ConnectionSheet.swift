import MacSCPCore
import SwiftUI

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
    @State private var sshAuthKind = 0 // 0 = password, 1 = key, 2 = agent
    @State private var privateKeyPath = "~/.ssh/id_ed25519"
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
            if lhs == "Ungrouped" { return false }
            if rhs == "Ungrouped" { return true }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
        return sortedKeys.map { key in
            let sortedItems = (dict[key] ?? []).sorted {
                $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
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

                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        let count = appState.importSSHConfig()
                        importFeedback = count > 0
                            ? "Imported \(count) host(s) into 'SSH Config'"
                            : "No new hosts found in ~/.ssh/config"
                    } label: {
                        Label("Import ~/.ssh/config", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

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

                            if protocolType == .sftp || protocolType == .scp {
                                Picker("Authentication", selection: $sshAuthKind) {
                                    Text("Password").tag(0)
                                    Text("Private Key").tag(1)
                                    Text("SSH Agent").tag(2)
                                }
                                .pickerStyle(.segmented)

                                if sshAuthKind == 0 {
                                    SecureField("Password", text: $secret)
                                } else if sshAuthKind == 1 {
                                    TextField("Private Key Path", text: $privateKeyPath)
                                    SecureField("Key Passphrase (optional)", text: $secret)
                                }
                            } else if protocolType == .ftp || protocolType == .ftps {
                                SecureField("Password (leave blank for anonymous)", text: $secret)
                                Picker("TLS Encryption", selection: $ftpTLSMode) {
                                    ForEach(FTPTLSMode.allCases, id: \.self) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                Toggle("Allow self-signed / insecure TLS certificates", isOn: $allowInsecureCerts)
                            } else if protocolType == .webdav {
                                SecureField("Password", text: $secret)
                                Toggle("Use HTTPS", isOn: $useHTTPS)
                                Toggle("Allow self-signed TLS certificates", isOn: $allowInsecureCerts)
                            }
                        }
                    }

                    Section("Paths") {
                        TextField("Initial Remote Directory", text: $initialRemotePath)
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
                        appState.saveProfile(profile, secret: secret)
                        selectedProfileID = profile.id
                    }
                    .disabled(!isFormValid)

                    if appState.isConnected {
                        Button("Connect in New Tab") {
                            let profile = buildProfile()
                            let currentSecret = secret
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
                            let currentSecret = secret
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
        case .sftp, .scp:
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
            allowInsecureCerts: allowInsecureCerts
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
        secret = appState.loadSecret(for: p.id)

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
        initialRemotePath = "/"
        s3AccessKeyId = ""
        s3Bucket = ""
        s3Endpoint = ""
    }
}

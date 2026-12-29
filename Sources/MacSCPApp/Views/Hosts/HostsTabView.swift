import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

enum HostsViewMode: String, CaseIterable, Identifiable {
    case grid
    case list
    var id: String { rawValue }
}

struct HostsTabView: View {
    @Bindable var appState: AppState
    @AppStorage("hostsViewMode") private var viewModeRaw: String = HostsViewMode.grid.rawValue
    @State private var searchQuery = ""
    @State private var collapsedGroups: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: "niscalascp.collapsedHostGroups") ?? []
    )
    @State private var showInspector = false
    @State private var editingProfileID: UUID?
    @State private var exportFeedback: String?

    private var viewMode: HostsViewMode {
        HostsViewMode(rawValue: viewModeRaw) ?? .grid
    }

    private var groupedProfiles: [(group: String, items: [ConnectionProfile])] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [ConnectionProfile]
        if query.isEmpty {
            filtered = appState.profiles
        } else {
            filtered = appState.profiles.filter { p in
                p.displayTitle.lowercased().contains(query)
                    || p.host.lowercased().contains(query)
                    || p.username.lowercased().contains(query)
                    || p.normalizedGroup.lowercased().contains(query)
                    || p.protocolType.displayName.lowercased().contains(query)
            }
        }

        let dict = Dictionary(grouping: filtered, by: \.normalizedGroup)
        let sortedKeys = dict.keys.sorted { lhs, rhs in
            if appState.hostSortMode == .lastConnected {
                let lhsLatest = (dict[lhs] ?? []).compactMap(\.lastConnectedAt).max() ?? .distantPast
                let rhsLatest = (dict[rhs] ?? []).compactMap(\.lastConnectedAt).max() ?? .distantPast
                if lhsLatest != rhsLatest { return lhsLatest > rhsLatest }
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
                    if lDate != rDate { return lDate > rDate }
                }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
            return (group: key, items: sortedItems)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topToolbar
                if let connectingMsg = appState.connectingStatusMessage {
                    Divider()
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(connectingMsg)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button("View Tab") {
                            appState.isHostsTabActive = false
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(MaterialTheme.primaryContainer.opacity(0.55))
                }
                Divider()
                ScrollView {
                    if appState.profiles.isEmpty {
                        emptyStateCard
                    } else if groupedProfiles.isEmpty {
                        noSearchMatchView
                    } else {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(groupedProfiles, id: \.group) { section in
                                let isExpanded = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || !collapsedGroups.contains(section.group)
                                VStack(alignment: .leading, spacing: 10) {
                                    groupHeader(group: section.group, count: section.items.count, isExpanded: isExpanded)
                                    if isExpanded {
                                        if viewMode == .grid {
                                            LazyVGrid(
                                                columns: [GridItem(.adaptive(minimum: 235, maximum: 320), spacing: 12)],
                                                spacing: 12
                                            ) {
                                                ForEach(section.items) { profile in
                                                    HostGridCard(
                                                        profile: profile,
                                                        isSelected: showInspector && editingProfileID == profile.id,
                                                        isConnecting: appState.connectingProfileID == profile.id,
                                                        onConnect: { connectTo(profile) },
                                                        onEdit: { openEditor(for: profile.id) },
                                                        onDuplicate: { duplicate(profile) },
                                                        onDelete: { delete(profile) },
                                                        onChangeIcon: { icon in
                                                            appState.updateProfileIcon(profileID: profile.id, icon: icon)
                                                        },
                                                        onUploadCustomIcon: {
                                                            if let path = HostIconStorage.pickAndStoreCustomIcon(for: profile.id) {
                                                                appState.updateProfileIcon(profileID: profile.id, icon: .custom, customIconPath: path)
                                                            }
                                                        }
                                                    )
                                                }
                                            }
                                        } else {
                                            VStack(spacing: 6) {
                                                ForEach(section.items) { profile in
                                                    HostListRow(
                                                        profile: profile,
                                                        isSelected: showInspector && editingProfileID == profile.id,
                                                        isConnecting: appState.connectingProfileID == profile.id,
                                                        onConnect: { connectTo(profile) },
                                                        onEdit: { openEditor(for: profile.id) },
                                                        onDuplicate: { duplicate(profile) },
                                                        onDelete: { delete(profile) },
                                                        onChangeIcon: { icon in
                                                            appState.updateProfileIcon(profileID: profile.id, icon: icon)
                                                        },
                                                        onUploadCustomIcon: {
                                                            if let path = HostIconStorage.pickAndStoreCustomIcon(for: profile.id) {
                                                                appState.updateProfileIcon(profileID: profile.id, icon: .custom, customIconPath: path)
                                                            }
                                                        }
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(18)
                    }
                }
                .background(MaterialTheme.surfaceBackground)
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)

            if showInspector {
                Divider()
                ConnectionSheet(
                    appState: appState,
                    initialProfileID: editingProfileID,
                    isEmbeddedInspector: true,
                    onCloseInspector: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showInspector = false
                        }
                    }
                )
                .frame(width: 480)
                .frame(maxHeight: .infinity)
                .background(MaterialTheme.surfaceCard)
                .clipped()
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius)
                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .onAppear {
            if appState.hostsTabShouldOpenNewForm {
                appState.hostsTabShouldOpenNewForm = false
                openEditor(for: nil)
            }
        }
        .onChange(of: appState.hostsTabShouldOpenNewForm) { _, shouldOpen in
            if shouldOpen {
                appState.hostsTabShouldOpenNewForm = false
                openEditor(for: nil)
            }
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Filter hosts, IPs, users, or groups…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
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
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
            )
            .frame(maxWidth: 320)

            Spacer()

            if let feedback = exportFeedback {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // Sort toggle
            Button {
                appState.hostSortMode = appState.hostSortMode == .name ? .lastConnected : .name
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: appState.hostSortMode == .name ? "textformat.abc" : "clock.arrow.circlepath")
                        .font(.caption)
                    Text(appState.hostSortMode == .name ? "A–Z" : "Recent")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .help("Sort hosts by Name (A–Z) or Last Connected")

            // Grid / List segmented toggle
            HStack(spacing: 2) {
                viewModeButton(.grid, icon: "square.grid.2x2", help: "Grid View")
                viewModeButton(.list, icon: "list.bullet", help: "List View")
            }
            .padding(2)
            .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))

            Button {
                appState.showImportSheet = true
            } label: {
                Label("Import…", systemImage: "square.and.arrow.down")
                    .font(.callout)
            }
            .controlSize(.regular)
            .help("Auto-scan & import from Termius, WinSCP, FileZilla, Cyberduck, Tabby, or SSH Config (⌥⌘I)")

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
                    .font(.callout)
            }
            .disabled(appState.profiles.isEmpty)

            Button {
                openEditor(for: nil)
            } label: {
                Label("New Host", systemImage: "plus")
                    .font(.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(MaterialTheme.surfaceCard)
    }

    private func viewModeButton(_ mode: HostsViewMode, icon: String, help: String) -> some View {
        let selected = viewMode == mode
        return Button {
            viewModeRaw = mode.rawValue
        } label: {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? MaterialTheme.onPrimaryContainer : .secondary)
                .frame(width: 28, height: 24)
                .background(
                    selected ? MaterialTheme.primaryContainer : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func groupHeader(group: String, count: Int, isExpanded: Bool) -> some View {
        Button {
            toggleGroup(group)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12)
                Image(systemName: isExpanded ? "folder.fill" : "folder")
                    .font(.subheadline)
                    .foregroundStyle(MaterialTheme.primary)
                Text(group)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("\(count)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(MaterialTheme.primaryContainer)
                    .frame(width: 64, height: 64)
                Image(systemName: "server.rack")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(MaterialTheme.onPrimaryContainer)
            }
            Text("No Saved Hosts Yet")
                .font(.title3.weight(.semibold))
            Text("Create your first SSH, SFTP, SCP, FTP, WebDAV, S3, or TFTP host — or auto-import from tools installed on this Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 10) {
                Button {
                    openEditor(for: nil)
                } label: {
                    Label("New Host", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    appState.showImportSheet = true
                } label: {
                    Label("Auto-Import from Mac", systemImage: "magnifyingglass.circle")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private var noSearchMatchView: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("No hosts match '\(searchQuery)'")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func toggleGroup(_ group: String) {
        if collapsedGroups.contains(group) {
            collapsedGroups.remove(group)
        } else {
            collapsedGroups.insert(group)
        }
        UserDefaults.standard.set(Array(collapsedGroups), forKey: "niscalascp.collapsedHostGroups")
    }

    private func openEditor(for id: UUID?) {
        editingProfileID = id
        if !showInspector {
            withAnimation(.easeInOut(duration: 0.22)) {
                showInspector = true
            }
        }
    }

    private func connectTo(_ profile: ConnectionProfile) {
        let sec = appState.loadSecret(for: profile.id)
        let openNewTab = appState.isConnected
        Task {
            await appState.connect(profile: profile, secret: sec, inNewTab: openNewTab)
        }
    }

    private func duplicate(_ profile: ConnectionProfile) {
        if let duplicated = appState.duplicateProfile(profile) {
            openEditor(for: duplicated.id)
        }
    }

    private func delete(_ profile: ConnectionProfile) {
        appState.deleteProfile(profile)
        if editingProfileID == profile.id {
            showInspector = false
            editingProfileID = nil
        }
    }

    private func exportProfilesAsJSON() {
        guard let data = appState.exportProfilesJSON() else { return }
        let panel = NSSavePanel()
        panel.title = "Export Sessions (JSON)"
        panel.nameFieldStringValue = "niscalascp-sessions.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            exportFeedback = "Exported \(appState.profiles.count) session(s) (JSON)"
        } catch {
            exportFeedback = "Export failed: \(error.localizedDescription)"
        }
    }

    private func exportProfilesAsSSHConfig() {
        let sshText = appState.exportProfilesSSHConfig()
        let panel = NSSavePanel()
        panel.title = "Export Sessions (OpenSSH Config)"
        panel.nameFieldStringValue = "niscalascp_ssh_config"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try sshText.write(to: url, atomically: true, encoding: .utf8)
            let sshCount = appState.profiles.filter { $0.protocolType == .sftp || $0.protocolType == .scp || $0.protocolType == .ssh }.count
            exportFeedback = "Exported \(sshCount) SSH/SFTP host(s)"
        } catch {
            exportFeedback = "Export failed: \(error.localizedDescription)"
        }
    }
}

private struct HostGridCard: View {
    let profile: ConnectionProfile
    let isSelected: Bool
    var isConnecting: Bool = false
    let onConnect: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onChangeIcon: (HostDeviceIcon) -> Void
    let onUploadCustomIcon: () -> Void

    @State private var isHovering = false

    private var subtitle: String {
        let userPrefix = profile.username.isEmpty ? "" : "\(profile.username)@"
        return "\(userPrefix)\(profile.host):\(profile.port)"
    }

    var body: some View {
        let resolvedIcon = HostDeviceIcon.resolve(for: profile)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                HostDeviceIconView(icon: resolvedIcon, customImagePath: profile.customIconPath, size: 38, cornerRadius: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayTitle)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                HostActionButtons(
                    isConnecting: isConnecting,
                    isHighlighted: isHovering || isSelected,
                    onConnect: onConnect,
                    onEdit: onEdit
                )
            }

            HStack(spacing: 6) {
                Text(profile.protocolType.displayName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(MaterialTheme.primaryContainer.opacity(0.65), in: Capsule())
                    .foregroundStyle(MaterialTheme.onPrimaryContainer)

                if profile.isNetworkDevice {
                    Image(systemName: "network")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("Network Device / Switch Mode")
                }

                Spacer()

                if let last = profile.lastConnectedAt {
                    Text(last, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(MaterialTheme.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    isSelected ? MaterialTheme.primary : (isHovering ? MaterialTheme.primary.opacity(0.45) : MaterialTheme.outlineVariant),
                    lineWidth: isSelected ? 1.75 : 1
                )
        )
        .shadow(
            color: (isHovering || isSelected) ? Color.black.opacity(0.06) : .clear,
            radius: (isHovering || isSelected) ? 5 : 0,
            y: 1
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2, perform: onConnect)
        .contextMenu {
            hostContextMenu(
                profile: profile,
                onConnect: onConnect,
                onEdit: onEdit,
                onDuplicate: onDuplicate,
                onDelete: onDelete,
                onChangeIcon: onChangeIcon,
                onUploadCustomIcon: onUploadCustomIcon
            )
        }
    }
}

private struct HostListRow: View {
    let profile: ConnectionProfile
    let isSelected: Bool
    var isConnecting: Bool = false
    let onConnect: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onChangeIcon: (HostDeviceIcon) -> Void
    let onUploadCustomIcon: () -> Void

    @State private var isHovering = false

    private var addressText: String {
        let userPrefix = profile.username.isEmpty ? "" : "\(profile.username)@"
        return "\(userPrefix)\(profile.host):\(profile.port)"
    }

    var body: some View {
        let resolvedIcon = HostDeviceIcon.resolve(for: profile)
        HStack(spacing: 12) {
            HostDeviceIconView(icon: resolvedIcon, customImagePath: profile.customIconPath, size: 30, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.displayTitle)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(addressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 180, alignment: .leading)

            Text(profile.protocolType.displayName)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(MaterialTheme.primaryContainer.opacity(0.65), in: Capsule())
                .foregroundStyle(MaterialTheme.onPrimaryContainer)

            Spacer()

            if let last = profile.lastConnectedAt {
                Text(last, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            HostActionButtons(
                isConnecting: isConnecting,
                isHighlighted: isHovering || isSelected,
                onConnect: onConnect,
                onEdit: onEdit
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? MaterialTheme.primaryContainer.opacity(0.35) : MaterialTheme.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSelected ? MaterialTheme.primary : (isHovering ? MaterialTheme.primary.opacity(0.4) : MaterialTheme.outlineVariant),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2, perform: onConnect)
        .contextMenu {
            hostContextMenu(
                profile: profile,
                onConnect: onConnect,
                onEdit: onEdit,
                onDuplicate: onDuplicate,
                onDelete: onDelete,
                onChangeIcon: onChangeIcon,
                onUploadCustomIcon: onUploadCustomIcon
            )
        }
    }
}

private struct HostActionButtons: View {
    let isConnecting: Bool
    let isHighlighted: Bool
    let onConnect: () -> Void
    let onEdit: () -> Void

    @State private var isHoveringConnect = false
    @State private var isHoveringEdit = false

    var body: some View {
        HStack(spacing: 6) {
            if isConnecting {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28, height: 28)
                    .help("Connecting…")
            } else {
                Button(action: onConnect) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isHoveringConnect ? Color.white : MaterialTheme.onPrimaryContainer)
                        .frame(width: 28, height: 28)
                        .background(
                            isHoveringConnect ? MaterialTheme.primary : MaterialTheme.primaryContainer,
                            in: Circle()
                        )
                        .overlay(
                            Circle()
                                .stroke(isHoveringConnect ? MaterialTheme.primary : Color.clear, lineWidth: 1)
                        )
                        .scaleEffect(isHoveringConnect ? 1.08 : 1.0)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isHoveringConnect = hovering
                    }
                }
                .help("Connect")
            }

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHoveringEdit ? MaterialTheme.primary : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        isHoveringEdit ? MaterialTheme.primary.opacity(0.16) : MaterialTheme.surfaceContainerHigh,
                        in: Circle()
                    )
                    .overlay(
                        Circle()
                            .stroke(isHoveringEdit ? MaterialTheme.primary.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .scaleEffect(isHoveringEdit ? 1.08 : 1.0)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHoveringEdit = hovering
                }
            }
            .help("Edit Host")
        }
        .opacity(isConnecting || isHighlighted || isHoveringConnect || isHoveringEdit ? 1 : 0.65)
    }
}

@MainActor
@ViewBuilder
private func hostContextMenu(
    profile: ConnectionProfile,
    onConnect: @escaping () -> Void,
    onEdit: @escaping () -> Void,
    onDuplicate: @escaping () -> Void,
    onDelete: @escaping () -> Void,
    onChangeIcon: @escaping (HostDeviceIcon) -> Void,
    onUploadCustomIcon: @escaping () -> Void
) -> some View {
    Button("Connect", action: onConnect)
    Button("Edit Host…", action: onEdit)
    Button("Duplicate Host", action: onDuplicate)
    if !profile.macAddress.trimmingCharacters(in: .whitespaces).isEmpty {
        Button("Wake Host (WoL)") {
            try? WakeOnLAN.send(mac: profile.macAddress)
        }
    }
    Menu {
        HostIconPickerMenuItems(
            currentIcon: profile.deviceIcon,
            onSelect: onChangeIcon,
            onUploadCustom: onUploadCustomIcon
        )
    } label: {
        Label("Change Icon…", systemImage: "paintbrush")
    }
    Divider()
    Button("Delete Host", role: .destructive, action: onDelete)
}

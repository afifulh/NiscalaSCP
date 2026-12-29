import MacSCPCore
import SwiftUI

private enum ActivityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case transfers = "Transfers"
    case archives = "Archives"
    var id: String { rawValue }
}

private enum UnifiedActivityEntry: Identifiable {
    case transfer(TransferItem)
    case archive(ArchiveActivityItem)

    var id: String {
        switch self {
        case .transfer(let t): return "t-\(t.id.uuidString)"
        case .archive(let a): return "a-\(a.id.uuidString)"
        }
    }

    var timestamp: Date {
        switch self {
        case .transfer(let t): return t.createdAt
        case .archive(let a): return a.startedAt
        }
    }
}

struct BottomPanelView: View {
    @Bindable var appState: AppState
    @State private var activityFilter: ActivityFilter = .all

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(BottomDrawerTab.allCases) { tab in
                        let selected = appState.bottomDrawerTab == tab
                        Button {
                            appState.bottomDrawerTab = tab
                        } label: {
                            Text(tabTitle(tab))
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? MaterialTheme.primaryContainer : Color.clear,
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? MaterialTheme.onPrimaryContainer : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(MaterialTheme.surfaceContainerHigh, in: Capsule())

                Spacer()

                if appState.bottomDrawerTab == .activity {
                    HStack(spacing: 8) {
                        Picker("Filter", selection: $activityFilter) {
                            ForEach(ActivityFilter.allCases) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 190)
                        .controlSize(.small)

                        Picker("Parallel", selection: $appState.maxConcurrentTransfers) {
                            Text("1x").tag(1)
                            Text("2x").tag(2)
                            Text("3x").tag(3)
                            Text("4x").tag(4)
                        }
                        .labelsHidden()
                        .frame(width: 56)
                        .controlSize(.small)
                        .help("Concurrent transfers")

                        Picker("Limit", selection: $appState.bandwidthLimitKBps) {
                            Text("Unlimited").tag(0)
                            Text("512 KB/s").tag(512)
                            Text("1 MB/s").tag(1024)
                            Text("5 MB/s").tag(5120)
                            Text("10 MB/s").tag(10240)
                        }
                        .labelsHidden()
                        .frame(width: 92)
                        .controlSize(.small)
                        .help("Bandwidth limit")

                        if !appState.transferQueue.isEmpty {
                            Button("Pause All") { appState.pauseAllTransfers() }
                                .controlSize(.small)
                            Button("Resume All") { appState.resumeAllTransfers() }
                                .controlSize(.small)
                        }
                        if appState.totalActivityCount > 0 {
                            Button("Clear Finished") { appState.clearCompletedTransfers() }
                                .controlSize(.small)
                        }
                    }
                }

                Button {
                    appState.showBottomDrawer = false
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .background(MaterialTheme.surfaceContainerHigh, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Hide bottom panel")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(MaterialTheme.surfaceCard)

            Divider()

            switch appState.bottomDrawerTab {
            case .terminal:
                EmbeddedTerminalView(appState: appState)
            case .activity:
                activityListView
            case .preview:
                FilePreviewView(appState: appState)
            case .logs:
                logListView
            }
        }
        .onChange(of: appState.bottomDrawerTab) { _, newTab in
            if newTab == .preview {
                appState.refreshPreviewForActiveSelection()
            }
        }
        .background(appState.bottomDrawerTab == .terminal ? MaterialTheme.terminalBackground : MaterialTheme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: MaterialTheme.cornerRadius)
                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
        )
    }

    private func tabTitle(_ tab: BottomDrawerTab) -> String {
        if tab == .activity && appState.totalActivityCount > 0 {
            return "Activity (\(appState.totalActivityCount))"
        }
        return tab.rawValue
    }

    private var filteredActivities: [UnifiedActivityEntry] {
        var entries: [UnifiedActivityEntry] = []
        if activityFilter == .all || activityFilter == .transfers {
            entries += appState.transferQueue.map { .transfer($0) }
        }
        if activityFilter == .all || activityFilter == .archives {
            entries += appState.archiveActivities.map { .archive($0) }
        }
        return entries.sorted { $0.timestamp > $1.timestamp }
    }

    private var activityListView: some View {
        Group {
            if filteredActivities.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text("No active or recent activity. Drag files to upload/download, or right-click remote items to compress/extract.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filteredActivities) { entry in
                            switch entry {
                            case .transfer(let item):
                                transferRow(item)
                            case .archive(let item):
                                archiveRow(item)
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
    }

    private func transferRow(_ item: TransferItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.direction == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                .foregroundStyle(item.direction == .upload ? MaterialTheme.primary : Color.green)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.fileName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Text(item.direction == .upload ? item.remotePath : item.localURL.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 180, alignment: .leading)

            Spacer()

            if item.status == .running {
                ProgressView(value: item.progress.fractionCompleted)
                    .frame(width: 100)
                Text("\(Int(item.progress.fractionCompleted * 100))%")
                    .font(.caption2)
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
                if !item.progress.formattedSpeed.isEmpty {
                    Text(
                        item.progress.formattedETA.isEmpty
                            ? item.progress.formattedSpeed
                            : "\(item.progress.formattedSpeed) • \(item.progress.formattedETA)"
                    )
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                Button("Pause") {
                    appState.pauseTransferItem(id: item.id)
                }
                .controlSize(.mini)
                Button("Cancel") {
                    appState.cancelTransferItem(id: item.id)
                }
                .controlSize(.mini)
            } else if item.status == .paused {
                Text("Paused")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Button("Resume") {
                    appState.resumeTransferItem(id: item.id)
                }
                .controlSize(.mini)
                Button("Cancel") {
                    appState.cancelTransferItem(id: item.id)
                }
                .controlSize(.mini)
            } else {
                Text(item.status.label)
                    .font(.caption2)
                    .foregroundStyle(statusColor(item.status))
                    .lineLimit(1)
                if case .failed = item.status {
                    Button("Retry") {
                        appState.retryTransfer(id: item.id)
                    }
                    .controlSize(.mini)
                } else if item.status == .cancelled {
                    Button("Retry") {
                        appState.retryTransfer(id: item.id)
                    }
                    .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(MaterialTheme.surfaceContainerHigh.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
    }

    private func archiveRow(_ item: ArchiveActivityItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.kind == .compress ? "archivebox.fill" : "arrow.up.doc.fill")
                .foregroundStyle(item.kind == .compress ? MaterialTheme.primary : Color.teal)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(item.kind.rawValue): \(item.archiveName)")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text(item.detail)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(MaterialTheme.surfaceCard, in: Capsule())
                        .foregroundStyle(.secondary)
                }
                Text(item.remotePath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 180, alignment: .leading)

            Spacer()

            switch item.status {
            case .running:
                if let frac = item.progressFraction {
                    ProgressView(value: frac)
                        .frame(width: 100)
                    Text("\(Int(frac * 100))%")
                        .font(.caption2)
                        .monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                    if !item.formattedBytesProgress.isEmpty {
                        Text(item.formattedBytesProgress)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                    Text(item.formattedBytesProgress.isEmpty ? "Running…" : item.formattedBytesProgress)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            case .completed:
                if let dur = item.durationSeconds {
                    Text(String(format: "Done (%.1fs)", dur))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.green)
                } else {
                    Text("Done")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            case .failed(let msg):
                Text("Failed: \(msg)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(MaterialTheme.surfaceContainerHigh.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
    }

    private var logListView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(appState.logs.reversed()) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text("[\(entry.level)]")
                            .foregroundStyle(entry.level == "ERROR" ? .red : (entry.level == "WARN" ? .orange : .secondary))
                        Text(entry.message)
                            .textSelection(.enabled)
                        Spacer()
                    }
                    .font(.caption)
                }
            }
            .padding(10)
        }
    }

    private func statusColor(_ status: TransferStatus) -> Color {
        switch status {
        case .completed: return .green
        case .failed: return .red
        case .cancelled, .paused: return .orange
        case .queued, .running: return .secondary
        }
    }
}

struct TransferStatusBar: View {
    @Bindable var appState: AppState

    var body: some View {
        HStack(spacing: 12) {
            if appState.isConnecting {
                ProgressView().controlSize(.small)
                Text("Connecting…")
                    .font(.caption)
            } else if let running = appState.runningTransfer {
                Text("\(running.direction.rawValue): \(running.fileName)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                ProgressView(value: running.progress.fractionCompleted)
                    .frame(width: 140)
                Text("\(Int(running.progress.fractionCompleted * 100))%")
                    .font(.caption)
                    .monospacedDigit()
                if !running.progress.formattedSpeed.isEmpty {
                    Text(
                        running.progress.formattedETA.isEmpty
                            ? running.progress.formattedSpeed
                            : "\(running.progress.formattedSpeed) • \(running.progress.formattedETA)"
                    )
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
            } else if let archive = appState.runningArchiveActivity {
                Text("\(archive.kind.rawValue): \(archive.archiveName)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if let frac = archive.progressFraction {
                    ProgressView(value: frac)
                        .frame(width: 120)
                    Text("\(Int(frac * 100))%")
                        .font(.caption)
                        .monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                }
                if !archive.formattedBytesProgress.isEmpty {
                    Text(archive.formattedBytesProgress)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else if appState.isConnected, let profile = appState.activeProfile {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                Text("Connected: \(profile.displayTitle) (\(profile.protocolType.displayName))")
                    .font(.caption.weight(.medium))
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 7, height: 7)
                Text("Disconnected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("Local: \(appState.localEntries.count)  •  Remote: \(appState.remoteEntries.count)")
                .font(.caption2)
                .foregroundStyle(.secondary)

            drawerTogglePill(tab: .terminal, label: "Terminal", icon: "terminal")
            drawerTogglePill(
                tab: .activity,
                label: appState.totalActivityCount == 0 ? "Activity" : "Activity (\(appState.totalActivityCount))",
                icon: "waveform.path.ecg"
            )
            drawerTogglePill(tab: .preview, label: "Preview", icon: "doc.text.magnifyingglass")
            drawerTogglePill(tab: .logs, label: "Log", icon: "list.bullet.rectangle")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(MaterialTheme.surfaceBackground)
    }

    private func drawerTogglePill(tab: BottomDrawerTab, label: String, icon: String) -> some View {
        let active = appState.showBottomDrawer && appState.bottomDrawerTab == tab
        return Button {
            if active {
                appState.showBottomDrawer = false
            } else {
                appState.bottomDrawerTab = tab
                appState.showBottomDrawer = true
            }
        } label: {
            Label(label, systemImage: icon)
                .font(.caption2.weight(active ? .semibold : .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    active ? MaterialTheme.primaryContainer : MaterialTheme.surfaceContainerHigh.opacity(0.75),
                    in: Capsule()
                )
                .foregroundStyle(active ? MaterialTheme.onPrimaryContainer : .secondary)
        }
        .buttonStyle(.plain)
    }
}

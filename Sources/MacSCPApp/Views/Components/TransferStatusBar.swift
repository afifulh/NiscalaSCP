import MacSCPCore
import SwiftUI

struct BottomPanelView: View {
    @Bindable var appState: AppState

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

                if appState.bottomDrawerTab == .queue {
                    HStack(spacing: 8) {
                        Picker("Parallel", selection: $appState.maxConcurrentTransfers) {
                            Text("1x").tag(1)
                            Text("2x").tag(2)
                            Text("3x").tag(3)
                            Text("4x").tag(4)
                        }
                        .labelsHidden()
                        .frame(width: 58)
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
                        .frame(width: 96)
                        .controlSize(.small)
                        .help("Bandwidth limit")

                        if !appState.transferQueue.isEmpty {
                            Button("Pause All") { appState.pauseAllTransfers() }
                                .controlSize(.small)
                            Button("Resume All") { appState.resumeAllTransfers() }
                                .controlSize(.small)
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
            case .queue:
                queueListView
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
        if tab == .queue && !appState.transferQueue.isEmpty {
            return "Queue (\(appState.transferQueue.count))"
        }
        return tab.rawValue
    }

    private var queueListView: some View {
        Group {
            if appState.transferQueue.isEmpty {
                Text("Transfer queue is empty. Drag files between panes or from Finder to upload/download.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(appState.transferQueue.reversed()) { item in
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
                    }
                    .padding(8)
                }
            }
        }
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
                    .foregroundStyle(.secondary)
                if !running.progress.formattedSpeed.isEmpty {
                    Text(
                        running.progress.formattedETA.isEmpty
                            ? running.progress.formattedSpeed
                            : "\(running.progress.formattedSpeed) • ETA \(running.progress.formattedETA)"
                    )
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                Button("Cancel") {
                    appState.cancelTransferItem(id: running.id)
                }
                .controlSize(.small)
            } else if appState.isConnected, let profile = appState.activeProfile {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                Text("Connected: \(profile.displayTitle) (\(profile.protocolType.displayName))")
                    .font(.caption.weight(.medium))
                if appState.isSyncWatching {
                    Label("Sync Active", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .foregroundStyle(Color.green)
                }
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 8, height: 8)
                Text("Ready — click Connect (⌘N) or + to open a session")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("Local: \(appState.localEntries.count)  •  Remote: \(appState.remoteEntries.count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            statusTogglePill(tab: .terminal, label: "Terminal", icon: "terminal")
            statusTogglePill(
                tab: .queue,
                label: appState.transferQueue.isEmpty ? "Queue" : "Queue (\(appState.transferQueue.count))",
                icon: "list.bullet.below.rectangle"
            )
            statusTogglePill(tab: .preview, label: "Preview", icon: "doc.text.magnifyingglass")
            statusTogglePill(tab: .logs, label: "Log", icon: "text.alignleft")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(MaterialTheme.surfaceBackground)
    }

    private func statusTogglePill(tab: BottomDrawerTab, label: String, icon: String) -> some View {
        let isActive = appState.showBottomDrawer && appState.bottomDrawerTab == tab
        return Button {
            toggleTab(tab)
        } label: {
            Label(label, systemImage: icon)
                .font(.caption.weight(isActive ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isActive ? MaterialTheme.primaryContainer : MaterialTheme.surfaceContainerHigh, in: Capsule())
                .foregroundStyle(isActive ? MaterialTheme.onPrimaryContainer : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func toggleTab(_ tab: BottomDrawerTab) {
        if appState.showBottomDrawer && appState.bottomDrawerTab == tab {
            appState.showBottomDrawer = false
        } else {
            appState.bottomDrawerTab = tab
            appState.showBottomDrawer = true
            if tab == .preview {
                appState.refreshPreviewForActiveSelection()
            }
        }
    }
}

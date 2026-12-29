import MacSCPCore
import SwiftUI

struct SessionTabBar: View {
    let appState: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Pinned Hosts Tab (Termius-style first tab, non-closable)
                Button {
                    appState.selectHostsTab()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(appState.isHostsTabActive ? MaterialTheme.primary : .secondary)
                        Text("Hosts")
                            .font(.subheadline.weight(appState.isHostsTabActive ? .semibold : .medium))
                            .foregroundStyle(appState.isHostsTabActive ? .primary : .secondary)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: MaterialTheme.pillRadius)
                            .fill(appState.isHostsTabActive ? MaterialTheme.surfaceCard : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MaterialTheme.pillRadius)
                            .stroke(
                                appState.isHostsTabActive ? MaterialTheme.primary.opacity(0.45) : MaterialTheme.outlineVariant,
                                lineWidth: appState.isHostsTabActive ? 1.5 : 1
                            )
                    )
                    .shadow(color: appState.isHostsTabActive ? Color.black.opacity(0.06) : .clear, radius: 3, y: 1)
                    .contentShape(RoundedRectangle(cornerRadius: MaterialTheme.pillRadius))
                }
                .buttonStyle(.plain)
                .help("Hosts Manager")

                Divider()
                    .frame(height: 22)
                    .padding(.horizontal, 2)

                ForEach(appState.tabs) { tab in
                    SessionTabChip(
                        tab: tab,
                        isSelected: !appState.isHostsTabActive && tab.id == appState.activeTabID,
                        canClose: appState.tabs.count > 1 || tab.isConnected,
                        onSelect: { appState.selectTab(id: tab.id) },
                        onClose: {
                            appState.requestCloseTab(id: tab.id)
                        }
                    )
                }

                Button {
                    appState.selectHostsTab(openNewHostForm: true)
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                        .frame(width: 34, height: 34)
                        .background(MaterialTheme.primaryContainer, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .help("New Host / Session Tab (⌘T)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .frame(height: 50)
        .background(MaterialTheme.surfaceBackground)
    }
}

private struct SessionTabChip: View {
    let tab: RemoteSessionTab
    let isSelected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false

    private var resolvedHostIcon: HostDeviceIcon? {
        guard let profile = tab.profile else { return nil }
        return HostDeviceIcon.resolve(for: profile)
    }

    var body: some View {
        HStack(spacing: 8) {
            if let icon = resolvedHostIcon {
                HostDeviceIconView(
                    icon: icon,
                    customImagePath: tab.profile?.customIconPath,
                    size: 20,
                    cornerRadius: 5
                )
            } else {
                Circle()
                    .fill(statusColor)
                    .frame(width: 9, height: 9)
            }

            if tab.isConnected || tab.isConnecting {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
            }

            if let badge = tab.protocolBadge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isSelected ? MaterialTheme.primary.opacity(0.18) : MaterialTheme.surfaceContainerHigh,
                        in: Capsule()
                    )
                    .foregroundStyle(isSelected ? MaterialTheme.primary : .secondary)
            }

            Text(tab.title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            if tab.isSyncWatching {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            Spacer(minLength: 4)

            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            isHovering ? Color.primary.opacity(0.08) : Color.clear,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .opacity(isSelected || isHovering ? 1 : 0.45)
                .help("Close Tab (⌘W)")
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 165, maxWidth: 260, minHeight: 36, maxHeight: 36)
        .background(
            RoundedRectangle(cornerRadius: MaterialTheme.pillRadius)
                .fill(isSelected ? MaterialTheme.surfaceCard : (isHovering ? MaterialTheme.surfaceContainerHigh : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: MaterialTheme.pillRadius)
                .stroke(
                    isSelected ? MaterialTheme.primary.opacity(0.45) : MaterialTheme.outlineVariant,
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 3, y: 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { isHovering = $0 }
    }

    private var statusColor: Color {
        if tab.isConnecting { return .orange }
        if tab.isConnected { return .green }
        return .secondary.opacity(0.45)
    }
}

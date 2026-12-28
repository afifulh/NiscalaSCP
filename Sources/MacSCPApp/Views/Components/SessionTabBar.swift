import SwiftUI

struct SessionTabBar: View {
    let appState: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(appState.tabs) { tab in
                    SessionTabChip(
                        tab: tab,
                        isSelected: tab.id == appState.activeTabID,
                        canClose: appState.tabs.count > 1 || tab.isConnected,
                        onSelect: { appState.selectTab(id: tab.id) },
                        onClose: {
                            Task { await appState.closeTab(id: tab.id) }
                        }
                    )
                }

                Button {
                    appState.addNewTab(openConnectionSheet: true)
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                        .frame(width: 34, height: 34)
                        .background(MaterialTheme.primaryContainer, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .help("New Session Tab (⌘T)")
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

    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)

            if let badge = tab.protocolBadge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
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
        .padding(.horizontal, 14)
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

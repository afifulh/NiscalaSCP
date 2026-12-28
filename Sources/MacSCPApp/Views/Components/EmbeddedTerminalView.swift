import SwiftUI

struct EmbeddedTerminalView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Always-Dark Material Terminal Header
            HStack(spacing: 10) {
                Circle()
                    .fill(appState.terminal.isRunning ? Color.green : Color.gray.opacity(0.5))
                    .frame(width: 8, height: 8)

                Text(appState.terminal.sessionLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.85))

                Spacer()

                if appState.canOpenSSHTerminal {
                    Button {
                        appState.autoFollowRemoteDir.toggle()
                    } label: {
                        Label("Follow Dir", systemImage: appState.autoFollowRemoteDir ? "link.circle.fill" : "link.circle")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                appState.autoFollowRemoteDir ? Color.green.opacity(0.25) : Color.white.opacity(0.08),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appState.autoFollowRemoteDir ? Color.green : Color.white.opacity(0.85))
                    .help("Automatically cd terminal when navigating Remote folders")
                }

                Button {
                    if appState.canOpenSSHTerminal && appState.terminal.sessionLabel.hasPrefix("SSH:") {
                        appState.terminal.changeDirectory(appState.remotePath)
                    } else {
                        appState.terminal.changeDirectory(appState.localPath)
                    }
                } label: {
                    Label("Sync Path", systemImage: "folder")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.85))
                .help("Change terminal directory to active pane path")

                if appState.canOpenSSHTerminal {
                    Button {
                        appState.reconnectEmbeddedSSHTerminal()
                    } label: {
                        Label("SSH", systemImage: "network")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(MaterialTheme.primary.opacity(0.25), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(red: 0.54, green: 0.71, blue: 0.98))
                    .help("Connect embedded terminal to remote SSH")
                }

                Button {
                    appState.terminal.startLocalShell(directory: appState.localPath)
                } label: {
                    Label("Local", systemImage: "laptopcomputer")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.85))
                .help("Restart local shell")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(MaterialTheme.terminalHeader)

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            NativeTerminalView(
                session: appState.terminal,
                sessionVersion: appState.terminal.sessionVersion
            )
            .background(MaterialTheme.terminalBackground)
        }
        .background(MaterialTheme.terminalBackground)
        .environment(\.colorScheme, .dark)
    }
}

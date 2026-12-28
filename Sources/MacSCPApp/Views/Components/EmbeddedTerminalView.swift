import SwiftUI

struct EmbeddedTerminalView: View {
    @Bindable var appState: AppState
    var isFullWindowSSH: Bool = false
    @State private var showSnippetsPopover = false
    @State private var newSnippetTitle = ""
    @State private var newSnippetCommand = ""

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

                if isFullWindowSSH, let profile = appState.activeProfile {
                    if !profile.jumpHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("via \(profile.jumpHost)")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(Color.white.opacity(0.75))
                    }
                    let enabledTunnels = profile.sshTunnels.filter(\.enabled).count
                    if enabledTunnels > 0 {
                        Text("\(enabledTunnels) tunnel\(enabledTunnels == 1 ? "" : "s")")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.22), in: Capsule())
                            .foregroundStyle(Color.green)
                    }
                }

                Spacer()

                // Snippets Popover Button
                Button {
                    showSnippetsPopover.toggle()
                } label: {
                    Label("Snippets", systemImage: "text.badge.star")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.85))
                .help("Run saved terminal command snippets")
                .popover(isPresented: $showSnippetsPopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Terminal Snippets")
                            .font(.headline)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(appState.terminalSnippets) { snippet in
                                    HStack(spacing: 6) {
                                        Button {
                                            appState.terminal.sendText(snippet.command + "\r")
                                            showSnippetsPopover = false
                                        } label: {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(snippet.title)
                                                    .font(.callout.weight(.medium))
                                                Text(snippet.command)
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            appState.removeTerminalSnippet(id: snippet.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                        .frame(maxHeight: 200)

                        Divider()

                        VStack(spacing: 6) {
                            TextField("Snippet name (e.g. Restart Nginx)", text: $newSnippetTitle)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            HStack(spacing: 6) {
                                TextField("Command (e.g. sudo systemctl reload nginx)", text: $newSnippetCommand)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                Button("Add") {
                                    appState.addTerminalSnippet(title: newSnippetTitle, command: newSnippetCommand)
                                    newSnippetTitle = ""
                                    newSnippetCommand = ""
                                }
                                .controlSize(.small)
                                .buttonStyle(.borderedProminent)
                                .disabled(newSnippetTitle.trimmingCharacters(in: .whitespaces).isEmpty || newSnippetCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 340)
                }

                // Terminal Font Zoom Controls
                HStack(spacing: 2) {
                    Button {
                        appState.zoomOutTerminal()
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white.opacity(0.8))
                    .help("Smaller Terminal Font (⌘-)")

                    Button {
                        appState.zoomInTerminal()
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white.opacity(0.8))
                    .help("Larger Terminal Font (⌘+)")
                }
                .background(Color.white.opacity(0.08), in: Capsule())

                if !isFullWindowSSH && appState.canOpenSSHTerminal {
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

                if !isFullWindowSSH {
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
                }

                if appState.canOpenSSHTerminal {
                    Button {
                        appState.reconnectEmbeddedSSHTerminal()
                    } label: {
                        Label(isFullWindowSSH ? "Reconnect" : "SSH", systemImage: isFullWindowSSH ? "arrow.clockwise" : "network")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(MaterialTheme.primary.opacity(0.25), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(red: 0.54, green: 0.71, blue: 0.98))
                    .help(isFullWindowSSH ? "Reconnect SSH Terminal" : "Connect embedded terminal to remote SSH")
                }

                if !isFullWindowSSH {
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
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(MaterialTheme.terminalHeader)

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            NativeTerminalView(
                session: appState.terminal,
                sessionVersion: appState.terminal.sessionVersion,
                fontSize: appState.terminalFontSize,
                useControlHBackspace: appState.activeProfile?.isNetworkDevice == true
                    || appState.activeProfile?.protocolType == .ssh
                    || appState.activeProfile?.protocolType == .scp,
                autoFocus: isFullWindowSSH
            )
            .background(MaterialTheme.terminalBackground)
        }
        .background(MaterialTheme.terminalBackground)
        .environment(\.colorScheme, .dark)
    }
}

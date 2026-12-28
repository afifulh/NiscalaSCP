import AppKit
import MacSCPCore
import SwiftUI

struct TFTPServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appState: AppState

    @State private var lanAddresses: [(interface: String, ip: String)] = []
    @State private var copiedIP: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(appState.isTFTPServerRunning ? Color.green.opacity(0.18) : MaterialTheme.primaryContainer)
                        .frame(width: 44, height: 44)
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.title2)
                        .foregroundStyle(appState.isTFTPServerRunning ? Color.green : MaterialTheme.onPrimaryContainer)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Built-in TFTP Server")
                        .font(.headline)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.isTFTPServerRunning ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(
                            appState.isTFTPServerRunning
                                ? "Running on UDP port \(String(appState.tftpBoundPort))"
                                : "Stopped"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if appState.isTFTPServerRunning {
                    Button("Stop Server") {
                        appState.stopTFTPServer()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                } else {
                    Button("Start Server") {
                        appState.startTFTPServer()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            // LAN IPs
            if !lanAddresses.isEmpty {
                HStack(spacing: 8) {
                    Text("LAN IP:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(lanAddresses, id: \.ip) { entry in
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(entry.ip, forType: .string)
                                    copiedIP = entry.ip
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("\(entry.interface): \(entry.ip)")
                                            .font(.caption)
                                            .monospacedDigit()
                                        Image(systemName: copiedIP == entry.ip ? "checkmark" : "doc.on.doc")
                                            .font(.caption2)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("Copy IP address")
                            }
                        }
                    }
                }
            }

            // Configuration
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Root Folder")
                        .font(.caption.weight(.semibold))
                        .frame(width: 85, alignment: .leading)
                    TextField("Root folder", text: $appState.tftpServerRootPath)
                        .textFieldStyle(.roundedBorder)
                        .disabled(appState.isTFTPServerRunning)
                    Button("Choose…") {
                        chooseFolder()
                    }
                    .disabled(appState.isTFTPServerRunning)
                }

                HStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Text("UDP Port")
                            .font(.caption.weight(.semibold))
                            .frame(width: 85, alignment: .leading)
                        TextField("6969", value: $appState.tftpServerPort, format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 84)
                            .disabled(appState.isTFTPServerRunning)
                    }

                    Toggle("Allow Uploads (WRQ / Write)", isOn: $appState.tftpServerAllowWrite)
                        .disabled(appState.isTFTPServerRunning)
                }

                Text("Note: Port 6969 works without root privileges on macOS. Port 69 requires running with sudo.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(MaterialTheme.surfaceContainerHigh.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))

            // Live Transfer Log
            HStack {
                Text("Live Transfer Log")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.tftpServerEvents.isEmpty {
                    Button("Clear") {
                        appState.tftpServerEvents.removeAll()
                    }
                    .controlSize(.mini)
                }
            }

            Group {
                if appState.tftpServerEvents.isEmpty {
                    Text("No TFTP requests yet. Waiting for devices on UDP port \(String(appState.isTFTPServerRunning ? Int(appState.tftpBoundPort) : appState.tftpServerPort))…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(appState.tftpServerEvents.reversed()) { ev in
                                HStack(spacing: 8) {
                                    Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Text(ev.direction)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(
                                            ev.direction == "GET" ? MaterialTheme.primaryContainer : Color.green.opacity(0.2),
                                            in: Capsule()
                                        )
                                    Text(ev.clientIP)
                                        .monospacedDigit()
                                    Text(ev.filename)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(ev.bytes > 0 ? ByteCountFormatter.string(fromByteCount: ev.bytes, countStyle: .file) : "")
                                        .foregroundStyle(.secondary)
                                    Text(ev.status)
                                        .foregroundStyle(ev.isError ? .red : .green)
                                }
                                .font(.caption)
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .frame(height: 150)
            .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
            )

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 600, height: 500)
        .onAppear {
            lanAddresses = TFTPServer.localIPv4Addresses()
            if appState.tftpServerRootPath.isEmpty {
                appState.tftpServerRootPath = appState.localPath
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: appState.tftpServerRootPath)
        if panel.runModal() == .OK, let url = panel.url {
            appState.tftpServerRootPath = url.path
        }
    }
}

import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

struct SyslogServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appState: AppState

    @State private var searchText = ""
    @State private var minSeverityFilter: Int = 7 // 7 = all up to DEBUG

    private var filteredMessages: [SyslogMessage] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.syslogMessages.filter { msg in
            guard msg.severity.rawValue <= minSeverityFilter else { return false }
            if q.isEmpty { return true }
            return msg.message.lowercased().contains(q)
                || msg.sourceIP.lowercased().contains(q)
                || msg.hostname.lowercased().contains(q)
                || msg.tag.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: appState.isSyslogServerRunning ? "tray.full.fill" : "tray.full")
                    .font(.title3)
                    .foregroundStyle(appState.isSyslogServerRunning ? .green : MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Syslog Receiver")
                        .font(.headline)
                    Text(appState.isSyslogServerRunning
                         ? "Listening on UDP :\(String(appState.syslogBoundPort)) • \(appState.syslogMessages.count) message(s) buffered"
                         : "Receive real-time RFC 3164 / RFC 5424 syslog messages from routers, switches & servers")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                HStack(spacing: 6) {
                    Text("UDP Port")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("5514", value: $appState.syslogListenPort, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 68)
                        .disabled(appState.isSyslogServerRunning)
                }

                if appState.isSyslogServerRunning {
                    Button("Stop") { appState.stopSyslogServer() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                } else {
                    Button("Start") { appState.startSyslogServer() }
                        .buttonStyle(.borderedProminent)
                }

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            // Filter bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter by IP, host, tag, or message…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                Picker("Severity", selection: $minSeverityFilter) {
                    Text("All (Debug+)").tag(7)
                    Text("Info+").tag(6)
                    Text("Notice+").tag(5)
                    Text("Warn+").tag(4)
                    Text("Error+").tag(3)
                    Text("Critical+").tag(2)
                }
                .frame(width: 120)
                .controlSize(.small)

                Toggle("Pause", isOn: $appState.syslogPaused)
                    .toggleStyle(.button)
                    .controlSize(.small)

                Button("Export…") { exportLogs() }
                    .controlSize(.small)
                    .disabled(filteredMessages.isEmpty)

                Button("Clear") { appState.syslogMessages.removeAll() }
                    .controlSize(.small)
                    .disabled(appState.syslogMessages.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(MaterialTheme.surfaceBackground)

            Divider()

            if filteredMessages.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(appState.isSyslogServerRunning
                         ? "Waiting for syslog packets on UDP :\(String(appState.syslogBoundPort))… (Port 514 requires sudo; 5514 works without root)"
                         : "Start the Syslog Receiver to capture live logs from network devices and servers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(filteredMessages.reversed()) { msg in
                            HStack(alignment: .top, spacing: 8) {
                                Text(msg.receivedAt.formatted(date: .omitted, time: .standard))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .leading)

                                Text(msg.severity.label)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(severityColor(msg.severity).opacity(0.15), in: Capsule())
                                    .foregroundStyle(severityColor(msg.severity))
                                    .frame(width: 56)

                                Text(msg.hostname)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 115, alignment: .leading)
                                    .lineLimit(1)

                                Text(msg.tag.isEmpty ? msg.message : "[\(msg.tag)] \(msg.message)")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(MaterialTheme.surfaceCard.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .padding(10)
                }
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .frame(width: 760, height: 540)
    }

    private func severityColor(_ sev: SyslogSeverity) -> Color {
        switch sev {
        case .emergency, .alert, .critical, .error: return .red
        case .warning: return .orange
        case .notice: return MaterialTheme.primary
        case .info: return .green
        case .debug: return .secondary
        }
    }

    private func exportLogs() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "niscalascp-syslog.log"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let lines = filteredMessages.map { msg in
            let ts = ISO8601DateFormatter().string(from: msg.receivedAt)
            return "\(ts) [\(msg.severity.label)] \(msg.sourceIP) \(msg.hostname) \(msg.tag): \(msg.message)"
        }.joined(separator: "\n")
        try? lines.write(to: url, atomically: true, encoding: .utf8)
    }
}

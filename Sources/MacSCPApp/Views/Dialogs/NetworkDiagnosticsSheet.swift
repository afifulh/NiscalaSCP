import MacSCPCore
import SwiftUI

struct NetworkDiagnosticsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0 // 0 = Ping, 1 = Traceroute, 2 = TCP Ports, 3 = DNS
    @State private var targetHost = "1.1.1.1"
    @State private var pingCount = 4
    @State private var portsInput = "22, 80, 443, 3389, 5432, 8080"
    @State private var dnsRecordType: DNSRecordType = .A

    @State private var isRunning = false
    @State private var outputText = ""
    @State private var portResults: [PortCheckResult] = []
    @State private var errorText: String?
    @State private var activeTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "stethoscope")
                    .font(.title3)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Network Diagnostics")
                        .font(.headline)
                    Text("Ping, Traceroute, TCP Port Check & DNS Lookup")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") {
                    activeTask?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Picker("", selection: $selectedTab) {
                    Text("Ping").tag(0)
                    Text("Traceroute").tag(1)
                    Text("TCP Port Check").tag(2)
                    Text("DNS Lookup").tag(3)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                HStack(spacing: 8) {
                    TextField("Hostname or IP (e.g. 1.1.1.1 or github.com)", text: $targetHost)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                        .onSubmit { runDiagnostic() }

                    if selectedTab == 0 {
                        Stepper("Count: \(pingCount)", value: $pingCount, in: 1...20)
                            .font(.caption)
                            .fixedSize()
                    } else if selectedTab == 3 {
                        Picker("Type", selection: $dnsRecordType) {
                            ForEach(DNSRecordType.allCases) { rt in
                                Text(rt.rawValue).tag(rt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 85)
                    }

                    if isRunning {
                        Button("Stop") {
                            activeTask?.cancel()
                            isRunning = false
                        }
                        .tint(.red)
                    } else {
                        Button("Run") { runDiagnostic() }
                            .buttonStyle(.borderedProminent)
                            .disabled(targetHost.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if selectedTab == 2 {
                    HStack(spacing: 8) {
                        Text("Ports")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        TextField("22, 80, 443, 3389, 5432", text: $portsInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                    }
                }

                if let errorText {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if selectedTab == 2 {
                    portResultsView
                } else {
                    textOutputView
                }
            }
            .padding(14)
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 660, height: 520)
        .onDisappear { activeTask?.cancel() }
    }

    private var textOutputView: some View {
        ZStack(alignment: .topLeading) {
            if isRunning && outputText.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Running diagnostic against \(targetHost)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if outputText.isEmpty {
                Text("Enter a hostname or IP address and click Run.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    Text(outputText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
    }

    private var portResultsView: some View {
        ZStack {
            if isRunning {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Probing TCP ports on \(targetHost)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if portResults.isEmpty {
                Text("Enter comma-separated ports and click Run to test TCP reachability.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(portResults) { res in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(res.isOpen ? Color.green : Color.red.opacity(0.7))
                                    .frame(width: 8, height: 8)
                                Text("TCP \(String(res.port))")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(width: 90, alignment: .leading)
                                Text(res.serviceHint.isEmpty ? "—" : res.serviceHint)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if res.isOpen, let ms = res.latencyMs {
                                    Text(String(format: "OPEN (%.1f ms)", ms))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(.green)
                                } else {
                                    Text("CLOSED / TIMEOUT")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
    }

    private func runDiagnostic() {
        activeTask?.cancel()
        errorText = nil
        outputText = ""
        portResults = []
        isRunning = true

        let target = targetHost
        let tab = selectedTab
        let count = pingCount
        let ports = NetworkDiagnostics.parsePortList(portsInput)
        let record = dnsRecordType

        activeTask = Task {
            do {
                switch tab {
                case 0:
                    let out = try await NetworkDiagnostics.runPing(target: target, count: count)
                    if !Task.isCancelled { outputText = out }
                case 1:
                    let out = try await NetworkDiagnostics.runTraceroute(target: target)
                    if !Task.isCancelled { outputText = out }
                case 2:
                    guard !ports.isEmpty else {
                        throw NetworkDiagnosticsError.processFailed("Specify at least one valid TCP port (1–65535).")
                    }
                    let res = try await NetworkDiagnostics.checkTCPPorts(target: target, ports: ports)
                    if !Task.isCancelled { portResults = res }
                default:
                    let out = try await NetworkDiagnostics.runDNSLookup(target: target, recordType: record)
                    if !Task.isCancelled { outputText = out }
                }
            } catch {
                if !Task.isCancelled { errorText = error.localizedDescription }
            }
            if !Task.isCancelled { isRunning = false }
        }
    }
}

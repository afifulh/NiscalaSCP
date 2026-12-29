import AppKit
import MacSCPCore
import SwiftUI

struct SSLInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hostInput = "github.com"
    @State private var isInspecting = false
    @State private var result: SSLInspectionResult?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.title3)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("HTTP / SSL Certificate Inspector")
                        .font(.headline)
                    Text("Inspect TLS certificate chain, expiry countdown, SHA-256 fingerprint & HTTP status")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("Host or URL (e.g. github.com or 10.0.0.5:8443)", text: $hostInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                        .onSubmit { runInspect() }

                    Button(isInspecting ? "Inspecting…" : "Inspect") {
                        runInspect()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isInspecting || hostInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if let errorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if isInspecting {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Performing TLS handshake with \(hostInput)…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let res = result {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Label(
                                    res.isTrustedBySystem ? "Trusted by macOS" : "Untrusted / Self-Signed",
                                    systemImage: res.isTrustedBySystem ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((res.isTrustedBySystem ? Color.green : Color.orange).opacity(0.16), in: Capsule())
                                .foregroundStyle(res.isTrustedBySystem ? .green : .orange)

                                if let days = res.daysRemaining {
                                    let expColor: Color = days < 0 ? .red : (days <= 30 ? .orange : .green)
                                    Text(days < 0 ? "Expired \(-days)d ago" : "Expires in \(days) days")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(expColor.opacity(0.16), in: Capsule())
                                        .foregroundStyle(expColor)
                                }

                                if let code = res.httpStatusCode {
                                    Text("HTTP \(code)")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(MaterialTheme.primaryContainer, in: Capsule())
                                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                                }
                                Spacer()
                            }

                            VStack(spacing: 0) {
                                detailRow("Endpoint", "\(res.host):\(String(res.port))")
                                Divider()
                                detailRow("Subject", res.subject)
                                Divider()
                                detailRow("Issuer", res.issuer)
                                Divider()
                                if let from = res.validFrom {
                                    detailRow("Valid From", from.formatted(date: .abbreviated, time: .shortened))
                                    Divider()
                                }
                                if let until = res.validUntil {
                                    detailRow("Valid Until", until.formatted(date: .abbreviated, time: .shortened))
                                    Divider()
                                }
                                detailRow("Serial", res.serialNumber)
                                Divider()
                                detailRow("SHA-256", res.sha256Fingerprint)
                                if let srv = res.httpServerHeader, !srv.isEmpty {
                                    Divider()
                                    detailRow("HTTP Server", srv)
                                }
                            }
                            .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                            if !res.chainSummaries.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Certificate Chain (\(res.chainSummaries.count))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(Array(res.chainSummaries.enumerated()), id: \.offset) { idx, name in
                                        HStack(spacing: 6) {
                                            Text("\(idx + 1).")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                            Text(name)
                                                .font(.caption)
                                                .textSelection(.enabled)
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                } else {
                    Text("Enter a domain or host:port and click Inspect to verify its TLS certificate and HTTP status.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(14)
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 640, height: 500)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func runInspect() {
        isInspecting = true
        errorMessage = nil
        result = nil
        let input = hostInput
        Task {
            do {
                result = try await SSLInspector.inspect(rawInput: input)
            } catch {
                errorMessage = error.localizedDescription
            }
            isInspecting = false
        }
    }
}

import MacSCPCore
import SwiftUI

struct HostKeyVerificationSheet: View {
    let prompt: PendingHostKeyPrompt
    let onTrust: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch prompt.result {
            case .unknown(let info):
                HStack(spacing: 10) {
                    Image(systemName: "key.fill")
                        .font(.title2)
                        .foregroundStyle(MaterialTheme.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Verify SSH Host Key")
                            .font(.headline)
                        Text("First time connecting to \(info.hostKeyIdentifier)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                fingerprintBox(info: info, expected: nil)

                Text("Are you sure you want to trust this server and save its fingerprint?")
                    .font(.callout)

            case let .mismatched(expected, actual):
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.title)
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WARNING: Remote Host Identification Has Changed!")
                            .font(.headline)
                            .foregroundStyle(.red)
                        Text("Someone could be intercepting your connection (MITM), or the server key was rotated.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                fingerprintBox(info: actual, expected: expected)

            case .matched:
                EmptyView()
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Trust & Connect", action: onTrust)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func fingerprintBox(info: SSHHostKeyInfo, expected: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Host: \(info.hostKeyIdentifier)")
                .font(.callout.weight(.medium))
            Text("Algorithm: \(info.keyType)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Fingerprint: \(info.sha256Fingerprint)")
                .font(.caption)
                .textSelection(.enabled)
            if let expected {
                Text("Expected: \(expected)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
    }
}

import AppKit
import MacSCPCore
import SwiftUI

struct SSHKeyManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var keys: [SSHKeyEntry] = []
    @State private var newKeyName = "id_ed25519_niscala"
    @State private var newKeyType: SSHKeyType = .ed25519
    @State private var newKeyComment = "\(NSUserName())@\(Host.current().localizedName ?? "mac")"
    @State private var newKeyPassphrase = ""
    @State private var statusMessage: String?
    @State private var isError = false
    @State private var isDeploying = false

    private var canDeployToActiveHost: Bool {
        guard appState.isConnected, let proto = appState.activeProfile?.protocolType else { return false }
        return proto == .sftp || proto == .scp || proto == .ssh
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                    .font(.title3)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SSH Key Manager")
                        .font(.headline)
                    Text("Manage keys in ~/.ssh, generate Ed25519/RSA-4096 pairs, and deploy via ssh-copy-id")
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

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Generate New Key Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Generate New Key Pair")
                            .font(.subheadline.weight(.semibold))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Filename (in ~/.ssh/)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                TextField("id_ed25519_work", text: $newKeyName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Algorithm")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $newKeyType) {
                                    ForEach(SSHKeyType.allCases) { t in
                                        Text(t.displayName).tag(t)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 170)
                            }
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Comment")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                TextField("user@host", text: $newKeyComment)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Passphrase (optional)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                SecureField("Leave empty for no passphrase", text: $newKeyPassphrase)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                            }
                        }

                        HStack {
                            Text("Private keys are saved with strict 0600 permissions and never overwrite existing files.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Generate Key") { generateKey() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(newKeyName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(12)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                    if let statusMessage {
                        HStack(spacing: 6) {
                            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(isError ? .red : .green)
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(isError ? .red : .secondary)
                        }
                    }

                    // Existing Keys List
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Keys in ~/.ssh (\(keys.count))")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                keys = SSHKeyManager.listKeys()
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .controlSize(.small)
                        }

                        if keys.isEmpty {
                            Text("No public keys (*.pub) found in ~/.ssh. Generate one above.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 80)
                                .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                        } else {
                            ForEach(keys) { key in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(key.name)
                                            .font(.callout.weight(.semibold))
                                        if !key.keyTypeSummary.isEmpty {
                                            Text(key.keyTypeSummary)
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(MaterialTheme.primaryContainer.opacity(0.65), in: Capsule())
                                                .foregroundStyle(MaterialTheme.onPrimaryContainer)
                                        }
                                        Spacer()
                                        Button {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(key.publicKeyContent, forType: .string)
                                            isError = false
                                            statusMessage = "Copied public key '\(key.name).pub' to clipboard."
                                        } label: {
                                            Label("Copy Public Key", systemImage: "doc.on.doc")
                                                .font(.caption)
                                        }
                                        .controlSize(.small)

                                        Button {
                                            deployKey(key)
                                        } label: {
                                            Label("Copy to Active Host", systemImage: "arrow.up.forward.app")
                                                .font(.caption)
                                        }
                                        .controlSize(.small)
                                        .disabled(!canDeployToActiveHost || isDeploying)
                                        .help(canDeployToActiveHost
                                              ? "Append to ~/.ssh/authorized_keys on \(appState.activeTab.title)"
                                              : "Connect to an SFTP/SCP/SSH host first to deploy")
                                    }

                                    Text(key.fingerprint)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                .padding(10)
                                .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 680, height: 560)
        .onAppear { keys = SSHKeyManager.listKeys() }
    }

    private func generateKey() {
        do {
            let created = try SSHKeyManager.generateKey(
                name: newKeyName,
                type: newKeyType,
                comment: newKeyComment,
                passphrase: newKeyPassphrase
            )
            newKeyPassphrase = ""
            keys = SSHKeyManager.listKeys()
            isError = false
            statusMessage = "Generated '\(created.name)' (\(created.fingerprint))."
        } catch {
            isError = true
            statusMessage = error.localizedDescription
        }
    }

    private func deployKey(_ key: SSHKeyEntry) {
        isDeploying = true
        statusMessage = nil
        Task {
            do {
                try await appState.deploySSHPublicKey(key.publicKeyContent)
                isError = false
                statusMessage = "Deployed '\(key.name).pub' to \(appState.activeTab.title) (~/.ssh/authorized_keys)."
            } catch {
                isError = true
                statusMessage = "Deploy failed: \(error.localizedDescription)"
            }
            isDeploying = false
        }
    }
}

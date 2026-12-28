import MacSCPCore
import SwiftUI

struct VaultUnlockSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState
    let prompt: PendingVaultUnlockPrompt

    @State private var masterPassword = ""
    @State private var isUnlocking = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(MaterialTheme.primaryContainer)
                        .frame(width: 40, height: 40)
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Unlock \(prompt.provider.displayName)")
                        .font(.headline)
                    if let db = prompt.databasePath, !db.isEmpty {
                        Text(URL(fileURLWithPath: db).lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Enter your master password to unlock this CLI session.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SecureField("Master Password", text: $masterPassword)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitUnlock()
                }

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Label("Kept in RAM only until NiscalaSCP quits — never written to disk.", systemImage: "shield.lefthalf.filled")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack {
                Button("Cancel") {
                    appState.pendingVaultUnlockPrompt = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    submitUnlock()
                } label: {
                    if isUnlocking {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.horizontal, 8)
                    } else {
                        Text("Unlock & Continue")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(masterPassword.isEmpty || isUnlocking)
            }
        }
        .padding(18)
        .frame(width: 400)
    }

    private func submitUnlock() {
        guard !masterPassword.isEmpty, !isUnlocking else { return }
        isUnlocking = true
        errorText = nil
        let pass = masterPassword
        Task {
            do {
                try await appState.unlockPasswordManager(
                    provider: prompt.provider,
                    databasePath: prompt.databasePath,
                    masterPassword: pass
                )
                appState.pendingVaultUnlockPrompt = nil
                dismiss()
                await prompt.onUnlocked()
            } catch {
                errorText = error.localizedDescription
                isUnlocking = false
            }
        }
    }
}

import SwiftUI

struct UpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    var body: some View {
        let updater = appState.updater
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(MaterialTheme.primaryContainer)
                        .frame(width: 44, height: 44)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.title2)
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("NiscalaSCP Software Update")
                        .font(.headline)
                    Text("Installed version: v\(updater.currentVersionString)  •  GitHub: \(GitHubUpdater.repoOwner)/\(GitHubUpdater.repoName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            switch updater.state {
            case .idle:
                Text("Click 'Check Now' to check GitHub Releases for a newer version.")
                    .font(.callout)

            case .checking:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Checking GitHub Releases…")
                        .font(.callout)
                }

            case .upToDate(let current):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("NiscalaSCP v\(current) is up to date.")
                        .font(.callout.weight(.medium))
                }

            case .updateAvailable(let version):
                VStack(alignment: .leading, spacing: 8) {
                    Text("New Version Available: v\(version)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(MaterialTheme.primary)
                    if let release = updater.latestRelease, !release.notes.isEmpty {
                        ScrollView {
                            Text(release.notes)
                                .font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 140)
                        .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                    }
                }

            case .downloading(let progress):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloading update from GitHub…")
                        .font(.callout)
                    ProgressView(value: progress)
                }

            case .verifying:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Verifying SHA-256 checksum…")
                        .font(.callout)
                }

            case .installing:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Installing update & restarting NiscalaSCP…")
                        .font(.callout)
                }

            case .failed(let msg):
                Text(msg)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Spacer(minLength: 4)

            HStack {
                if let url = updater.latestRelease?.htmlURL {
                    Link("View on GitHub", destination: url)
                        .font(.caption)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                if case .updateAvailable(let ver) = updater.state {
                    Button("Skip This Version") {
                        updater.skipVersion(ver)
                        dismiss()
                    }
                    Button("Download & Install") {
                        Task {
                            await updater.downloadAndInstall {
                                appState.terminateAllSessionsSync()
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Check Now") {
                        Task { await updater.checkForUpdates(silent: false) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(updater.state == .checking || updater.state == .verifying || updater.state == .installing)
                }
            }
        }
        .padding(20)
        .frame(width: 480, height: 320)
        .onAppear {
            if updater.state == .idle {
                Task { await updater.checkForUpdates(silent: false) }
            }
        }
    }
}

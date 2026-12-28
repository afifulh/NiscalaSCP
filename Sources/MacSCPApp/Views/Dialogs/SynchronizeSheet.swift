import MacSCPCore
import SwiftUI

struct SynchronizeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var direction: SyncDirection = .localToRemote
    @State private var deleteExtraneous = false
    @State private var actions: [SyncActionItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Synchronize Directories")
                        .font(.headline)
                    Text("\(appState.localPath)  ↔  \(appState.remotePath)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }

            HStack(spacing: 14) {
                Picker("Direction", selection: $direction) {
                    ForEach(SyncDirection.allCases) { dir in
                        Text(dir.rawValue).tag(dir)
                    }
                }
                .frame(width: 260)
                .onChange(of: direction) { _, _ in recomputePlan() }

                Toggle("Delete extraneous files", isOn: $deleteExtraneous)
                    .disabled(direction == .bidirectional)
                    .onChange(of: deleteExtraneous) { _, _ in recomputePlan() }

                Spacer()
            }

            Divider()

            if actions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                    Text("Directories are already in sync.")
                        .font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach($actions) { $item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: $item.isSelected)
                                .labelsHidden()
                            Image(systemName: icon(for: item.operation))
                                .foregroundStyle(color(for: item.operation))
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.fileName)
                                    .font(.callout.weight(.medium))
                                Text("\(item.operation.rawValue) • \(item.reason)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                let selectedCount = actions.filter(\.isSelected).count
                Text("\(selectedCount) of \(actions.count) action(s) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Synchronize (\(selectedCount))") {
                    appState.executeSyncActions(actions)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedCount == 0)
            }
        }
        .padding(18)
        .frame(width: 600, height: 460)
        .onAppear { recomputePlan() }
    }

    private func recomputePlan() {
        actions = DirectorySyncPlanner.plan(
            localDir: appState.localPath,
            localEntries: appState.localEntries,
            remoteDir: appState.remotePath,
            remoteEntries: appState.remoteEntries,
            direction: direction,
            deleteExtraneous: deleteExtraneous
        )
    }

    private func icon(for op: SyncOperationType) -> String {
        switch op {
        case .upload: return "arrow.up.circle.fill"
        case .download: return "arrow.down.circle.fill"
        case .deleteLocal, .deleteRemote: return "trash.fill"
        }
    }

    private func color(for op: SyncOperationType) -> Color {
        switch op {
        case .upload: return MaterialTheme.primary
        case .download: return .green
        case .deleteLocal, .deleteRemote: return .red
        }
    }
}

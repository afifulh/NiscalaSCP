import MacSCPCore
import SwiftUI

public struct PendingFileDiff: Identifiable {
    public let id = UUID()
    public let localEntry: FileEntry
    public let remoteEntry: FileEntry
    public let diff: FileDiffResult
}

struct FileDiffSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: PendingFileDiff
    let onUploadLocal: () -> Void
    let onDownloadRemote: () -> Void

    @State private var onlyChanges = false

    private var displayedRows: [SideBySideDiffRow] {
        onlyChanges ? item.diff.rows.filter { $0.kind != .unchanged } : item.diff.rows
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(MaterialTheme.primaryContainer)
                        .frame(width: 38, height: 38)
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare Files (Local vs Remote)")
                        .font(.headline)
                    HStack(spacing: 8) {
                        if item.diff.isIdentical {
                            Label("Files are identical", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        } else {
                            Text("+\(item.diff.addedCount) added")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                            Text("-\(item.diff.removedCount) removed")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                            Text("~\(item.diff.modifiedCount) modified")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Spacer()

                Toggle("Only changes", isOn: $onlyChanges)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
            .padding(14)

            Divider()

            // Column headers
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("LOCAL")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(MaterialTheme.primaryContainer, in: Capsule())
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                    Text(item.localEntry.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)

                Divider()

                HStack(spacing: 6) {
                    Text("REMOTE")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(MaterialTheme.primaryContainer, in: Capsule())
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                    Text(item.remoteEntry.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }
            .frame(height: 32)
            .background(MaterialTheme.surfaceContainerHigh)

            Divider()

            // Side-by-side lines
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(displayedRows) { row in
                        HStack(spacing: 0) {
                            diffCell(
                                lineNumber: row.leftNumber,
                                text: row.leftText,
                                bg: leftBackground(for: row.kind)
                            )
                            Divider()
                            diffCell(
                                lineNumber: row.rightNumber,
                                text: row.rightText,
                                bg: rightBackground(for: row.kind)
                            )
                        }
                    }
                }
                .frame(minWidth: 880)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))

            Divider()

            // Footer
            HStack {
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Spacer()

                if !item.diff.isIdentical {
                    Button {
                        onDownloadRemote()
                        dismiss()
                    } label: {
                        Label("Use Remote (Download)", systemImage: "arrow.down.circle")
                    }

                    Button {
                        onUploadLocal()
                        dismiss()
                    } label: {
                        Label("Use Local (Upload)", systemImage: "arrow.up.circle")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(12)
        }
        .frame(width: 920, height: 600)
    }

    private func diffCell(lineNumber: Int?, text: String, bg: Color) -> some View {
        HStack(spacing: 8) {
            Text(lineNumber.map(String.init) ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 38, alignment: .trailing)
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(bg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func leftBackground(for kind: DiffLineKind) -> Color {
        switch kind {
        case .removed: return Color.red.opacity(0.16)
        case .modified: return Color.orange.opacity(0.15)
        default: return .clear
        }
    }

    private func rightBackground(for kind: DiffLineKind) -> Color {
        switch kind {
        case .added: return Color.green.opacity(0.16)
        case .modified: return Color.orange.opacity(0.15)
        default: return .clear
        }
    }
}

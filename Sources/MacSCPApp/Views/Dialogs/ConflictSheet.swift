import MacSCPCore
import SwiftUI

struct ConflictSheet: View {
    let prompt: PendingConflictPrompt
    @State private var applyToAll = false

    var body: some View {
        let c = prompt.conflict
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.doc.fill")
                    .font(.title2)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("File Already Exists")
                        .font(.headline)
                    Text(c.fileName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                fileInfoBox(
                    title: c.direction == .upload ? "Local (Source)" : "Remote (Source)",
                    size: c.sourceSize,
                    modified: c.sourceModified
                )
                fileInfoBox(
                    title: c.direction == .upload ? "Remote (Existing)" : "Local (Existing)",
                    size: c.destinationSize,
                    modified: c.destinationModified
                )
            }

            Toggle("Apply to all remaining conflicts in this batch", isOn: $applyToAll)
                .font(.callout)

            HStack(spacing: 8) {
                Button("Skip") {
                    prompt.resolve(.skip, applyToAll)
                }
                Button("Keep Both") {
                    prompt.resolve(.keepBoth, applyToAll)
                }
                Button("Overwrite if Newer") {
                    prompt.resolve(.overwriteIfNewer, applyToAll)
                }
                Spacer()
                Button("Overwrite") {
                    prompt.resolve(.overwrite, applyToAll)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func fileInfoBox(title: String, size: Int64, modified: Date?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Size: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))")
                .font(.callout)
                .monospacedDigit()
            Text("Modified: \(modified?.formatted(date: .abbreviated, time: .shortened) ?? "—")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
    }
}

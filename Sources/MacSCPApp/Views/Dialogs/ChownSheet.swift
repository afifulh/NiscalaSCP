import MacSCPCore
import SwiftUI

struct ChownSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: FileEntry
    let onApply: (String?, String?) -> Void

    @State private var ownerText: String
    @State private var groupText: String

    init(entry: FileEntry, onApply: @escaping (String?, String?) -> Void) {
        self.entry = entry
        self.onApply = onApply
        _ownerText = State(initialValue: entry.owner ?? "")
        _groupText = State(initialValue: entry.group ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Change Owner (chown)")
                .font(.headline)
            Text(entry.name)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Owner (username or UID)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. root, www-data, 1000", text: $ownerText)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Group (group name or GID)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. staff, www-data, 1000 (optional)", text: $groupText)
                        .textFieldStyle(.roundedBorder)
                }
            }
            .padding(12)
            .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Apply") {
                    let o = ownerText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let g = groupText.trimmingCharacters(in: .whitespacesAndNewlines)
                    onApply(o.isEmpty ? nil : o, g.isEmpty ? nil : g)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(
                    ownerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && groupText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
        .padding(18)
        .frame(width: 360)
    }
}

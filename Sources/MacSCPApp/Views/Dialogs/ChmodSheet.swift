import MacSCPCore
import SwiftUI

struct ChmodSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: FileEntry
    let onApply: (UInt16) -> Void

    @State private var mode: UInt16
    @State private var octalText: String

    init(entry: FileEntry, onApply: @escaping (UInt16) -> Void) {
        self.entry = entry
        self.onApply = onApply
        let initial = entry.permissions ?? (entry.isDirectory ? 0o755 : 0o644)
        _mode = State(initialValue: initial)
        _octalText = State(initialValue: String(format: "%04o", initial))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Permissions (chmod)")
                .font(.headline)
            Text(entry.name)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    Text("Read").font(.caption.weight(.semibold))
                    Text("Write").font(.caption.weight(.semibold))
                    Text("Execute").font(.caption.weight(.semibold))
                }
                permissionRow(title: "Owner", r: 0o400, w: 0o200, x: 0o100)
                permissionRow(title: "Group", r: 0o040, w: 0o020, x: 0o010)
                permissionRow(title: "Others", r: 0o004, w: 0o002, x: 0o001)
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Text("Octal:")
                TextField("0644", text: $octalText)
                    .font(.body)
                    .monospacedDigit()
                    .frame(width: 90)
                    .onChange(of: octalText) { _, newValue in
                        if let parsed = UInt16(newValue, radix: 8) {
                            mode = parsed & 0o7777
                        }
                    }
                Spacer()
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Apply") {
                    onApply(mode)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    @ViewBuilder
    private func permissionRow(title: String, r: UInt16, w: UInt16, x: UInt16) -> some View {
        GridRow {
            Text(title)
            Toggle("", isOn: bitBinding(r)).labelsHidden()
            Toggle("", isOn: bitBinding(w)).labelsHidden()
            Toggle("", isOn: bitBinding(x)).labelsHidden()
        }
    }

    private func bitBinding(_ bit: UInt16) -> Binding<Bool> {
        Binding(
            get: { (mode & bit) != 0 },
            set: { enabled in
                if enabled {
                    mode |= bit
                } else {
                    mode &= ~bit
                }
                octalText = String(format: "%04o", mode)
            }
        )
    }
}

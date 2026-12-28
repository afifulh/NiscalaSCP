import MacSCPCore
import SwiftUI

struct PathBarView: View {
    let title: String
    let badge: String?
    @Binding var path: String
    let onSubmit: (String) -> Void
    let onUp: () -> Void
    let onRefresh: () -> Void

    @State private var draftPath: String = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(MaterialTheme.onPrimaryContainer)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(MaterialTheme.primaryContainer, in: Capsule())

            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                    .foregroundStyle(.secondary)
            }

            Button(action: onUp) {
                Image(systemName: "arrow.up")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(MaterialTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Parent Directory")

            TextField("Path", text: $draftPath)
                .textFieldStyle(.plain)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                .focused($isEditing)
                .onSubmit {
                    onSubmit(draftPath)
                }

            Button(action: onRefresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(MaterialTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Refresh")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(MaterialTheme.surfaceCard)
        .onAppear { draftPath = path }
        .onChange(of: path) { _, newValue in
            if !isEditing {
                draftPath = newValue
            }
        }
    }
}

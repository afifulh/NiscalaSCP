import MacSCPCore
import SwiftUI

struct PathBarView: View {
    let title: String
    let badge: String?
    @Binding var path: String
    var canCreateFolder: Bool = true
    var onNewFolder: (() -> Void)? = nil
    var onActivate: (() -> Void)? = nil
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

            Button {
                onActivate?()
                onUp()
            } label: {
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
                .onChange(of: isEditing) { _, focused in
                    if focused { onActivate?() }
                }
                .onSubmit {
                    onActivate?()
                    onSubmit(draftPath)
                }

            if let onNewFolder {
                Button {
                    onActivate?()
                    onNewFolder()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                        .frame(width: 26, height: 26)
                        .background(MaterialTheme.surfaceContainerHigh, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canCreateFolder)
                .help("New Folder in \(title)")
            }

            Button {
                onActivate?()
                onRefresh()
            } label: {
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

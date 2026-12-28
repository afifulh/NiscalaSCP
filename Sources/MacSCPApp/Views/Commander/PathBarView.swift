import MacSCPCore
import SwiftUI

struct PathBarView: View {
    let title: String
    let badge: String?
    @Binding var path: String
    var canCreateFolder: Bool = true
    var favorites: [String] = []
    var onToggleFavorite: (() -> Void)? = nil
    var onSelectFavorite: ((String) -> Void)? = nil
    var onNewFolder: (() -> Void)? = nil
    var onActivate: (() -> Void)? = nil
    let onSubmit: (String) -> Void
    let onUp: () -> Void
    let onRefresh: () -> Void

    @State private var draftPath: String = ""
    @State private var isEditingPath = false
    @State private var showFavoritesPopover = false
    @FocusState private var isTextFieldFocused: Bool

    private var isCurrentFavorited: Bool {
        favorites.contains(path)
    }

    private var breadcrumbSegments: [(label: String, fullPath: String)] {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" {
            return [("/", "/")]
        }
        var items: [(String, String)] = [("/", "/")]
        var running = ""
        for part in trimmed.split(separator: "/") {
            running += "/\(part)"
            items.append((String(part), running))
        }
        return items
    }

    var body: some View {
        HStack(spacing: 6) {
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

            if isEditingPath {
                TextField("Path", text: $draftPath)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                    .focused($isTextFieldFocused)
                    .onSubmit {
                        onActivate?()
                        isEditingPath = false
                        onSubmit(draftPath)
                    }
                    .onExitCommand {
                        draftPath = path
                        isEditingPath = false
                    }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(Array(breadcrumbSegments.enumerated()), id: \.offset) { idx, seg in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            Button {
                                onActivate?()
                                onSubmit(seg.fullPath)
                            } label: {
                                Text(seg.label)
                                    .font(.callout.weight(idx == breadcrumbSegments.count - 1 ? .medium : .regular))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.001))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                .onTapGesture(count: 2) {
                    beginEditing()
                }
            }

            Button {
                if isEditingPath {
                    isEditingPath = false
                    onSubmit(draftPath)
                } else {
                    beginEditing()
                }
            } label: {
                Image(systemName: isEditingPath ? "checkmark" : "pencil")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(MaterialTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(.plain)
            .help(isEditingPath ? "Go to Path" : "Edit Path Manually")

            if let onToggleFavorite, let onSelectFavorite {
                Button {
                    showFavoritesPopover.toggle()
                } label: {
                    Image(systemName: isCurrentFavorited ? "star.fill" : "star")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isCurrentFavorited ? Color.yellow : Color.secondary)
                        .frame(width: 26, height: 26)
                        .background(MaterialTheme.surfaceContainerHigh, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Favorite Folders")
                .popover(isPresented: $showFavoritesPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            onToggleFavorite()
                            showFavoritesPopover = false
                        } label: {
                            Label(
                                isCurrentFavorited ? "Remove '\(path)'" : "Bookmark '\(path)'",
                                systemImage: isCurrentFavorited ? "star.slash" : "star.fill"
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(MaterialTheme.primaryContainer.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))

                        if !favorites.isEmpty {
                            Divider()
                            Text("Bookmarked Folders")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            ForEach(favorites, id: \.self) { fav in
                                Button {
                                    showFavoritesPopover = false
                                    onActivate?()
                                    onSelectFavorite(fav)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "folder.fill")
                                            .font(.caption)
                                            .foregroundStyle(MaterialTheme.primary)
                                        Text(fav)
                                            .font(.callout)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                            }
                        } else {
                            Text("No bookmarked folders yet for this host.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(10)
                    .frame(minWidth: 240, maxWidth: 340)
                }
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
            if !isEditingPath {
                draftPath = newValue
            }
        }
    }

    private func beginEditing() {
        onActivate?()
        draftPath = path
        isEditingPath = true
        isTextFieldFocused = true
    }
}

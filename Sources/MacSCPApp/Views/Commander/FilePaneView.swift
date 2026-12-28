import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

public enum FileSortField: String, CaseIterable, Identifiable {
    case name = "Name"
    case size = "Size"
    case modified = "Modified"
    case created = "Created"
    public var id: String { rawValue }
}

struct FilePaneView: View {
    let pane: ActivePane
    let currentPath: String
    let entries: [FileEntry]
    @Binding var selection: Set<String>
    let isLoading: Bool
    let isActive: Bool
    let supportsChmod: Bool
    let supportsChown: Bool
    var supportsSSHCommands: Bool = false
    var supportsS3Presign: Bool = false
    let onActivate: () -> Void
    let onOpenDirectory: (FileEntry) -> Void
    let onTransferSelected: ([FileEntry]) -> Void
    let onOpenFile: ((FileEntry) -> Void)?
    var onQuickLook: ((FileEntry) -> Void)? = nil
    var onPreviewInPanel: ((FileEntry) -> Void)? = nil
    var onSelectionSingleFile: ((FileEntry) -> Void)? = nil
    var onCompare: ((FileEntry) -> Void)? = nil
    var onCopyPath: ((FileEntry) -> Void)? = nil
    var onCopySCPCommand: ((FileEntry) -> Void)? = nil
    var onCalculateSize: ((FileEntry) -> Void)? = nil
    var onCompress: (([FileEntry], String) -> Void)? = nil
    var onExtract: ((FileEntry) -> Void)? = nil
    var onCopyPresignedURL: ((FileEntry, Int) -> Void)? = nil
    let onNewFolder: () -> Void
    let onRename: (FileEntry) -> Void
    let onChmod: (FileEntry) -> Void
    let onChown: (FileEntry) -> Void
    let onDelete: ([FileEntry]) -> Void
    let onDropItems: ([String], String?) -> Bool
    let onDropFinderURLs: ([URL], String?) -> Bool

    @State private var sortOrder: [KeyPathComparator<FileEntry>] = [
        KeyPathComparator(\FileEntry.name, order: .forward)
    ]
    @State private var isDropTargeted = false
    @State private var hoveredDropFolderID: String?

    private var sortedEntries: [FileEntry] {
        entries.sorted { lhs, rhs in
            // Keep directories grouped before files like WinSCP / Finder
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            for comparator in sortOrder {
                let res = comparator.compare(lhs, rhs)
                if res != .orderedSame {
                    return res == .orderedAscending
                }
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        ZStack {
            Table(sortedEntries, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.name) { entry in
                    HStack(spacing: 6) {
                        Image(systemName: iconName(for: entry))
                            .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
                            .frame(width: 16)
                        Text(entry.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 1)
                    .background(
                        hoveredDropFolderID == entry.id
                            ? MaterialTheme.primary.opacity(0.20)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .contentShape(Rectangle())
                    .onDrag {
                        let payload = dragPayload(for: entry)
                        return NSItemProvider(object: payload as NSString)
                    }
                    .onDrop(of: [.fileURL, .plainText], isTargeted: Binding(
                        get: { hoveredDropFolderID == entry.id },
                        set: { targeted in
                            if entry.isDirectory {
                                hoveredDropFolderID = targeted ? entry.id : (hoveredDropFolderID == entry.id ? nil : hoveredDropFolderID)
                            }
                        }
                    )) { providers in
                        guard entry.isDirectory else { return false }
                        return handleDrop(providers, targetFolder: entry.path)
                    }
                }
                .width(min: 170, ideal: 240)

                TableColumn("Size", value: \.size) { entry in
                    Text(entry.formattedSize)
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 65, ideal: 80, max: 105)

                TableColumn("Modified", value: \.sortModifiedTimestamp) { entry in
                    Text(formatDate(entry.modifiedDate))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 115, ideal: 135, max: 165)

                TableColumn("Created", value: \.sortCreatedTimestamp) { entry in
                    Text(formatDate(entry.createdDate))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 115, ideal: 135, max: 165)

                TableColumn("Owner", value: \.formattedOwnerGroup) { entry in
                    Text(entry.formattedOwnerGroup)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .width(min: 85, ideal: 105, max: 145)

                TableColumn("Permissions") { entry in
                    Text(entry.formattedPermissions)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .width(min: 78, ideal: 88, max: 105)
            }
            .contextMenu(forSelectionType: String.self) { selectedIDs in
                let targets = entries.filter { selectedIDs.contains($0.id) }
                if !targets.isEmpty {
                    if targets.count == 1, let first = targets.first, !first.isDirectory {
                        if let onOpenFile {
                            Button(pane == .remote ? "Edit / Preview (Auto-Upload)" : "Open / Edit") {
                                onOpenFile(first)
                            }
                        }
                        if let onPreviewInPanel {
                            Button("Preview in Bottom Panel") {
                                onPreviewInPanel(first)
                            }
                        }
                        if let onQuickLook {
                            Button("Quick Look (⌘Y)") {
                                onQuickLook(first)
                            }
                        }
                        if let onCompare {
                            Button(pane == .remote ? "Compare with Local…" : "Compare with Remote…") {
                                onCompare(first)
                            }
                        }
                    }
                    Button(pane == .local ? "Upload to Remote" : "Download to Local") {
                        onTransferSelected(targets)
                    }
                    Divider()
                    if let first = targets.first {
                        if let onCopyPath {
                            Button("Copy Full Path") { onCopyPath(first) }
                        }
                        if pane == .remote, supportsSSHCommands, let onCopySCPCommand {
                            Button("Copy scp Command") { onCopySCPCommand(first) }
                        }
                        if pane == .remote, supportsS3Presign, !first.isDirectory, let onCopyPresignedURL {
                            Menu("Copy S3 Pre-signed URL") {
                                Button("Valid 1 Hour") { onCopyPresignedURL(first, 3600) }
                                Button("Valid 24 Hours") { onCopyPresignedURL(first, 86400) }
                                Button("Valid 7 Days") { onCopyPresignedURL(first, 604800) }
                            }
                        }
                    }
                    if pane == .remote, supportsSSHCommands {
                        if targets.count == 1, let first = targets.first, first.isDirectory, let onCalculateSize {
                            Button("Calculate Folder Size (du -sh)") { onCalculateSize(first) }
                        }
                        if let onCompress {
                            Menu("Compress Remote") {
                                Button("Compress as .tar.gz") { onCompress(targets, "tar.gz") }
                                Button("Compress as .zip") { onCompress(targets, "zip") }
                            }
                        }
                        if targets.count == 1, let first = targets.first, !first.isDirectory, isArchiveFile(first.name), let onExtract {
                            Button("Extract Archive Here") { onExtract(first) }
                        }
                    }
                    Divider()
                    if targets.count == 1, let first = targets.first {
                        Button("Rename…") { onRename(first) }
                        if supportsChmod {
                            Button("Permissions (chmod)…") { onChmod(first) }
                        }
                        if supportsChown {
                            Button("Change Owner (chown)…") { onChown(first) }
                        }
                    }
                    Button("Delete…", role: .destructive) {
                        onDelete(targets)
                    }
                    Divider()
                }
                Menu("Sort By") {
                    Button("Name (A → Z)") { sortOrder = [KeyPathComparator(\FileEntry.name, order: .forward)] }
                    Button("Name (Z → A)") { sortOrder = [KeyPathComparator(\FileEntry.name, order: .reverse)] }
                    Divider()
                    Button("Size (Largest First)") { sortOrder = [KeyPathComparator(\FileEntry.size, order: .reverse)] }
                    Button("Size (Smallest First)") { sortOrder = [KeyPathComparator(\FileEntry.size, order: .forward)] }
                    Divider()
                    Button("Modified (Newest First)") { sortOrder = [KeyPathComparator(\FileEntry.sortModifiedTimestamp, order: .reverse)] }
                    Button("Modified (Oldest First)") { sortOrder = [KeyPathComparator(\FileEntry.sortModifiedTimestamp, order: .forward)] }
                    Divider()
                    Button("Created (Newest First)") { sortOrder = [KeyPathComparator(\FileEntry.sortCreatedTimestamp, order: .reverse)] }
                    Button("Created (Oldest First)") { sortOrder = [KeyPathComparator(\FileEntry.sortCreatedTimestamp, order: .forward)] }
                }
                Divider()
                Button("New Folder…") { onNewFolder() }
            } primaryAction: { selectedIDs in
                if let firstID = selectedIDs.first,
                   let entry = entries.first(where: { $0.id == firstID }) {
                    if entry.isDirectory {
                        onOpenDirectory(entry)
                    } else if let onOpenFile {
                        onOpenFile(entry)
                    }
                }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    onActivate()
                }
            )
            .onChange(of: selection) { _, newSelection in
                if !newSelection.isEmpty {
                    onActivate()
                    if newSelection.count == 1,
                       let onlyID = newSelection.first,
                       let entry = entries.first(where: { $0.id == onlyID }),
                       !entry.isDirectory {
                        onSelectionSingleFile?(entry)
                    }
                }
            }
            .onDrop(of: [.fileURL, .plainText], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers, targetFolder: nil)
            }

            if isDropTargeted {
                VStack(spacing: 6) {
                    Image(systemName: pane == .remote ? "arrow.up.doc.fill" : "arrow.down.doc.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    Text(pane == .remote ? "Drop to Upload to \(currentPath)" : "Drop to Download to \(currentPath)")
                        .font(.headline)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.accentColor, lineWidth: 2)
                )
                .allowsHitTesting(false)
            }

            if isLoading {
                ProgressView()
                    .controlSize(.regular)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 2)
                .stroke(
                    isDropTargeted ? Color.accentColor : (isActive ? Color.accentColor.opacity(0.4) : Color.clear),
                    lineWidth: isDropTargeted ? 2.5 : 1.5
                )
                .allowsHitTesting(false)
        )
    }

    private func iconName(for entry: FileEntry) -> String {
        if entry.isSymlink { return "link" }
        if entry.isDirectory { return "folder.fill" }
        return "doc.text"
    }

    private func formatDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func dragPayload(for entry: FileEntry) -> String {
        let prefix = pane == .local ? "LOCAL:" : "REMOTE:"
        if selection.contains(entry.id) {
            let paths = entries.filter { selection.contains($0.id) }.map(\.path)
            return prefix + paths.joined(separator: "\n")
        }
        return prefix + entry.path
    }

    private func isArchiveFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz")
            || lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tar.xz")
            || lower.hasSuffix(".tar") || lower.hasSuffix(".zip")
    }

    private func handleDrop(_ providers: [NSItemProvider], targetFolder: String?) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in
                            _ = onDropFinderURLs([url], targetFolder)
                        }
                    } else if let url = item as? URL {
                        Task { @MainActor in
                            _ = onDropFinderURLs([url], targetFolder)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    let text: String?
                    if let str = item as? String {
                        text = str
                    } else if let data = item as? Data {
                        text = String(data: data, encoding: .utf8)
                    } else {
                        text = nil
                    }
                    guard let text else { return }
                    Task { @MainActor in
                        let lines = text.split(separator: "\n").map(String.init)
                        _ = onDropItems(lines, targetFolder)
                    }
                }
            }
        }
        return handled
    }
}

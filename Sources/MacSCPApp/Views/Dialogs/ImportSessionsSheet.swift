import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

struct ImportSessionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var detectedSources: [DetectedLocalSource] = []
    @State private var parsedSessions: [ImportedSession] = []
    @State private var selectedIDs: Set<UUID> = []
    @State private var loadedFileName: String?
    @State private var detectedFormat: ImportSource?
    @State private var errorMessage: String?
    @State private var resultBanner: String?

    @State private var includeSecrets = true
    @State private var skipDuplicates = true
    @State private var groupOverride = ""
    @State private var isDropTargeted = false

    private var hasAnySecrets: Bool {
        parsedSessions.contains { ($0.secret?.isEmpty == false) }
    }

    private var selectedSessions: [ImportedSession] {
        parsedSessions.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(MaterialTheme.primaryContainer)
                        .frame(width: 40, height: 40)
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(MaterialTheme.onPrimaryContainer)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Import Sessions")
                        .font(.title3.weight(.semibold))
                    Text("Termius (CSV / SSH Config / JSON), WinSCP (.ini), FileZilla (.xml), Cyberduck (.duck), OpenSSH, CSV, or NiscalaSCP JSON.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                // Quick Auto-Detected Local Sources
                if !detectedSources.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Detected on this Mac")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(detectedSources) { item in
                                    Button {
                                        loadFromURL(item.url, hint: item.source)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: item.source.iconName)
                                                .font(.caption)
                                                .foregroundStyle(MaterialTheme.primary)
                                            VStack(alignment: .leading, spacing: 0) {
                                                Text(item.title)
                                                    .font(.caption.weight(.medium))
                                                Text(item.subtitle)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Dropzone + Choose File
                HStack(spacing: 12) {
                    Image(systemName: "doc.badge.plus")
                        .font(.title2)
                        .foregroundStyle(isDropTargeted ? MaterialTheme.primary : .secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        if let fileName = loadedFileName, let fmt = detectedFormat {
                            Text("Loaded: \(fileName) (\(fmt.displayName))")
                                .font(.callout.weight(.medium))
                        } else {
                            Text("Drop a Termius, WinSCP, FileZilla, Cyberduck, SSH Config, CSV, or JSON file here")
                                .font(.callout.weight(.medium))
                        }
                        Text("Tip for Termius: In Termius Desktop, use Settings → Export → SSH Config or Hosts → Export CSV.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Choose File…") {
                        pickImportFile()
                    }
                    .controlSize(.regular)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isDropTargeted ? MaterialTheme.primaryContainer.opacity(0.35) : MaterialTheme.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(
                            isDropTargeted ? MaterialTheme.primary : MaterialTheme.outlineVariant,
                            style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: [5, 3])
                        )
                )
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    handleFileDrop(providers)
                }

                if let errorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                if let resultBanner {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(resultBanner)
                            .font(.caption.weight(.medium))
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                // Preview Table
                if parsedSessions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("No sessions loaded yet")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Pick a file above or click a detected local config to preview hosts before importing.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 6) {
                        HStack {
                            Text("Preview (\(selectedIDs.count) of \(parsedSessions.count) selected)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Select All") {
                                selectedIDs = Set(parsedSessions.map(\.id))
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            Button("Deselect All") {
                                selectedIDs.removeAll()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }

                        List {
                            ForEach(parsedSessions) { item in
                                let isDup = appState.isDuplicateProfile(item.profile)
                                HStack(spacing: 10) {
                                    Toggle("", isOn: Binding(
                                        get: { selectedIDs.contains(item.id) },
                                        set: { checked in
                                            if checked {
                                                selectedIDs.insert(item.id)
                                            } else {
                                                selectedIDs.remove(item.id)
                                            }
                                        }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.profile.displayTitle)
                                                .font(.body.weight(.medium))
                                            Text(item.profile.protocolType.displayName)
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(MaterialTheme.primaryContainer, in: Capsule())
                                                .foregroundStyle(MaterialTheme.onPrimaryContainer)
                                            if !item.profile.group.isEmpty {
                                                Text(item.profile.group)
                                                    .font(.caption2)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                                                    .foregroundStyle(.secondary)
                                            }
                                            if item.secret?.isEmpty == false {
                                                Image(systemName: "key.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .help("Includes password")
                                            }
                                            if isDup {
                                                Text("Duplicate")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.orange.opacity(0.2), in: Capsule())
                                                    .foregroundStyle(.orange)
                                            }
                                        }

                                        let userPart = item.profile.username.isEmpty ? "" : "\(item.profile.username)@"
                                        Text("\(userPart)\(item.profile.host):\(String(item.profile.port))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .listStyle(.inset(alternatesRowBackgrounds: true))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                        )
                    }
                }
            }
            .padding(16)

            Divider()

            // Footer Options & Actions
            VStack(spacing: 10) {
                HStack(spacing: 16) {
                    Toggle("Skip duplicates", isOn: $skipDuplicates)
                        .toggleStyle(.checkbox)
                        .font(.caption)

                    if hasAnySecrets {
                        Toggle("Import passwords into Encrypted Vault", isOn: $includeSecrets)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Text("Group override:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Keep original", text: $groupOverride)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 150)
                    }
                }

                HStack {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)

                    Spacer()

                    Button("Import \(selectedSessions.count) Session(s)") {
                        let res = appState.commitImportedSessions(
                            selectedSessions,
                            includeSecrets: includeSecrets,
                            groupOverride: groupOverride.isEmpty ? nil : groupOverride,
                            overwriteDuplicates: !skipDuplicates
                        )
                        if res.imported > 0 {
                            resultBanner = "Imported \(res.imported) session(s)\(res.skipped > 0 ? " (\(res.skipped) duplicate(s) skipped)" : "")."
                            errorMessage = nil
                        } else {
                            resultBanner = "No new sessions imported (\(res.skipped) duplicate(s) skipped)."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedSessions.isEmpty)
                }
            }
            .padding(14)
        }
        .frame(width: 760, height: 570)
        .onAppear {
            detectedSources = SessionImporter.autoDetectLocalSources()
        }
    }

    private func pickImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Sessions"
        panel.message = "Select a Termius (CSV/SSH Config/JSON), WinSCP (.ini), FileZilla (.xml), Cyberduck (.duck), SSH config, or NiscalaSCP JSON file."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            loadFromURL(url, hint: nil)
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var resolvedURL: URL?
            if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                resolvedURL = url
            } else if let url = item as? URL {
                resolvedURL = url
            }
            guard let url = resolvedURL else { return }
            Task { @MainActor in
                loadFromURL(url, hint: nil)
            }
        }
        return true
    }

    private func loadFromURL(_ url: URL, hint: ImportSource?) {
        errorMessage = nil
        resultBanner = nil
        do {
            let items = try SessionImporter.importFromURL(url, hint: hint)
            parsedSessions = items
            loadedFileName = url.lastPathComponent
            detectedFormat = items.first?.source ?? hint ?? .sshConfig
            // Auto-select non-duplicates by default
            selectedIDs = Set(items.filter { !appState.isDuplicateProfile($0.profile) }.map(\.id))
            if selectedIDs.isEmpty {
                selectedIDs = Set(items.map(\.id))
            }
            if items.isEmpty {
                errorMessage = "No valid hosts were found in '\(url.lastPathComponent)'."
            }
        } catch {
            parsedSessions = []
            selectedIDs = []
            errorMessage = "Failed to read '\(url.lastPathComponent)': \(error.localizedDescription)"
        }
    }
}

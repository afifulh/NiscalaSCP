import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

struct ImportSessionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var scannedTools: [ScannedToolEntry] = []
    @State private var isScanning = false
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

    private var readyTools: [ScannedToolEntry] {
        scannedTools.filter(\.isDirectlyImportable)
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
                    Text("Auto-Import & Tool Scanner")
                        .font(.title3.weight(.semibold))
                    Text("Automatically scans this Mac for OpenSSH, Cyberduck, FileZilla, Tabby, Termius, WinSCP exports, CSV, and JSON.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(MaterialTheme.surfaceCard)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                // Detected Tools on This Mac Panel
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Detected Tools on This Mac", systemImage: "magnifyingglass.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        if isScanning {
                            ProgressView()
                                .controlSize(.mini)
                        }

                        Spacer()

                        Button {
                            runScan()
                        } label: {
                            Label("Scan Again", systemImage: "arrow.clockwise")
                                .font(.caption)
                        }
                        .controlSize(.small)
                        .disabled(isScanning)

                        if !readyTools.isEmpty {
                            Button {
                                loadAllReadySources()
                            } label: {
                                Label("Preview All Ready (\(readyTools.count))", systemImage: "square.stack.3d.up")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }

                    if scannedTools.isEmpty && !isScanning {
                        Text("No SSH/SFTP tools detected automatically. Drop or choose an export file below.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(scannedTools) { tool in
                                    toolRow(tool)
                                }
                            }
                        }
                        .frame(maxHeight: 148)
                    }
                }
                .padding(10)
                .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                )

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
                            Text("Drop a Termius, WinSCP, FileZilla, Cyberduck, Tabby, SSH Config, CSV, or JSON file")
                                .font(.callout.weight(.medium))
                        }
                        Text("Termius tip: Settings → Export → Export to SSH Config (or Hosts → Export CSV).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Choose File…") {
                        pickImportFile()
                    }
                    .controlSize(.regular)
                }
                .padding(10)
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
                    VStack(spacing: 6) {
                        Image(systemName: "tray")
                            .font(.system(size: 24))
                            .foregroundStyle(.tertiary)
                        Text("No sessions in preview yet")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Click 'Preview All Ready' or pick any detected tool above.")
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
                                            Text(item.source.displayName)
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.blue.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.blue)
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
            .padding(14)
            .background(MaterialTheme.surfaceBackground)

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
            .background(MaterialTheme.surfaceCard)
        }
        .frame(width: 800, height: 630)
        .onAppear {
            runScan()
        }
    }

    @ViewBuilder
    private func toolRow(_ tool: ScannedToolEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: tool.source.iconName)
                .font(.callout)
                .foregroundStyle(statusColor(tool.status))
                .frame(width: 24, height: 24)
                .background(statusColor(tool.status).opacity(0.14), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(tool.name)
                        .font(.callout.weight(.semibold))
                    statusBadge(tool.status)
                }
                Text(tool.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if tool.isDirectlyImportable, let url = tool.url {
                Button("Preview") {
                    loadFromURL(url, hint: tool.source)
                }
                .controlSize(.small)
            } else {
                if let cliPath = tool.cliPath, tool.source == .termius {
                    Button("CLI Export") {
                        runTermiusCLIExport(cliPath: cliPath)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                if let appURL = tool.appURL {
                    Button("Open \(tool.name)") {
                        NSWorkspace.shared.open(appURL)
                    }
                    .controlSize(.small)
                }
                Button("Choose File…") {
                    pickImportFile()
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(MaterialTheme.surfaceContainerHigh.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    private func statusColor(_ status: DetectedToolStatus) -> Color {
        switch status {
        case .readyToImport: return .green
        case .exportFound: return .blue
        case .guidedExportNeeded: return .orange
        }
    }

    private func statusBadge(_ status: DetectedToolStatus) -> some View {
        let label: String
        switch status {
        case .readyToImport: label = "Ready"
        case .exportFound: label = "Export Found"
        case .guidedExportNeeded: label = "Export Needed"
        }
        return Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(statusColor(status).opacity(0.16), in: Capsule())
            .foregroundStyle(statusColor(status))
    }

    private func runScan() {
        isScanning = true
        Task {
            let results = await Task.detached(priority: .userInitiated) {
                LocalToolScanner.scan()
            }.value
            self.scannedTools = results
            self.isScanning = false
        }
    }

    private func loadAllReadySources() {
        errorMessage = nil
        resultBanner = nil
        let ready = readyTools
        Task {
            let items = await Task.detached(priority: .userInitiated) {
                LocalToolScanner.importAll(from: ready)
            }.value
            applyParsedItems(items, fileName: "\(ready.count) detected source(s)", format: nil)
        }
    }

    private func runTermiusCLIExport(cliPath: String) {
        errorMessage = nil
        resultBanner = nil
        Task {
            do {
                let items = try await Task.detached(priority: .userInitiated) {
                    try LocalToolScanner.exportViaTermiusCLI(cliPath: cliPath)
                }.value
                applyParsedItems(items, fileName: "Termius CLI Export", format: .termius)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func pickImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Sessions"
        panel.message = "Select a Termius (CSV/SSH Config/JSON), WinSCP (.ini), FileZilla (.xml), Cyberduck (.duck), Tabby (.yaml), SSH config, or NiscalaSCP JSON file."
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
            applyParsedItems(items, fileName: url.lastPathComponent, format: items.first?.source ?? hint ?? .sshConfig)
        } catch {
            parsedSessions = []
            selectedIDs = []
            errorMessage = "Failed to read '\(url.lastPathComponent)': \(error.localizedDescription)"
        }
    }

    private func applyParsedItems(_ items: [ImportedSession], fileName: String, format: ImportSource?) {
        parsedSessions = items
        loadedFileName = fileName
        detectedFormat = format ?? items.first?.source
        selectedIDs = Set(items.filter { !appState.isDuplicateProfile($0.profile) }.map(\.id))
        if selectedIDs.isEmpty {
            selectedIDs = Set(items.map(\.id))
        }
        if items.isEmpty {
            errorMessage = "No valid hosts were found in '\(fileName)'."
        }
    }
}

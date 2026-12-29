import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

/// Step 1: pick where the hosts come from. Nothing is saved here.
struct ImportSourceStep: View {
    struct Failure {
        let message: String
        var retry: (() -> Void)?
    }

    let tools: [ScannedToolEntry]
    let isScanning: Bool
    /// Text shown while a source is being read; other actions are disabled meanwhile.
    let busyMessage: String?
    let failure: Failure?

    let onScan: () -> Void
    let onReviewAll: () -> Void
    let onReview: (ScannedToolEntry) -> Void
    let onTermius: () -> Void
    let onCLIExport: (String) -> Void
    let onOpenApp: (URL) -> Void
    let onChooseFile: () -> Void
    let onDrop: ([NSItemProvider]) -> Bool
    let onClose: () -> Void

    @State private var isDropTargeted = false

    private var isBusy: Bool { busyMessage != nil }
    private var readyCount: Int { tools.filter(\.isDirectlyImportable).count }
    private var permissionToolID: String? { tools.first { $0.status == .permissionNeeded }?.id }

    var body: some View {
        VStack(spacing: 0) {
            ImportStepHeader(
                title: "Import hosts",
                subtitle: "Choose a source. You review the hosts before anything is saved."
            ) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(MaterialTheme.onPrimaryContainer)
                    .frame(width: 40, height: 40)
                    .background(MaterialTheme.primaryContainer, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Found on this Mac")
                        .font(.headline)
                    Spacer()
                    Button(action: onScan) {
                        Label("Scan Again", systemImage: "arrow.clockwise")
                    }
                    .disabled(isScanning || isBusy)
                    if readyCount > 0 {
                        Button(action: onReviewAll) {
                            Label("Review All Ready (\(readyCount))", systemImage: "square.stack.3d.up")
                        }
                        .importPrimary(permissionToolID == nil)
                        .disabled(isBusy)
                    }
                }

                toolList
                    .frame(maxHeight: .infinity, alignment: .top)

                if let busyMessage {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text(busyMessage)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(MaterialTheme.primaryContainer.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                } else if let failure {
                    ImportNotice(
                        kind: .problem,
                        message: failure.message,
                        actionTitle: failure.retry == nil ? nil : "Try Again",
                        action: failure.retry
                    )
                }

                dropZone
            }
            .padding(16)
            .background(MaterialTheme.surfaceBackground)

            ImportStepFooter {
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    @ViewBuilder
    private var toolList: some View {
        if tools.isEmpty {
            VStack(spacing: 8) {
                if isScanning {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning this Mac…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    Text("No SSH or SFTP tools found")
                        .font(.callout.weight(.medium))
                    Text("Export your hosts from the other app, then drop or choose the file below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(tools) { tool in
                        row(tool)
                    }
                }
            }
        }
    }

    private var dropZone: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.badge.plus")
                .font(.title2)
                .foregroundStyle(isDropTargeted ? MaterialTheme.primary : .secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Or drop an export file here")
                    .font(.callout.weight(.medium))
                Text("Termius, WinSCP, FileZilla, Cyberduck, Tabby, SSH config, CSV, or JSON")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Choose File…", action: onChooseFile)
                .importPrimary(permissionToolID == nil && readyCount == 0)
                .disabled(isBusy)
        }
        .padding(14)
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
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: onDrop)
    }

    private func row(_ tool: ScannedToolEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: tool.source.iconName)
                .font(.callout)
                .foregroundStyle(statusColor(tool.status))
                .frame(width: 28, height: 28)
                .background(statusColor(tool.status).opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tool.name)
                        .font(.callout.weight(.semibold))
                    statusBadge(tool.status)
                }
                Text(tool.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(tool.detail)
            }

            Spacer()

            actions(tool)
                .disabled(isBusy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func actions(_ tool: ScannedToolEntry) -> some View {
        if tool.isDirectlyImportable {
            Button("Review") { onReview(tool) }
                .accessibilityLabel("Review hosts from \(tool.name)")
        } else if tool.status == .permissionNeeded {
            Button("Review Hosts…", action: onTermius)
                .importPrimary(tool.id == permissionToolID)
                .accessibilityLabel("Review hosts from \(tool.name)")
        } else {
            if let cliPath = tool.cliPath, tool.source == .termius {
                Button("CLI Export") { onCLIExport(cliPath) }
            }
            if let appURL = tool.appURL {
                Button("Open \(tool.name)") { onOpenApp(appURL) }
            }
            Button("Choose File…", action: onChooseFile)
        }
    }

    private func statusColor(_ status: DetectedToolStatus) -> Color {
        switch status {
        case .readyToImport: return .green
        case .exportFound: return .blue
        case .permissionNeeded: return .blue
        case .guidedExportNeeded: return .orange
        }
    }

    private func statusBadge(_ status: DetectedToolStatus) -> some View {
        let label: String
        switch status {
        case .readyToImport: label = "Ready"
        case .exportFound: label = "Export found"
        case .permissionNeeded: label = "Asks permission"
        case .guidedExportNeeded: label = "Export needed"
        }
        return Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(statusColor(status).opacity(0.16), in: Capsule())
            .foregroundStyle(statusColor(status))
    }
}

import AppKit
import MacSCPCore
import PDFKit
import SwiftUI

struct FilePreviewView: View {
    @Bindable var appState: AppState
    @State private var copiedFeedback = false
    @AppStorage("previewWordWrap") private var wordWrap = false

    private var unsavedAlertBinding: Binding<Bool> {
        Binding(
            get: { appState.pendingUnsavedPreviewSwitch != nil },
            set: { if !$0 { appState.pendingUnsavedPreviewSwitch = nil } }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if let entry = appState.previewEntry, let pane = appState.previewPane {
                headerBar(entry: entry, pane: pane)
                Divider()
            }

            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .alert("Unsaved Changes", isPresented: unsavedAlertBinding) {
            Button("Save") {
                Task { await appState.saveAndContinuePreviewSwitch() }
            }
            Button("Discard", role: .destructive) {
                appState.discardAndContinuePreviewSwitch()
            }
            Button("Cancel", role: .cancel) {
                appState.pendingUnsavedPreviewSwitch = nil
            }
        } message: {
            Text("You have unsaved edits in '\(appState.previewEntry?.name ?? "this file")'. Save before opening another file?")
        }
    }

    private func headerBar(entry: FileEntry, pane: ActivePane) -> some View {
        HStack(spacing: 8) {
            Text(pane == .local ? "LOCAL" : "REMOTE")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(MaterialTheme.primaryContainer, in: Capsule())
                .foregroundStyle(MaterialTheme.onPrimaryContainer)

            Text(entry.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)

            if case let .text(_, lineCount, truncated, isEditable) = appState.previewContent {
                if appState.isPreviewSaving {
                    HStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Saving…")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                } else if appState.isPreviewDirty {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                        Text("UNSAVED")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.orange)
                    }
                } else if let feedback = appState.previewSaveFeedback {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                } else if !isEditable {
                    Text(truncated ? "READ-ONLY (512 KB CAP)" : "READ-ONLY")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                } else {
                    Text("EDITABLE")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(truncated ? "\(lineCount)+ lines" : "\(lineCount) lines")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                Text(entry.formattedSize)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if let perms = entry.permissions {
                Text(String(format: "%o", perms & 0o777))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }

            if case let .image(_, pixelSize) = appState.previewContent {
                Text(pixelSize)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if case let .text(_, _, _, isEditable) = appState.previewContent {
                if isEditable {
                    Button {
                        Task { await appState.savePreviewEdits() }
                    } label: {
                        Label(pane == .remote ? "Save & Upload" : "Save", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(!appState.isPreviewDirty || appState.isPreviewSaving)
                    .help("Save changes (⌘S)")
                }

                Button {
                    wordWrap.toggle()
                } label: {
                    Label("Wrap", systemImage: wordWrap ? "arrow.turn.down.left" : "arrow.right.to.line")
                        .font(.caption)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .tint(wordWrap ? MaterialTheme.primary : .secondary)
                .help(wordWrap ? "Disable word wrap" : "Enable word wrap")

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(appState.previewEditableText, forType: .string)
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedFeedback = false
                    }
                } label: {
                    Label(copiedFeedback ? "Copied" : "Copy", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .controlSize(.small)
            }

            Button {
                appState.reloadCurrentPreview()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .controlSize(.small)
            .help("Reload file")

            Button {
                if pane == .local {
                    appState.openLocalFile(entry)
                } else {
                    appState.editRemoteFile(entry)
                }
            } label: {
                Label(pane == .local ? "Open" : "External", systemImage: "square.and.pencil")
                    .font(.caption)
            }
            .controlSize(.small)
            .help(pane == .local ? "Open in default macOS app" : "Open in external editor (auto-upload on save)")

            Button {
                if pane == .local {
                    appState.quickLookSelectedLocalFile()
                } else {
                    appState.quickLookRemoteFile(entry)
                }
            } label: {
                Image(systemName: "eye")
                    .font(.caption)
            }
            .controlSize(.small)
            .help("Quick Look (⌘Y)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(MaterialTheme.surfaceContainerHigh.opacity(0.65))
    }

    @ViewBuilder
    private var contentArea: some View {
        switch appState.previewContent {
        case .idle:
            VStack(spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                Text("Select a file in Local or Remote to preview or edit it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .loading(let fileName):
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading '\(fileName)'…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case let .tooLarge(entry, pane, sizeBytes):
            VStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.orange)
                Text("'\(entry.name)' is \(ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)) — too large for automatic inline preview.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Load Preview Anyway") {
                    appState.requestPreview(entry: entry, pane: pane, forceLoadLarge: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

        case let .text(_, _, _, isEditable):
            LineNumberTextEditor(
                text: $appState.previewEditableText,
                isEditable: isEditable,
                wordWrap: wordWrap
            )
            .clipped()

        case let .image(url, _):
            if let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Unable to decode image.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case let .pdf(url):
            InlinePDFPreview(url: url)

        case let .binary(sizeText, sha256):
            VStack(alignment: .leading, spacing: 6) {
                Label("Binary File Preview", systemImage: "doc.fill")
                    .font(.callout.weight(.semibold))
                Text("Size: \(sizeText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let entry = appState.previewEntry {
                    Text("Permissions: \(entry.formattedPermissions)  •  Owner: \(entry.formattedOwnerGroup)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let sha256 {
                    HStack(spacing: 6) {
                        Text("SHA-256: \(sha256)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(14)
            .background(MaterialTheme.surfaceContainerHigh.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .padding(12)

        case .error(let msg):
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
        }
    }
}

private struct InlinePDFPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}

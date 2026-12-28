import AppKit
import MacSCPCore
import PDFKit
import SwiftUI

struct FilePreviewView: View {
    @Bindable var appState: AppState
    @State private var copiedFeedback = false
    @AppStorage("previewWordWrap") private var wordWrap = false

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

            Text(entry.formattedSize)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            if let perms = entry.permissions {
                Text(String(format: "%o", perms & 0o777))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }

            if case let .image(_, pixelSize) = appState.previewContent {
                Text(pixelSize)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if case let .text(_, lineCount, truncated) = appState.previewContent {
                Text(truncated ? "\(lineCount)+ lines (truncated at 512 KB)" : "\(lineCount) lines")
                    .font(.caption2)
                    .foregroundStyle(truncated ? .orange : .secondary)
            }

            Spacer()

            if case let .text(content, _, _) = appState.previewContent {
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
                    NSPasteboard.general.setString(content, forType: .string)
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
            .help("Reload preview")

            Button {
                if pane == .local {
                    appState.openLocalFile(entry)
                } else {
                    appState.editRemoteFile(entry)
                }
            } label: {
                Label(pane == .local ? "Open" : "Edit", systemImage: "square.and.pencil")
                    .font(.caption)
            }
            .controlSize(.small)
            .help(pane == .local ? "Open in default macOS app" : "Edit in default editor (auto-upload on save)")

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
                Text("Select a file in Local or Remote to preview it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .loading(let fileName):
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading preview for '\(fileName)'…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case let .tooLarge(entry, pane, sizeBytes):
            VStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.orange)
                Text("'\(entry.name)' is \(ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)) — too large for automatic preview.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Load Preview Anyway") {
                    appState.requestPreview(entry: entry, pane: pane, forceLoadLarge: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

        case let .text(content, _, _):
            GeometryReader { geo in
                if wordWrap {
                    ScrollView(.vertical) {
                        Text(content)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: geo.size.height,
                                alignment: .topLeading
                            )
                    }
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        Text(content)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: true, vertical: true)
                            .padding(12)
                            .frame(
                                minWidth: geo.size.width,
                                minHeight: geo.size.height,
                                alignment: .topLeading
                            )
                    }
                }
            }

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

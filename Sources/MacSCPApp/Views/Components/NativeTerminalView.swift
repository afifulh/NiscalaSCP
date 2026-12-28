import AppKit
import SwiftTerm
import SwiftUI

/// Native macOS VT100/XTerm/TrueColor terminal powered by `SwiftTerm`, wired directly
/// to NiscalaSCP's controlling PTY (`EmbeddedTerminalSession`).
struct NativeTerminalView: NSViewRepresentable {
    let session: EmbeddedTerminalSession
    let sessionVersion: Int
    var fontSize: CGFloat = 12.5
    var useControlHBackspace: Bool = false
    var autoFocus: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.appearance = NSAppearance(named: .darkAqua)
        view.nativeBackgroundColor = MaterialTheme.terminalBackgroundNS
        view.nativeForegroundColor = MaterialTheme.terminalForegroundNS
        view.caretColor = NSColor(srgbRed: 0.54, green: 0.71, blue: 0.98, alpha: 0.95)
        view.selectedTextBackgroundColor = NSColor(srgbRed: 0.25, green: 0.42, blue: 0.72, alpha: 0.55)
        view.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        view.optionAsMetaKey = true
        view.terminalDelegate = context.coordinator

        context.coordinator.terminalView = view
        context.coordinator.currentFontSize = fontSize
        context.coordinator.useControlHBackspace = useControlHBackspace
        context.coordinator.bind(to: session, version: sessionVersion)

        if autoFocus {
            DispatchQueue.main.async { [weak view] in
                view?.window?.makeFirstResponder(view)
                if let view {
                    let t = view.getTerminal()
                    session.resize(rows: UInt16(max(4, t.rows)), cols: UInt16(max(20, t.cols)))
                }
            }
        }
        return view
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {
        context.coordinator.useControlHBackspace = useControlHBackspace
        if abs(context.coordinator.currentFontSize - fontSize) > 0.1 {
            context.coordinator.currentFontSize = fontSize
            nsView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        let sessionChanged = context.coordinator.currentSessionID != session.id
            || context.coordinator.lastSessionVersion != sessionVersion
        if sessionChanged {
            context.coordinator.bind(to: session, version: sessionVersion)
            if autoFocus {
                DispatchQueue.main.async { [weak nsView] in
                    nsView?.window?.makeFirstResponder(nsView)
                }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, TerminalViewDelegate {
        weak var currentSession: EmbeddedTerminalSession?
        var currentSessionID: UUID?
        weak var terminalView: TerminalView?
        var lastSessionVersion: Int = -1
        var currentFontSize: CGFloat = 12.5
        var useControlHBackspace: Bool = false

        init(session: EmbeddedTerminalSession) {
            self.currentSession = session
        }

        func bind(to session: EmbeddedTerminalSession, version: Int) {
            if let prev = currentSession, prev.id != session.id {
                prev.onReceiveBytes = nil
            }
            currentSession = session
            currentSessionID = session.id
            lastSessionVersion = version

            guard let view = terminalView else { return }

            // Reset screen & replay tab transcript when switching tabs
            let terminal = view.getTerminal()
            terminal.resetToInitialState()
            let existing = session.snapshotTranscript()
            if !existing.isEmpty {
                view.feed(byteArray: ArraySlice(existing))
            }

            session.onReceiveBytes = { [weak view] data in
                view?.feed(byteArray: ArraySlice(data))
            }

            // Sync PTY dimensions to current SwiftTerm grid
            session.resize(rows: UInt16(max(4, terminal.rows)), cols: UInt16(max(20, terminal.cols)))
        }

        // MARK: - TerminalViewDelegate

        nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let bytes = Array(data)
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Translate DEL (0x7F) to BS (^H / 0x08) for network switches that expect ^H
                if self.useControlHBackspace && bytes.count == 1 && bytes[0] == 0x7F {
                    self.currentSession?.sendData(Data([0x08]))
                } else {
                    self.currentSession?.sendData(Data(bytes))
                }
            }
        }

        nonisolated func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            let rows = UInt16(max(4, newRows))
            let cols = UInt16(max(20, newCols))
            Task { @MainActor [weak self] in
                self?.currentSession?.resize(rows: rows, cols: cols)
            }
        }

        nonisolated func setTerminalTitle(source: TerminalView, title: String) {}
        nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        nonisolated func scrolled(source: TerminalView, position: Double) {}
        nonisolated func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            if let url = URL(string: link) {
                Task { @MainActor in
                    NSWorkspace.shared.open(url)
                }
            }
        }
        nonisolated func bell(source: TerminalView) {}
        nonisolated func clipboardCopy(source: TerminalView, content: Data) {
            if let str = String(data: content, encoding: .utf8) {
                Task { @MainActor in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(str, forType: .string)
                }
            }
        }
        nonisolated func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}

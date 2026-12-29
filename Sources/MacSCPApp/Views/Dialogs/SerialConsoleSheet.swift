import AppKit
import MacSCPCore
import SwiftTerm
import SwiftUI

struct SerialConsoleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session = SerialTerminalSession()
    @State private var ports: [SerialPortInfo] = []
    @State private var selectedPortPath = ""
    @State private var selectedBaud = 115200

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "cable.connector.horizontal")
                    .font(.title3)
                    .foregroundStyle(session.isConnected ? .green : MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Serial Console (RS-232 / USB-to-Serial)")
                        .font(.headline)
                    Text(session.isConnected
                         ? "Connected to \(session.connectedPortPath) @ \(session.connectedBaudRate) 8N1"
                         : "Connect directly to switch, router, or firewall console ports")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Picker("Port", selection: $selectedPortPath) {
                    if ports.isEmpty {
                        Text("No /dev/cu.* ports found").tag("")
                    } else {
                        ForEach(ports) { p in
                            Text(p.name).tag(p.path)
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 210)
                .disabled(session.isConnected)

                Picker("Baud", selection: $selectedBaud) {
                    ForEach(SerialPortScanner.commonBaudRates, id: \.self) { rate in
                        Text("\(String(rate))").tag(rate)
                    }
                }
                .labelsHidden()
                .frame(width: 90)
                .disabled(session.isConnected)

                Button {
                    refreshPorts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Rescan /dev/cu.* ports")
                .disabled(session.isConnected)

                if session.isConnected {
                    Button("Break") { session.sendBreak() }
                        .help("Send serial BREAK signal")
                    Button("Disconnect") { session.disconnect() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                } else {
                    Button("Connect") {
                        session.connect(portPath: selectedPortPath, baudRate: selectedBaud)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedPortPath.isEmpty)
                }

                Button("Close") {
                    session.disconnect()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            .background(MaterialTheme.surfaceCard)

            if let err = session.errorMessage {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.08))
            }

            Divider()

            SerialSwiftTermView(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MaterialTheme.terminalBackground)
        }
        .frame(width: 860, height: 560)
        .onAppear { refreshPorts() }
        .onDisappear { session.disconnect() }
    }

    private func refreshPorts() {
        ports = SerialPortScanner.listPorts()
        if selectedPortPath.isEmpty || !ports.contains(where: { $0.path == selectedPortPath }) {
            selectedPortPath = ports.first?.path ?? ""
        }
    }
}

private struct SerialSwiftTermView: NSViewRepresentable {
    let session: SerialTerminalSession

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> TerminalView {
        let tv = TerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 480))
        tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.nativeForegroundColor = MaterialTheme.terminalForegroundNS
        tv.nativeBackgroundColor = MaterialTheme.terminalBackgroundNS
        tv.caretColor = NSColor(srgbRed: 0.54, green: 0.71, blue: 0.98, alpha: 1.0)
        tv.terminalDelegate = context.coordinator
        context.coordinator.terminalView = tv

        session.setOutputHandler { [weak tv] bytes in
            tv?.feed(byteArray: bytes)
        }
        return tv
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {
        if session.isConnected, nsView.window?.firstResponder !== nsView {
            nsView.window?.makeFirstResponder(nsView)
        }
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let session: SerialTerminalSession
        weak var terminalView: TerminalView?

        init(session: SerialTerminalSession) {
            self.session = session
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        func clipboardCopy(source: TerminalView, content: Data) {
            if let str = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(str, forType: .string)
            }
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let copy = Array(data)
            let targetSession = session
            Task { @MainActor in
                targetSession.send(copy[...])
            }
        }
    }
}

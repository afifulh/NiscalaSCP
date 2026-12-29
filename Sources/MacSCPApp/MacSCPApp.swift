import AppKit
import SwiftUI

@MainActor
final class NiscalaSCPAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Headless screenshot export mode: `NiscalaSCP --capture-screenshots <dir>`
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--capture-screenshots"), idx + 1 < args.count {
            let dir = args[idx + 1]
            NSApp.setActivationPolicy(.accessory)
            ScreenshotExporter.exportAll(to: dir)
            exit(0)
        }

        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows {
                window.makeKeyAndOrderFront(nil)
            }
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appState, appState.activeConnectedTabCount > 0 else {
            return .terminateNow
        }
        let count = appState.activeConnectedTabCount
        let alert = NSAlert()
        alert.messageText = "Quit NiscalaSCP?"
        alert.informativeText = "You have \(count) active remote session\(count == 1 ? "" : "s"). Quitting will disconnect and terminate all SSH terminals."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Quit & Disconnect")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        return response == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.terminateAllSessionsSync()
    }
}

@main
struct NiscalaSCPApplication: App {
    @NSApplicationDelegateAdaptor(NiscalaSCPAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("NiscalaSCP") {
            MainWindowView(appState: appState)
                .onAppear {
                    appDelegate.appState = appState
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About NiscalaSCP") {
                    appState.showAboutSheet = true
                }
                Divider()
                Button("Check for Updates…") {
                    appState.showUpdateSheet = true
                    Task { await appState.updater.checkForUpdates(silent: false) }
                }
            }

            CommandGroup(replacing: .help) {
                Button("NiscalaSCP Help") {
                    appState.showHelpSheet = true
                }
                .keyboardShortcut("?", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Connection…") {
                    appState.selectHostsTab(openNewHostForm: true)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Save File") {
                    Task { await appState.savePreviewEdits() }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!appState.isPreviewDirty || appState.isPreviewSaving)

                Button("Import Sessions…") {
                    appState.showImportSheet = true
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button("New Session Tab") {
                    appState.addNewTab(openConnectionSheet: true)
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Close Active Tab") {
                    appState.requestCloseTab(id: appState.activeTabID)
                }
                .keyboardShortcut("w", modifiers: .command)

                Divider()

                Button("New Folder…") {
                    appState.pendingNewFolderPane = appState.activePane
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("Filter Active Pane") {
                    appState.toggleFilterForActivePane()
                }
                .keyboardShortcut("f", modifiers: .command)
            }

            CommandMenu("File Actions") {
                Button("Rename Selected…") {
                    if let first = appState.activeSelectedEntries.first {
                        appState.pendingRenameItem = (appState.activePane, first)
                    }
                }
                .keyboardShortcut(KeyEquivalent("\u{F705}"), modifiers: []) // F2
                .disabled(appState.activeSelectedEntries.count != 1)

                Button("Permissions (chmod)…") {
                    if let first = appState.activeSelectedEntries.first {
                        appState.pendingChmodItem = (appState.activePane, first)
                    }
                }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(appState.activeSelectedEntries.count != 1)

                Button("Change Owner (chown)…") {
                    if let first = appState.activeSelectedEntries.first {
                        appState.pendingChownItem = (appState.activePane, first)
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(appState.activeSelectedEntries.count != 1)

                Button("Quick Look Selected File") {
                    appState.quickLookSelectedFile()
                }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(appState.activeSelectedEntries.isEmpty)

                Button("Compare Selected Files (Local vs Remote)") {
                    appState.compareSelectedFiles()
                }
                .disabled(!appState.isConnected || appState.selectedLocalEntries.isEmpty || appState.selectedRemoteEntries.isEmpty)

                Divider()

                Button("Delete Selected…") {
                    let items = appState.activeSelectedEntries
                    if !items.isEmpty {
                        appState.pendingDelete = (appState.activePane, items)
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(appState.activeSelectedEntries.isEmpty)
            }

            CommandMenu("Sessions") {
                ForEach(0..<9, id: \.self) { index in
                    Button("Switch to Tab \(index + 1)") {
                        appState.selectTab(at: index)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(index >= appState.tabs.count)
                }
            }

            CommandMenu("Transfer") {
                Button("Upload Selected") {
                    appState.uploadLocalEntries(appState.selectedLocalEntries)
                }
                .keyboardShortcut("u", modifiers: .command)
                .disabled(!appState.isConnected || appState.selectedLocalEntries.isEmpty)

                Button("Download Selected") {
                    appState.downloadRemoteEntries(appState.selectedRemoteEntries)
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!appState.isConnected || appState.selectedRemoteEntries.isEmpty)

                Divider()

                Button("Synchronize Directories…") {
                    appState.showSynchronizeSheet = true
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!appState.isConnected)

                Button(appState.isSyncWatching ? "Stop Keep Remote Up to Date" : "Keep Remote Directory Up to Date") {
                    appState.toggleKeepRemoteUpToDate()
                }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(!appState.isConnected)

                Button("Open SSH Terminal") {
                    appState.openSSHTerminal()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(!appState.canOpenSSHTerminal)

                Divider()

                Button("Refresh Active Pane") {
                    if appState.activePane == .local {
                        appState.refreshLocal()
                    } else {
                        Task { await appState.refreshRemote() }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Toggle Hidden Files") {
                    appState.showHiddenFiles.toggle()
                    appState.refreshLocal()
                    Task { await appState.refreshRemote() }
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Divider()

                Button("Terminal Font Larger") {
                    appState.zoomInTerminal()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Terminal Font Smaller") {
                    appState.zoomOutTerminal()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Reset Terminal Font Size") {
                    appState.resetTerminalZoom()
                }
                .keyboardShortcut("0", modifiers: .command)

                Divider()

                Toggle("Restore Last Session on Launch", isOn: $appState.restoreLastSession)
            }

            CommandMenu("Tools") {
                Button("TFTP Server…") {
                    appState.showTFTPServerSheet = true
                }
                Button("DHCP Server…") {
                    appState.showDHCPServerSheet = true
                }
                Button("Syslog Receiver…") {
                    appState.showSyslogServerSheet = true
                }

                Divider()

                Button("Serial Console (RS-232)…") {
                    appState.showSerialConsoleSheet = true
                }
                Button("Network Diagnostics…") {
                    appState.showNetworkDiagnosticsSheet = true
                }
                Button("Subnet / CIDR Calculator…") {
                    appState.showSubnetCalculatorSheet = true
                }
                Button("HTTP / SSL Certificate Inspector…") {
                    appState.showSSLInspectorSheet = true
                }

                Divider()

                Button("SSH Key Manager…") {
                    appState.showSSHKeyManagerSheet = true
                }
                Button("Wake-on-LAN…") {
                    appState.showWakeOnLANSheet = true
                }
            }

            CommandMenu("Appearance") {
                ForEach(AppearanceMode.allCases) { mode in
                    Button {
                        appState.appearanceMode = mode
                    } label: {
                        if appState.appearanceMode == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            }
        }
    }
}

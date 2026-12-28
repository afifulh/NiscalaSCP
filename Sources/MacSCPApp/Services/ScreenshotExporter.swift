import AppKit
import MacSCPCore
import SwiftUI

/// Renders crisp 2x Retina screenshots of NiscalaSCP's live SwiftUI views for README & docs.
@MainActor
enum ScreenshotExporter {
    static func exportAll(to directoryPath: String) {
        let outDir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Build a rich demo state (without touching user profiles)
        let state = AppState()
        state.localPath = "/Users/dev/Projects/NiscalaSCP"
        state.localEntries = [
            FileEntry(name: "Sources", path: "/Users/dev/Projects/NiscalaSCP/Sources", isDirectory: true, modifiedDate: Date(), createdDate: Date(), permissions: 0o755, owner: "dev", group: "staff"),
            FileEntry(name: "Resources", path: "/Users/dev/Projects/NiscalaSCP/Resources", isDirectory: true, modifiedDate: Date(), createdDate: Date(), permissions: 0o755, owner: "dev", group: "staff"),
            FileEntry(name: "Package.swift", path: "/Users/dev/Projects/NiscalaSCP/Package.swift", isDirectory: false, size: 2480, modifiedDate: Date(), createdDate: Date(), permissions: 0o644, owner: "dev", group: "staff"),
            FileEntry(name: "README.md", path: "/Users/dev/Projects/NiscalaSCP/README.md", isDirectory: false, size: 4920, modifiedDate: Date(), createdDate: Date(), permissions: 0o644, owner: "dev", group: "staff"),
            FileEntry(name: "firmware-v2.4.bin", path: "/Users/dev/Projects/NiscalaSCP/firmware-v2.4.bin", isDirectory: false, size: 12_845_056, modifiedDate: Date(), createdDate: Date(), permissions: 0o644, owner: "dev", group: "staff")
        ]

        let demoProfile = ConnectionProfile(
            name: "prod-web-01",
            group: "Production",
            protocolType: .sftp,
            host: "203.0.113.10",
            port: 22,
            username: "deploy",
            favoriteRemotePaths: ["/var/www/html", "/etc/nginx", "/var/log/nginx"]
        )
        state.activeTab.profile = demoProfile
        state.activeTab.isConnected = true
        state.activeTab.remoteCapabilities = [.chmod, .chown, .symlinks, .rename, .folders, .resume]
        state.activeTab.remotePath = "/var/www/html"
        state.activeTab.remoteEntries = [
            FileEntry(name: "assets", path: "/var/www/html/assets", isDirectory: true, modifiedDate: Date(), permissions: 0o755, owner: "www-data", group: "www-data"),
            FileEntry(name: "releases", path: "/var/www/html/releases", isDirectory: true, modifiedDate: Date(), permissions: 0o755, owner: "deploy", group: "www-data"),
            FileEntry(name: "index.html", path: "/var/www/html/index.html", isDirectory: false, size: 14_320, modifiedDate: Date(), permissions: 0o644, owner: "www-data", group: "www-data"),
            FileEntry(name: "nginx.conf", path: "/var/www/html/nginx.conf", isDirectory: false, size: 3_180, modifiedDate: Date(), permissions: 0o644, owner: "root", group: "root"),
            FileEntry(name: "deploy.sh", path: "/var/www/html/deploy.sh", isDirectory: false, size: 1_940, modifiedDate: Date(), permissions: 0o755, owner: "deploy", group: "deploy")
        ]

        let tab2 = RemoteSessionTab()
        tab2.profile = ConnectionProfile(name: "s3-backups", group: "Cloud", protocolType: .s3, host: "s3.ap-southeast-1.amazonaws.com")
        tab2.isConnected = true
        state.tabs.append(tab2)

        state.profiles = [
            demoProfile,
            ConnectionProfile(name: "staging-api", group: "Staging", protocolType: .sftp, host: "10.0.2.15", username: "ubuntu"),
            ConnectionProfile(name: "r2-assets", group: "Cloud", protocolType: .s3, host: "r2.cloudflarestorage.com"),
            ConnectionProfile(name: "mikrotik-core", group: "Network", protocolType: .tftp, host: "192.168.88.1", port: 69)
        ]

        state.tftpServerEvents = [
            TFTPServerEvent(clientIP: "192.168.1.42", direction: "GET", filename: "openwrt-24.10-sysupgrade.bin", bytes: 9_437_184, status: "Completed"),
            TFTPServerEvent(clientIP: "192.168.1.1", direction: "PUT", filename: "core-switch-running.cfg", bytes: 18_432, status: "Completed")
        ]

        // 1. Main Window (Light)
        state.appearanceMode = .light
        renderView(MainWindowView(appState: state), size: CGSize(width: 1180, height: 740), colorScheme: .light, to: outDir.appendingPathComponent("main-light.png"))

        // 2. Main Window (Dark)
        state.appearanceMode = .dark
        renderView(MainWindowView(appState: state), size: CGSize(width: 1180, height: 740), colorScheme: .dark, to: outDir.appendingPathComponent("main-dark.png"))

        // 3. Connection Sheet (Host Groups)
        renderView(ConnectionSheet(appState: state), size: CGSize(width: 760, height: 560), colorScheme: .light, to: outDir.appendingPathComponent("connection-sheet.png"))

        // 4. Built-in TFTP Server Sheet
        renderView(TFTPServerSheet(appState: state), size: CGSize(width: 620, height: 510), colorScheme: .light, to: outDir.appendingPathComponent("tftp-server.png"))

        // 5. In-App Help Center
        renderView(HelpSheet(), size: CGSize(width: 740, height: 530), colorScheme: .light, to: outDir.appendingPathComponent("help-center.png"))

        // 6. Session Importer Sheet
        renderView(ImportSessionsSheet(appState: state), size: CGSize(width: 760, height: 570), colorScheme: .light, to: outDir.appendingPathComponent("import-sessions.png"))

        print("Exported 6 screenshots to \(outDir.path)")
    }

    private static func renderView<V: View>(_ view: V, size: CGSize, colorScheme: ColorScheme, to url: URL) {
        let appearance: NSAppearance? = colorScheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, colorScheme).frame(width: size.width, height: size.height))
        hosting.appearance = appearance
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
        window.close()
    }
}

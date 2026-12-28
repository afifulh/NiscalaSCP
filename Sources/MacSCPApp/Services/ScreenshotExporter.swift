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
            ConnectionProfile(name: "aruba-core-sw", group: "Network", protocolType: .ssh, host: "10.10.101.10", username: "admin", jumpHost: "ops@bastion.lan", sshTunnels: [SSHTunnelRule(localPort: 8443, remoteHost: "10.10.101.10", remotePort: 443)], isNetworkDevice: true, allowLegacySSH: true),
            ConnectionProfile(name: "mikrotik-core", group: "Network", protocolType: .tftp, host: "192.168.88.1", port: 69)
        ]

        state.tftpServerRootPath = "/Users/dev/firmware"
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

        // 7. Side-by-Side File Diff Sheet
        let localConf = FileEntry(name: "nginx.conf", path: "/Users/dev/Projects/NiscalaSCP/nginx.conf", isDirectory: false, size: 3100)
        let remoteConf = FileEntry(name: "nginx.conf", path: "/etc/nginx/nginx.conf", isDirectory: false, size: 3250)
        let diffSample = LineDiffEngine.diff(
            left: """
            server {
                listen 80;
                server_name example.com;
                root /var/www/html;
                client_max_body_size 16M;
                location / {
                    try_files $uri $uri/ =404;
                }
            }
            """,
            right: """
            server {
                listen 443 ssl http2;
                server_name example.com;
                root /var/www/html;
                client_max_body_size 64M;
                location / {
                    try_files $uri $uri/ =404;
                }
                add_header X-Frame-Options SAMEORIGIN;
            }
            """
        )
        let pendingDiff = PendingFileDiff(localEntry: localConf, remoteEntry: remoteConf, diff: diffSample)
        renderView(
            FileDiffSheet(item: pendingDiff, onUploadLocal: {}, onDownloadRemote: {}),
            size: CGSize(width: 920, height: 600),
            colorScheme: .light,
            to: outDir.appendingPathComponent("file-diff.png")
        )

        // 8. Full-Window SSH Client Mode
        let sshState = AppState()
        let switchProfile = ConnectionProfile(
            name: "core-switch-01",
            group: "Network",
            protocolType: .ssh,
            host: "10.10.101.10",
            port: 22,
            username: "admin",
            jumpHost: "ops@bastion.lan",
            sshTunnels: [SSHTunnelRule(localPort: 8443, remoteHost: "10.10.101.10", remotePort: 443)],
            isNetworkDevice: true,
            allowLegacySSH: true
        )
        sshState.activeTab.profile = switchProfile
        sshState.activeTab.isConnected = true
        sshState.activeTab.terminal.loadDemoTranscript(
            label: "SSH: admin@10.10.101.10",
            text: """
            Connected to core-switch-01 (10.10.101.10) via ops@bastion.lan
            Active forward: L :8443 -> 10.10.101.10:443

            CORE-SWITCH-01# show interfaces brief
             Port     Type        Status    Mode      Flow Ctrl
             -------  ----------  --------  --------  ---------
             1/1/1    10G-SFP+    Up        10G-FDX   off
             1/1/2    10G-SFP+    Up        10G-FDX   off
             1/1/3    1G-RJ45     Down      Auto      off
             1/1/4    1G-RJ45     Up        1000-FDX  off

            CORE-SWITCH-01# 
            """
        )
        sshState.appearanceMode = .dark
        renderView(MainWindowView(appState: sshState), size: CGSize(width: 1180, height: 680), colorScheme: .dark, to: outDir.appendingPathComponent("ssh-terminal-full.png"))

        print("Exported 8 screenshots to \(outDir.path)")
    }

    private static func renderView<V: View>(_ view: V, size: CGSize, colorScheme: ColorScheme, to url: URL) {
        let appearance: NSAppearance? = colorScheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
        let bgNSColor: NSColor = colorScheme == .dark
            ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0)
            : NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
        let bgColor = Color(nsColor: bgNSColor)

        let wrapped = view
            .environment(\.colorScheme, colorScheme)
            .frame(width: size.width, height: size.height)
            .background(bgColor)

        let hosting = NSHostingView(rootView: wrapped)
        hosting.appearance = appearance
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = bgNSColor.cgColor
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.isOpaque = true
        window.backgroundColor = bgNSColor
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            bgNSColor.setFill()
            NSRect(origin: .zero, size: hosting.bounds.size).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        // Flatten onto a fully opaque RGB bitmap so GitHub dark mode never shows transparency
        let finalRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: rep.pixelsWide,
            pixelsHigh: rep.pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 3,
            hasAlpha: false,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        if let finalRep, let ctx = NSGraphicsContext(bitmapImageRep: finalRep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            bgNSColor.setFill()
            NSRect(x: 0, y: 0, width: finalRep.pixelsWide, height: finalRep.pixelsHigh).fill()
            if let cgImg = rep.cgImage {
                ctx.cgContext.draw(cgImg, in: CGRect(x: 0, y: 0, width: finalRep.pixelsWide, height: finalRep.pixelsHigh))
            }
            NSGraphicsContext.restoreGraphicsState()
            if let png = finalRep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
            }
        } else if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
        window.close()
    }
}

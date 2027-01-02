import SwiftUI

struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let sections: [(heading: String, body: String)]

    static func == (lhs: HelpTopic, rhs: HelpTopic) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct HelpSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTopicID: String = "quickstart"
    @State private var searchText = ""

    private let topics: [HelpTopic] = [
        HelpTopic(
            id: "quickstart",
            title: "Quick Start",
            icon: "bolt.fill",
            sections: [
                ("Connecting to a Server", "Click the + button in the tab bar or press ⌘N to open the New Host form in the Hosts tab. Choose a protocol (SFTP, SCP, SSH Terminal, FTP/FTPS, WebDAV, S3, or TFTP), sort hosts by A–Z or Recent, fill in your details, and click Connect. Double-clicking any saved host connects immediately."),
                ("Multi-Tab Sessions & Host Groups", "Press ⌘T to open a new host tab while keeping existing connections active. Organize servers into Host Groups (e.g. Production, Staging), or click Import… (⌥⌘I) to migrate sessions from Termius, WinSCP, FileZilla, Cyberduck, OpenSSH, CSV, or JSON. Closing active tabs (⌘W), disconnecting, or quitting (⌘Q) asks for confirmation first."),
                ("Double-Click to Edit / Preview", "Double-clicking any Local file opens it in your default macOS app. Double-clicking any Remote file downloads it to a temp folder, opens it in your default editor/viewer, and automatically uploads changes on save."),
                ("Breadcrumbs & Favorite Folders", "Click any folder segment in the path bar to jump up quickly, click the edit icon to type a path manually, or click the ★ star button to bookmark favorite folders per host.")
            ]
        ),
        HelpTopic(
            id: "protocols",
            title: "Supported Protocols",
            icon: "network",
            sections: [
                ("SFTP & SCP (SSH)", "Supports password, private key (+ passphrase), SSH Agent, Jump Host (ProxyJump), Local/Remote Port Forwarding (-L/-R), Network Device / Switch Mode (Direct SCP GET bar), and Legacy SSH algorithms. Includes SHA-256 host key verification, keep-alive, chmod, chown, remote tar.gz/zip compress & extract, folder size (du -sh), and single-login into the SSH terminal."),
                ("SSH Terminal (Full-Window Client)", "Displays a full-window always-dark SSH terminal without file explorers — ideal for switches, routers, firewalls (HPE/Aruba, Cisco IOS, MikroTik, FortiGate), and CLI-only servers."),
                ("FTP & FTPS", "Supports plain FTP, Explicit TLS (FTPES), and Implicit TLS (FTPS) with MLSD/LIST directory parsing and byte-offset transfer resume."),
                ("WebDAV & Amazon S3", "WebDAV supports HTTP/HTTPS (PROPFIND, PUT, GET, MKCOL, DELETE, MOVE). S3 uses native CryptoKit AWS SigV4 and works with AWS S3, Cloudflare R2, MinIO, and DigitalOcean Spaces."),
                ("TFTP (UDP)", "Supports RFC 1350 and RFC 2348 OACK (blksize/tsize). Use the GET bar in the Remote pane to download by filename, or Drag & Drop from Local/Finder to PUT.")
            ]
        ),
        HelpTopic(
            id: "tftp-server",
            title: "Built-in TFTP Server",
            icon: "antenna.radiowaves.left.and.right",
            sections: [
                ("Serving Firmware & Receiving Backups", "Open Tools → TFTP Server… from the toolbar or the macOS menu bar to serve any local macOS folder to routers, switches, APs, or embedded boards."),
                ("Port 6969 vs Port 69", "macOS reserves ports below 1024 for root. Default port 6969 works immediately without sudo. Copy your Mac's LAN IPv4 address directly from the top of the TFTP Server sheet."),
                ("Security", "The server defaults to Read-Only mode (enable 'Allow Uploads' only when backing up device configs) and strictly blocks path traversal (../) attempts.")
            ]
        ),
        HelpTopic(
            id: "transfers",
            title: "Transfers, Queue & Sync",
            icon: "arrow.left.arrow.right.circle",
            sections: [
                ("Drag & Drop & Conflict Resolution", "Drag files between Local ↔ Remote or from macOS Finder directly into the Remote pane (or onto a specific folder row). If a file already exists, choose Overwrite, Skip, Keep Both, or Overwrite if Newer."),
                ("Transfer Queue", "Open the Queue tab in the bottom panel to view real-time speed (MB/s), ETA, pause/resume (byte-offset resume on SFTP/FTP), set parallel concurrency (1x–4x), or apply a bandwidth limit."),
                ("Synchronize, Diff & Remote Edit", "Use Synchronize (⇧⌘S) for 1-way or bidirectional diff preview, right-click any file → Compare with Local / Remote for side-by-side text diff, press ⌘Y for Local or Remote Quick Look, or toggle Keep Remote Up to Date (⌥⌘U) for automatic real-time uploads.")
            ]
        ),
        HelpTopic(
            id: "terminal",
            title: "Embedded Terminal",
            icon: "terminal",
            sections: [
                ("Native Controlling PTY", "The always-dark bottom terminal runs a real controlling PTY (forkpty), supporting Ctrl+C, Ctrl+D, Ctrl+Z, Tab completion, arrow history, ANSI colors, and 2D alternate-screen TUI apps like vim, nano, and htop."),
                ("Single Sign-On, Snippets & Zoom", "Logging into SFTP/SCP automatically logs into the bottom SSH terminal. Enable 'Follow Dir' to auto-cd, click Snippets for 1-click commands, and press ⌘+ / ⌘- / ⌘0 to zoom terminal font."),
                ("Clean Termination", "Closing a tab (⌘W) or quitting NiscalaSCP (⌘Q) immediately terminates all SSH/PTY sessions and background watchers.")
            ]
        ),
        HelpTopic(
            id: "shortcuts",
            title: "Keyboard Shortcuts",
            icon: "command",
            sections: [
                ("Sessions & Navigation", "⌘N: New Connection   •   ⌥⌘I: Import Sessions   •   ⌘T: New Tab   •   ⌘W: Close Tab   •   ⌘1–⌘9: Switch Tabs   •   ⌘R: Refresh Active Pane   •   ⇧⌘.: Toggle Hidden Files"),
                ("File Operations & Search", "⌘F: Filter / Search Active Pane   •   ⇧⌘N: New Folder   •   F2: Rename   •   ⌘I: Permissions (chmod)   •   ⇧⌘I: Change Owner (chown)   •   ⌘Y: Quick Look (Local or Remote)   •   ⌘⌫: Delete"),
                ("Transfers, Sync & Terminal", "⌘U: Upload Selected   •   ⌘D: Download Selected   •   ⇧⌘S: Synchronize Directories   •   ⌥⌘U: Keep Remote Up to Date   •   ⌥⌘T: Open External Terminal.app   •   ⌘?: Open Help")
            ]
        ),
        HelpTopic(
            id: "security",
            title: "Security & Updates",
            icon: "lock.shield",
            sections: [
                ("AES-256-GCM Encrypted Vault", "Saved passwords and secrets are encrypted locally with CryptoKit AES-256-GCM (0600 permissions) in ~/Library/Application Support/NiscalaSCP/vault.enc — no repetitive Keychain prompts after updates."),
                ("External Password Managers", "Instead of storing passwords locally, pick a Password Source per host: Bitwarden / Vaultwarden (rbw or bw CLI with RAM-only unlock), 1Password (op CLI with Touch ID), KeePassXC (.kdbx), macOS Keychain, Unix pass, or any Custom Command. Native macOS AutoFill is also supported."),
                ("Session Import & Export", "Import hosts with preview and duplicate detection from Termius (CSV / SSH Config / JSON), WinSCP (.ini), FileZilla (sitemanager.xml), Cyberduck (.duck), OpenSSH config, CSV, or NiscalaSCP JSON. Export your profiles to JSON or OpenSSH Config (without passwords)."),
                ("SSH Host Key Verification", "First-time SSH connections display the server's SHA-256 fingerprint for approval and warn immediately if a known host key changes."),
                ("Automatic GitHub Updates", "NiscalaSCP automatically checks GitHub Releases on launch (or manually via NiscalaSCP → Check for Updates…), verifies SHA-256 checksums, swaps the app bundle, and restarts automatically.")
            ]
        )
    ]

    private var filteredTopics: [HelpTopic] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return topics }
        return topics.filter { topic in
            topic.title.lowercased().contains(q)
                || topic.sections.contains { $0.heading.lowercased().contains(q) || $0.body.lowercased().contains(q) }
        }
    }

    private var activeTopic: HelpTopic {
        filteredTopics.first(where: { $0.id == selectedTopicID }) ?? filteredTopics.first ?? topics[0]
    }

    var body: some View {
        HSplitView {
            // Left Sidebar
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Search help…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(MaterialTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8))
                .padding(10)

                Divider()

                List(filteredTopics, selection: $selectedTopicID) { topic in
                    Label(topic.title, systemImage: topic.icon)
                        .font(.callout)
                        .padding(.vertical, 3)
                        .tag(topic.id)
                }
            }
            .frame(minWidth: 200, maxWidth: 230)

            // Right Content
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(MaterialTheme.primaryContainer)
                                    .frame(width: 38, height: 38)
                                Image(systemName: activeTopic.icon)
                                    .font(.title3)
                                    .foregroundStyle(MaterialTheme.onPrimaryContainer)
                            }
                            Text(activeTopic.title)
                                .font(.title2.weight(.bold))
                        }

                        ForEach(activeTopic.sections, id: \.heading) { section in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(section.heading)
                                    .font(.headline)
                                Text(section.body)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(MaterialTheme.surfaceContainerHigh.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(20)
                }

                Divider()

                HStack {
                    Link("Online Docs on GitHub", destination: URL(string: "https://github.com/afifulh/NiscalaSCP/tree/main/docs")!)
                        .font(.caption)
                    Spacer()
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)
            }
            .frame(minWidth: 460)
        }
        .frame(width: 720, height: 520)
    }
}

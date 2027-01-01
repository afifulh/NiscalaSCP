# NiscalaSCP User Guide

NiscalaSCP is a native macOS dual-pane file transfer client and full-window SSH terminal inspired by WinSCP and Material Design 3.

![NiscalaSCP Main Window (Light)](screenshots/main-light.png)

## 1. Connecting & Managing Sessions

1. NiscalaSCP opens directly to the pinned **`Hosts`** tab (non-closable first tab on the left). Click **`+ New Host`** (or press **`⌘N`**) to open the right-side editor inspector, toggle between **Grid** (cards) and **List** views. Click the pencil **Edit** button on a host (or right-click → **Edit Host…**) to open its editor, and double-click a host to connect.
2. Select a protocol (**SFTP**, **SCP**, **SSH Terminal**, **FTP**, **FTPS**, **WebDAV**, **Amazon S3**, or **TFTP**) and choose a **Device Icon** (**Auto-Detect**, **22 mainstream Linux distros**, macOS, Windows, FreeBSD, network/infrastructure icons, or **`Upload Custom Image…`**). You can also swap icons anytime via right-click **`Change Icon…`** — icons sync live to session tab chips.
3. Organize your hosts into collapsible **Host Groups** (e.g. `Production`, `Staging`, `Network`), **Duplicate** any saved host (copies profile + local vault credentials), toggle host sorting between **A–Z** (by name) and **Recent** (by last connected time), or click **Import…** (`⌥⌘I`) to auto-scan and migrate sessions from **Termius**, **WinSCP**, **FileZilla**, **Cyberduck**, **Tabby**, **OpenSSH Config**, **CSV**, or **NiscalaSCP JSON**.
4. Choose a **Password Source**:
   - **NiscalaSCP Vault** (default): AES-256-GCM encrypted in `~/Library/Application Support/NiscalaSCP/vault.enc`. With **Remember password in Encrypted Vault** checked (default), clicking **Connect** on a saved profile automatically saves your password.
   - **External Password Manager** (never stored on disk): **Bitwarden / Vaultwarden** (`rbw` or `bw` CLI with RAM-only unlock & item browser), **1Password** (`op` CLI with Touch ID), **KeePassXC** (`.kdbx`), **macOS Keychain**, **Unix `pass`**, or any **Custom Command**. Native macOS AutoFill is also supported on Username & Password fields.
5. For **SFTP / SCP / SSH Terminal**, you can optionally configure:
   - **Network Device / Switch Mode**: Pure interactive SSH (no POSIX `ls`/`cd`), `^H` Backspace, and direct SCP path fallback.
   - **Windows Host Mode (OpenSSH / PowerShell)**: Skips POSIX `cd ...; exec $SHELL -l` requests when connecting to Windows OpenSSH Server.
   - **Allow Legacy SSH Algorithms**: Enables `ssh-rsa` / SHA-1 KEX for older switches and routers.
   - **Jump Host / Bastion (`ProxyJump`)**: Route SSH/SFTP/SCP through an intermediate bastion host.
   - **Port Forwarding (`-L` / `-R`)**: Add Local or Remote tunnels directly to the SSH profile.
6. **Double-click** any saved host to connect immediately, or use **Export** to back up your sessions to **JSON** or **OpenSSH Config** (passwords excluded).

![Saved Sessions, Groups & Password Managers](screenshots/connection-sheet.png)

![Session Importer](screenshots/import-sessions.png)

## 2. Multi-Tab Sessions & Close Confirmation

- Press **`⌘T`** or click **`+`** next to the last tab to open a new host tab while keeping existing connections active.
- Switch tabs using **`⌘1`** through **`⌘9`**, or close the active tab with **`⌘W`**.
- **Close Session Confirmation**: Closing an active tab (`×` / `⌘W`), clicking **Disconnect**, or quitting NiscalaSCP (`⌘Q`) prompts for confirmation so you never accidentally drop an active transfer or SSH session.
- **Session Restore**: Toggle **View → Restore Last Session on Launch** to automatically remember your last local folder and reconnect your previously open tabs on launch.
- Each tab keeps its own remote connection, active directory, favorites, directory sync watcher, and embedded SSH terminal.

## 3. Full-Window SSH Client & Network Switches

When you connect using the **`SSH Terminal`** protocol, NiscalaSCP hides the Local and Remote file explorers and expands the always-dark PTY terminal to fill the entire window.

![Full-Window SSH Client](screenshots/ssh-terminal-full.png)

- **Seamless Per-Tab Layout**: Keep `SSH Terminal` tabs open right beside dual-pane `SFTP`/`SCP`/`FTP`/`S3` tabs and switch between them instantaneously.
- **Auto-Focus & Resize**: Keyboard focus and PTY grid size (`TIOCSWINSZ`) update automatically whenever you enter or switch to an `SSH Terminal` tab.
- **Network Devices (HPE/Aruba, Cisco IOS, MikroTik, FortiGate)**:
  - Launches a pure interactive SSH shell without trailing `cd ...; exec $SHELL -l` commands (preventing `SSH command execution is not supported`).
  - Automatically sends `^H` (`0x08`) Backspace and handles switch VT100 escape sequences (`ESC E`, `ESC D`, `CSI H`, `CSI P`, `CSI X`).
  - For **SCP** connections to switches that do not expose `pwd`/`ls -la`, the connection stays open and reveals a **Direct SCP GET Bar** (e.g. `/cfg/running-config` or `/os/primary`) plus Drag & Drop uploads.

## 4. Navigating, Breadcrumbs, Favorites & Search

- **Breadcrumbs**: Click any folder segment in the path bar (`/ › var › www › html`) to jump directly to that parent folder. Click the pencil icon (or double-click the path bar) to type a path manually.
- **Favorite Folders**: Click the **★** button in the Remote path bar to open the Favorites popover, bookmark the current folder, or jump to saved favorites for that host.
- **Sorting**: Click any table column header (**Name**, **Size**, **Modified**, **Created**, **Owner**) to sort ascending/descending.
- **Filter & Recursive Search**: Press **`⌘F`** to filter the active pane. Enable **Subfolders** to search recursively across nested directories.

## 5. Transfers, Diff, Archive & Synchronization

- **Double-Click to Edit / Preview**: Double-clicking any **Local** file opens it in your default macOS app. Double-clicking any **Remote** file downloads it to a temp folder, opens it in your default editor/preview app, and automatically uploads changes on save.
- **Drag & Drop**: Drag files between **Local ↔ Remote** or directly from **macOS Finder** into the Remote pane — or drop directly onto a specific folder row to transfer inside that folder.
- **Conflict Resolution**: When a destination file already exists, choose **Overwrite**, **Skip**, **Keep Both (Auto-Rename)**, or **Overwrite if Newer** (with *Apply to all* support).
- **Unified `Activity` Tab**: Monitor live Upload/Download progress (`MB/s`, `ETA`, **Pause/Resume**, `1x–4x` concurrency, bandwidth cap) alongside **Compress / Extract** archive operations (live file-by-file streaming progress bar for `.tar.gz`/`.zip`, elapsed time, and `Done`/`Failed` status). Filter by **All**, **Transfers**, or **Archives**.
- **Inline Bottom-Drawer File Editor & Preview**: Switch the bottom drawer to the **`Preview`** tab (or right-click any file → **Preview in Bottom Panel**) to inspect and edit **Local or Remote** files directly inside NiscalaSCP:
  - **Code & Config Editor**: Native AppKit `NSTextView` with a left **line-number gutter**, active-line highlight, **Save (`⌘S`)** directly to Local disk or **Save & Upload** back to Remote, find bar (`⌘F`), undo/redo, persistent **Wrap** toggle, and unsaved-changes confirmation (`Save` / `Discard` / `Cancel`).
  - **Read-Only Guard**: Valid UTF-8 text/config files up to 512 KB are editable inline; larger/truncated files open read-only so saving never truncates data.
  - **Images & PDFs**: Displays `NSImage` with pixel dimensions and inline scrollable `PDFKit` preview.
  - **Binary Files**: Shows file size, permissions, owner/group, and optional SHA-256 hash.
  - **Lazy Fetch & Size Guards**: Remote files are only downloaded when the bottom drawer is open on the `Preview` tab and cached temporarily. Large files (>2 MB text / >25 MB media) prompt with a 1-click **Load Preview Anyway** button.
- **Quick Look (`⌘Y`)**: Preview selected **Local or Remote** files (images, PDFs, JSON, YAML, code, logs) instantly.
- **Side-by-Side File Diff**: Right-click any file → **Compare with Local / Remote…** (or select one file in each pane → **File Actions → Compare Selected Files**) to inspect line-by-line additions, removals, and modifications with 1-click Upload/Download.

![Side-by-Side File Diff](screenshots/file-diff.png)

- **Remote Archive & Clipboard Tools**: Right-click Remote items to **Compress as `.tar.gz`/`.zip`**, **Extract Archive Here**, **Calculate Folder Size (`du -sh`)**, **Copy Full Path**, **Copy `scp` Command**, or (on S3/R2) **Copy S3 Pre-signed URL** (1h / 24h / 7d).
- **Directory Synchronize (`⇧⌘S`)** & **Keep Remote Up to Date (`⌥⌘U`)**: Preview 1-way or bidirectional diffs before executing, or automatically upload local file changes in real time.

## 6. Always-Dark Embedded Terminal

- Logging into SFTP/SCP/SSH automatically signs you into the SSH terminal (**Single Sign-On**, including secrets resolved from external Password Managers).
- Runs a real controlling PTY (`forkpty`) supporting `Ctrl+C`, `Ctrl+D`, `Tab` completion, arrow history, ANSI colors, blinking cursor, and 2D alternate-screen TUI apps (`vim`, `nano`, `htop`, `less`).
- Click **Snippets** to run saved commands with 1 click (or add your own), zoom with **`⌘+` / `⌘-` / `⌘0`**, and toggle **Follow Dir** in dual-pane tabs so navigating Remote folders automatically runs `cd` in the SSH terminal.

![NiscalaSCP Dark Mode](screenshots/main-dark.png)

## 7. Built-in Sysadmin `Tools` Menu

Open **`Tools`** from the toolbar or the macOS menu bar to access all 9 utilities:
- **TFTP Server** — Built-in RFC 1350/2348 UDP server (port `6969` default / `69` with `sudo`).
- **DHCP Server** — RFC 2131/2132 UDP server with active IPv4 interface selector, IP pool, Active Leases, Static Reservations (`MAC → IP`), and PXE Option 66/67 (port `1067` default / `67` with `sudo`).
- **Syslog Receiver** — RFC 3164/5424 UDP listener (`5514` default / `514` with `sudo`), ANSI-sanitized, severity/keyword filters, and `.log` export.
- **Serial Console (RS-232 / USB-to-Serial)** — Connect to `/dev/cu.*` switch/router console ports (`9600–230400` baud, 8N1) directly in `SwiftTerm`.
- **Network Diagnostics** — `Ping`, `Traceroute`, `TCP Port Check`, and `DNS Lookup` with strict anti-injection validation.
- **Subnet / CIDR Calculator** — IPv4 network, broadcast, usable range, netmask, **wildcard mask**, binary mask, and subnet splitter.
- **HTTP / SSL Certificate Inspector** — TLS chain, expiry countdown, SHA-256 fingerprint, and HTTP status.
- **SSH Key Manager** — List `~/.ssh/*.pub` with SHA-256 fingerprints, generate `ed25519` / `RSA-4096` (`0600` permissions), and deploy via `ssh-copy-id`.
- **Wake-on-LAN (WoL)** — Send 102-byte UDP Magic Packets (also available via right-click **Wake Host (WoL)** on hosts with a saved MAC address).

## 8. Built-in Help & Auto-Updates

- Press **`⌘?`** (or click **`?`** in the toolbar) to open the searchable **In-App Help Center**.
- NiscalaSCP automatically checks GitHub Releases on launch (or manually via **NiscalaSCP → Check for Updates…**), verifies SHA-256 checksums, swaps the app bundle, and relaunches automatically.

![In-App Help Center](screenshots/help-center.png)

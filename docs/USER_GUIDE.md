# NiscalaSCP User Guide

NiscalaSCP is a native macOS dual-pane file transfer client and SSH terminal inspired by WinSCP and Material Design 3.

![NiscalaSCP Main Window (Light)](screenshots/main-light.png)

## 1. Connecting & Managing Sessions

1. Press **`⌘N`** (or click **`+`** in the tab bar) to open **Saved Sessions**.
2. Select a protocol (**SFTP**, **SCP**, **FTP**, **FTPS**, **WebDAV**, **Amazon S3**, or **TFTP**).
3. Organize your hosts into **Host Groups** (e.g. `Production`, `Staging`, `Network`) or click **Import…** (`⌥⌘I`) to migrate sessions from **Termius** (CSV / SSH Config / JSON), **WinSCP** (`.ini`), **FileZilla** (`sitemanager.xml`), **Cyberduck** (`.duck`), **OpenSSH Config**, **CSV**, or **NiscalaSCP JSON**.
4. Choose a **Password Source**:
   - **NiscalaSCP Vault** (default): AES-256-GCM encrypted in `~/Library/Application Support/NiscalaSCP/vault.enc` (with *Remember password* enabled on Connect).
   - **External Password Manager** (never stored on disk): **Bitwarden / Vaultwarden** (`rbw` or `bw` CLI with RAM-only unlock & item browser), **1Password** (`op` CLI with Touch ID), **KeePassXC** (`.kdbx`), **macOS Keychain**, **Unix `pass`**, or any **Custom Command**. Native macOS AutoFill is also supported on Username & Password fields.
5. **Double-click** any saved host to connect immediately, or use **Export** to back up your sessions to **JSON** or **OpenSSH Config** (passwords excluded).

![Saved Sessions & Password Managers](screenshots/connection-sheet.png)

![Session Importer](screenshots/import-sessions.png)

## 2. Multi-Tab Sessions

- Press **`⌘T`** or click **`+`** next to the last tab to open a new host tab while keeping existing connections active.
- Switch tabs using **`⌘1`** through **`⌘9`**, or close the active tab with **`⌘W`**.
- Each tab maintains its own remote connection, active directory, favorites, directory sync watcher, and embedded SSH terminal.

## 3. Navigating, Breadcrumbs, Favorites & Search

- **Breadcrumbs**: Click any folder segment in the path bar (`/ › var › www › html`) to jump directly to that parent folder. Click the pencil icon (or double-click the path bar) to type a path manually.
- **Favorite Folders**: Click the **★** button in the Remote path bar to bookmark the current folder or jump to saved favorites for that host.
- **Sorting**: Click any table column header (**Name**, **Size**, **Modified**, **Created**, **Owner**) to sort ascending/descending.
- **Filter & Recursive Search**: Press **`⌘F`** to filter the active pane. Enable **Subfolders** to search recursively across nested directories.

## 4. Transfers, Drag & Drop, and Synchronization

- **Double-Click to Edit / Preview**: Double-clicking any **Local** file opens it in your default macOS app. Double-clicking any **Remote** file downloads it to a temp folder, opens it in your default editor/preview app, and automatically uploads changes on save.
- **Drag & Drop**: Drag files between **Local ↔ Remote** or directly from **macOS Finder** into the Remote pane — or drop directly onto a specific folder row to transfer inside that folder.
- **Conflict Resolution**: When a destination file already exists, choose **Overwrite**, **Skip**, **Keep Both (Auto-Rename)**, or **Overwrite if Newer** (with *Apply to all* support).
- **Transfer Queue**: View live speed (`MB/s`), `ETA`, **Pause/Resume** (byte-offset resume on SFTP & FTP), adjust parallel concurrency (`1x–4x`), or set a bandwidth cap (`512 KB/s` – `10 MB/s`).
- **Directory Synchronize (`⇧⌘S`)**: Preview 1-way or bidirectional diffs before executing.
- **Quick Look (`⌘Y`)**: Preview selected **Local or Remote** files (images, PDFs, JSON, YAML, code, logs) instantly.
- **Side-by-Side Diff**: Right-click any file → **Compare with Local / Remote…** (or select one file in each pane → **File Actions → Compare Selected Files**) to inspect line-by-line differences before uploading or downloading.
- **Remote Archive & Clipboard Tools**: Right-click Remote items to **Compress as `.tar.gz`/`.zip`**, **Extract Archive Here**, **Calculate Folder Size (`du -sh`)**, **Copy Full Path**, **Copy `scp` Command**, or (on S3/R2) **Copy S3 Pre-signed URL** (1h / 24h / 7d).
- **SSH Jump Host (`ProxyJump`) & Port Forwarding (`-L`/`-R`)**: Configure a Bastion/Jump Host and local/remote port tunnels per SSH profile in **Saved Sessions**.
- **Terminal Snippets, Zoom & Session Restore**: Run saved command snippets with 1 click, zoom terminal font (`⌘+`/`⌘-`/`⌘0`), and automatically restore your last open tabs on launch (**View → Restore Last Session on Launch**).

## 5. Always-Dark Embedded Terminal

- Logging into SFTP/SCP automatically signs you into the bottom SSH terminal (**Single Sign-On**).
- Runs a real controlling PTY (`forkpty`) supporting `Ctrl+C`, `Ctrl+D`, `Tab` completion, arrow history, ANSI colors, blinking cursor, and 2D alternate-screen TUI apps (`vim`, `nano`, `htop`, `less`).
- Toggle **Follow Dir** in the terminal header so navigating Remote folders automatically runs `cd` in the SSH terminal.

![NiscalaSCP Dark Mode](screenshots/main-dark.png)

## 6. Built-in Help & Auto-Updates

- Press **`⌘?`** (or click **`?`** in the toolbar) to open the searchable **In-App Help Center**.
- NiscalaSCP automatically checks GitHub Releases on launch (or manually via **NiscalaSCP → Check for Updates…**), verifies SHA-256 checksums, swaps the app bundle, and relaunches automatically.

![In-App Help Center](screenshots/help-center.png)

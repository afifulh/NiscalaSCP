# NiscalaSCP User Guide

NiscalaSCP is a native macOS dual-pane file transfer client and SSH terminal inspired by WinSCP and Material Design 3.

![NiscalaSCP Main Window (Light)](screenshots/main-light.png)

## 1. Connecting & Managing Sessions

1. Press **`⌘N`** (or click **`+`** in the tab bar) to open **Saved Sessions**.
2. Select a protocol (**SFTP**, **SCP**, **FTP**, **FTPS**, **WebDAV**, **Amazon S3**, or **TFTP**).
3. Organize your hosts into **Host Groups** (e.g. `Production`, `Staging`, `Network`) or click **Import ~/.ssh/config** to import existing SSH hosts automatically.
4. Click **Save** to store the profile (secrets are encrypted locally with AES-256-GCM in `~/Library/Application Support/NiscalaSCP/vault.enc` — no macOS Keychain popups).
5. **Double-click** any saved host to connect immediately.

![Saved Sessions & Host Groups](screenshots/connection-sheet.png)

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

- **Drag & Drop**: Drag files between **Local ↔ Remote** or directly from **macOS Finder** into the Remote pane — or drop directly onto a specific folder row to transfer inside that folder.
- **Conflict Resolution**: When a destination file already exists, choose **Overwrite**, **Skip**, **Keep Both (Auto-Rename)**, or **Overwrite if Newer** (with *Apply to all* support).
- **Transfer Queue**: View live speed (`MB/s`), `ETA`, **Pause/Resume** (byte-offset resume on SFTP & FTP), adjust parallel concurrency (`1x–4x`), or set a bandwidth cap (`512 KB/s` – `10 MB/s`).
- **Directory Synchronize (`⇧⌘S`)**: Preview 1-way or bidirectional diffs before executing.
- **Keep Remote Up to Date (`⌥⌘U`)**: Automatically uploads local file changes in real time.
- **Remote File Editing**: Right-click any remote file → **Edit in Default Editor (Auto-Upload)** to edit locally and automatically re-upload on save.

## 5. Always-Dark Embedded Terminal

- Logging into SFTP/SCP automatically signs you into the bottom SSH terminal (**Single Sign-On**).
- Runs a real controlling PTY (`forkpty`) supporting `Ctrl+C`, `Ctrl+D`, `Tab` completion, arrow history, ANSI colors, blinking cursor, and 2D alternate-screen TUI apps (`vim`, `nano`, `htop`, `less`).
- Toggle **Follow Dir** in the terminal header so navigating Remote folders automatically runs `cd` in the SSH terminal.

![NiscalaSCP Dark Mode](screenshots/main-dark.png)

## 6. Built-in Help & Auto-Updates

- Press **`⌘?`** (or click **`?`** in the toolbar) to open the searchable **In-App Help Center**.
- NiscalaSCP automatically checks GitHub Releases on launch (or manually via **NiscalaSCP → Check for Updates…**), verifies SHA-256 checksums, swaps the app bundle, and relaunches automatically.

![In-App Help Center](screenshots/help-center.png)

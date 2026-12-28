# NiscalaSCP

> *Born from a quiet longing for WinSCP on macOS — crafted where no other tool quite felt like home, and thoughtfully shaped around the workflows I reach for every day.*

Native macOS dual-pane file transfer client & SSH terminal inspired by **WinSCP** and **Material Design 3**, built with **Swift 6 + SwiftUI** (Apple Silicon standalone `.app` — **no Homebrew required to run**).

![NiscalaSCP Main Window](docs/screenshots/main-light.png)

## Highlights

- **6 Transfer Protocols + Built-in TFTP Server**:
  - **SFTP & SCP** (`libssh2` bundled): Password, Private Key + Passphrase, SSH Agent, **SSH Jump Host (`ProxyJump`)**, **SSH Port Forwarding (`-L`/`-R`)**, SHA-256 `known_hosts` verification, 30s Keep-Alive + 1-click Reconnect, `chmod`, `chown`, **Remote Archive (`.tar.gz`/`.zip` compress & extract)**, and **Folder Size (`du -sh`)**.
  - **FTP / FTPS** (`libcurl` bundled): Plain FTP, Explicit TLS (FTPES), Implicit TLS (FTPS), `MLSD` + `LIST`, byte-offset resume.
  - **WebDAV**: Native `URLSession` + `XMLParser` (HTTP/HTTPS).
  - **Amazon S3 & S3-Compatible**: Native `CryptoKit` AWS SigV4 (AWS S3, Cloudflare R2, MinIO, DigitalOcean Spaces) + **Copy Pre-signed URL** (1h / 24h / 7d).
  - **TFTP Client & Built-in TFTP Server**: Pure Swift UDP (`RFC 1350` + `RFC 2348` `blksize`/`tsize`), GET by filename, Drag & Drop PUT, Tftpd64-style server with LAN IP copy & path-traversal protection.
- **Material Design 3 Dual-Pane Commander UI**:
  - **Left**: Local macOS filesystem | **Right**: Remote server | **Bottom**: Always-dark native PTY terminal
  - Interactive **Breadcrumbs** + **★ Favorite Folders** per host
  - Full column sorting (**Name**, **Size**, **Modified**, **Created**, **Owner**)
  - Inline filter & **Recursive Subfolder Search** (`⌘F`), **Quick Look for Local & Remote files (`⌘Y`)**, **Side-by-Side File Diff (Local vs Remote)**, **Auto / Light / Dark** appearance
- **Multi-Tab Sessions, Importer & Native PTY Terminal**:
  - Multiple simultaneous hosts (`⌘T`, `⌘W`, `⌘1`–`⌘9`), **Host Groups**, **Session Restore** on launch, double-click host to connect
  - **Session Importer (`⌥⌘I`) & Exporter**: Import with preview & duplicate detection from **Termius** (CSV / SSH Config / JSON), **WinSCP** (`.ini`), **FileZilla** (`sitemanager.xml`), **Cyberduck** (`.duck` & auto-detect), **OpenSSH Config**, **CSV**, and **NiscalaSCP JSON** — plus export to **JSON** or **OpenSSH Config**
  - **Single Sign-On** into both SFTP/SCP and the bottom SSH terminal (`forkpty` controlling PTY with `Ctrl+C`, `Tab`, ANSI colors, blinking cursor, **Follow Dir**, **Command Snippets**, **Font Zoom `⌘+`/`⌘-`/`⌘0`**, and 2D VT100 alternate screen for `vim`/`nano`/`htop`)
  - Guaranteed SSH & PTY cleanup on tab close and app quit (`⌘Q`)
- **Advanced Transfers, Password Managers & Auto-Updates**:
  - **Double-click** any Local or Remote file to **Edit / Preview** in your default macOS app (with automatic re-upload on save for remote files)
  - Two-way **Drag & Drop** (including drop directly onto specific folder rows & from Finder)
  - **Overwrite / Conflict Prompt** (Overwrite, Skip, Keep Both, Overwrite if Newer, Apply to All)
  - **Transfer Queue** with real-time Speed (`MB/s`), `ETA`, Pause/Resume (byte-offset resume on SFTP/FTP), Parallel Concurrency (`1x–4x`), and Bandwidth Limit
  - **Directory Synchronize** (diff preview), **Keep Remote Up to Date** (`⌥⌘U`)
  - **External Password Managers + Encrypted Vault**: Fetch passwords dynamically at connect time (RAM-only) from **Bitwarden / Vaultwarden** (`rbw`/`bw`), **1Password** (`op` + Touch ID), **KeePassXC**, **macOS Keychain / Apple Passwords AutoFill**, **Unix `pass`**, or any **Custom Command** — or store locally in an **AES-256-GCM Encrypted Vault** (`0600`, zero Keychain popups)
  - **In-App Help Center** (`⌘?`) and **Automatic GitHub Releases Updater** (SHA-256 verified)

## Screenshots

| Dark Mode | Saved Sessions & Password Managers |
| :---: | :---: |
| ![Dark Mode](docs/screenshots/main-dark.png) | ![Saved Sessions](docs/screenshots/connection-sheet.png) |

| Session Importer (Termius, WinSCP, FileZilla, Cyberduck) | Built-in TFTP Server |
| :---: | :---: |
| ![Session Importer](docs/screenshots/import-sessions.png) | ![TFTP Server](docs/screenshots/tftp-server.png) |

| In-App Help Center | |
| :---: | :---: |
| ![Help Center](docs/screenshots/help-center.png) | |

## Installation

Download the latest standalone `.dmg` from [GitHub Releases](https://github.com/afifulh/NiscalaSCP/releases), open it, and drag **NiscalaSCP.app** into **Applications**. All required libraries (`libssh2`, `libcurl`, OpenSSL) are bundled inside the `.app` — no Homebrew installation needed!

Or install via the included Homebrew Cask formula ([Packaging/Homebrew/niscalascp.rb](Packaging/Homebrew/niscalascp.rb)):
```bash
brew install --cask Packaging/Homebrew/niscalascp.rb
```

## Documentation

- [User Guide](docs/USER_GUIDE.md)
- [Supported Protocols Reference](docs/PROTOCOLS.md)
- [TFTP Client & Built-in Server Guide](docs/TFTP_GUIDE.md)
- [Keyboard Shortcuts](docs/SHORTCUTS.md)

## Build from Source

Prerequisites (only needed for building from source):
```bash
brew install libssh2 curl
```

```bash
# Run automated test suite
swift run --build-system native NiscalaSCPTestRunner

# Build standalone NiscalaSCP.app (bundles dylibs into Frameworks/)
./scripts/bundle.sh
open build/NiscalaSCP.app

# Package .dmg, .zip, and SHA256SUMS.txt
./scripts/package_dmg.sh
```

## License

[MIT + No Capture License (MITNC-1.1)](LICENSE) (`SPDX-License-Identifier: LicenseRef-MITNC-1.1`) © 2026 afifulh

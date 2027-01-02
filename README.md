# NiscalaSCP

[![Latest Release](https://img.shields.io/github/v/release/afifulh/NiscalaSCP?label=release&color=blue)](https://github.com/afifulh/NiscalaSCP/releases/latest)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black)](https://github.com/afifulh/NiscalaSCP/releases/latest)
[![Apple Silicon](https://img.shields.io/badge/arch-arm64-orange)](https://github.com/afifulh/NiscalaSCP/releases/latest)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138)](https://www.swift.org/)
[![License: MITNC-1.1](https://img.shields.io/badge/license-MITNC--1.1-green)](LICENSE)

> *Born from a quiet longing for WinSCP on macOS — crafted where no other tool quite felt like home, and thoughtfully shaped around the workflows I reach for every day.*

Native macOS dual-pane file transfer client & full-window SSH terminal inspired by **WinSCP** and **Material Design 3**, built with **Swift 6 + SwiftUI** (Apple Silicon standalone `.app` — **no Homebrew required to run**).

![NiscalaSCP Main Window](docs/screenshots/main-light.png)

## Why NiscalaSCP?

| Feature | NiscalaSCP | WinSCP | Cyberduck | Termius | Transmit |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Native macOS (Swift 6 + SwiftUI) | Yes | Windows only | Partial (Java) | Electron | Yes |
| Dual-pane file commander | Yes | Yes | No (single pane) | No | Yes |
| Full-window SSH terminal (`SwiftTerm`) | Yes | Separate (PuTTY) | No | Yes | No |
| Inline editor with line numbers | Yes | External | External | No | Yes |
| Direct Termius / WinSCP / FileZilla import | Yes | — | Partial | — | No |
| Built-in TFTP / DHCP / Syslog / Serial Console | Yes | No | No | No | No |
| Encrypted local vault + external PMs | Yes | Yes | Keychain | Paid cloud | Keychain |
| Price | **Free (MITNC-1.1)** | Free | Free / Donation | Freemium | Paid |

## Highlights

- **7 Protocols + Built-in TFTP Server**:
  - **SFTP & SCP** (`libssh2` bundled): Password, Private Key + Passphrase, SSH Agent, **SSH Jump Host (`ProxyJump`)**, **SSH Port Forwarding (`-L`/`-R`)**, **Network Device / Switch Mode** (Direct SCP GET bar, graceful fallback when POSIX `ls`/`pwd` is unavailable, `^H` Backspace, Legacy `ssh-rsa`/SHA-1 algorithms), **Windows Host Mode** (OpenSSH / PowerShell, skips POSIX `exec`), SHA-256 `known_hosts` verification, Keep-Alive + 1-click Reconnect, `chmod`, `chown`, **Remote Archive (`.tar.gz`/`.zip` compress & extract)**, and **Folder Size (`du -sh`)**.
  - **SSH Terminal** (Full-Window SSH Client): Dedicated always-dark interactive SSH client without file explorers — ideal for switches, routers, firewalls (HPE/Aruba, Cisco IOS, MikroTik, FortiGate), and CLI-only servers. Auto-focus, automatic `TIOCSWINSZ` resize, Jump Host & Tunnel badges, Snippets, and Font Zoom.
  - **FTP / FTPS** (`libcurl` bundled): Plain FTP, Explicit TLS (FTPES), Implicit TLS (FTPS), `MLSD` + `LIST`, byte-offset resume.
  - **WebDAV**: Native `URLSession` + `XMLParser` (HTTP/HTTPS).
  - **Amazon S3 & S3-Compatible**: Native `CryptoKit` AWS SigV4 (AWS S3, Cloudflare R2, MinIO, DigitalOcean Spaces) + **Copy Pre-signed URL** (1h / 24h / 7d).
  - **TFTP Client & Built-in TFTP Server**: Pure Swift UDP (`RFC 1350` + `RFC 2348` `blksize`/`tsize`), GET by filename, Drag & Drop PUT, Tftpd64-style server with LAN IP copy & path-traversal protection.
- **Material Design 3 Dual-Pane Commander & Full SSH UI**:
  - **File Transfer Tabs**: Local macOS (left) | Remote server (right) | Always-dark native PTY terminal (bottom)
  - **SSH Terminal Tabs**: Full-window always-dark SSH client with instant keyboard focus
  - Interactive **Breadcrumbs** + **★ Favorite Folders** popover per host
  - Full column sorting (**Name**, **Size**, **Modified**, **Created**, **Owner**)
  - Inline filter & **Recursive Subfolder Search** (`⌘F`), **Inline Bottom-Drawer Code/Config Editor** (native `NSTextView` with **line-number gutter**, active-line highlight, **Save `⌘S`** to Local disk or auto-upload to Remote, **Word Wrap** toggle, find bar, undo/redo, unsaved-changes guard, image/PDF preview & binary SHA-256 metadata), **Quick Look for Local & Remote files (`⌘Y`)**, **Side-by-Side File Diff (Local vs Remote)**, **Auto / Light / Dark** appearance
- **Termius-Style Pinned `Hosts` Tab, Multi-Tab Sessions & Native PTY Terminal**:
  - **Pinned `Hosts` Tab** (first non-closable tab on launch) with **Grid / List** toggle, **22 mainstream Linux distro & OS/device icons** (Ubuntu, Debian, Arch, Manjaro, Mint, Fedora, RHEL, CentOS, Rocky, Alma, openSUSE, Alpine, Kali, Gentoo, NixOS, Pop!_OS, elementary, Oracle, Proxmox, Amazon Linux, Raspberry Pi, macOS, Windows, FreeBSD, Router, Switch, Firewall, NAS, Cloud, DB, Docker), **custom image icon upload**, right-click **`Change Icon…`**, and **live icon sync to session tab chips**
  - Multiple simultaneous hosts (`⌘T`, `⌘W`, `⌘1`–`⌘9`), **Collapsible Host Groups**, **Duplicate Saved Host/Session** (including local vault credentials), **Sort Hosts (`A–Z` / `Recent`)**, **Session Restore** on launch, double-click host to connect, and **Close Session Confirmation** on active tab close, Disconnect, and Quit (`⌘Q`)
  - **Session Importer (`⌥⌘I`) & Exporter**: Auto-scans installed macOS tools (**OpenSSH**, **Cyberduck**, **FileZilla**, **Tabby**, **Termius** direct opt-in local DB import with Keychain consent, and **WinSCP** exports) with 3-step review, deduplication, and CRLF/BOM CSV + SSH config group fixes — plus export to **JSON** or **OpenSSH Config**
  - **Single Sign-On** into both SFTP/SCP/SSH and the **`SwiftTerm`-powered** VT100/XTerm/TrueColor PTY terminal (`forkpty` with `Ctrl+C`, `Tab`, full UTF-8, box-drawing, 24-bit TrueColor, switch `^H` compatibility, **Follow Dir**, **Command Snippets**, **Font Zoom `⌘+`/`⌘-`/`⌘0`**, and flawless TUI rendering for **Antigravity CLI**, `vim`, `nano`, `htop`, and `tmux`)
  - Guaranteed SSH & PTY cleanup on tab close and app quit (`⌘Q`)
- **Advanced Transfers, Password Managers & Auto-Updates**:
  - **Double-click** any Local or Remote file to **Edit / Preview** in your default macOS app (with automatic re-upload on save for remote files)
  - Two-way **Drag & Drop** (including drop directly onto specific folder rows & from Finder)
  - **Overwrite / Conflict Prompt** (Overwrite, Skip, Keep Both, Overwrite if Newer, Apply to All)
  - **Unified `Activity` Tab** combining live Upload/Download progress (speed `MB/s`, `ETA`, Pause/Resume/Cancel/Retry, `1x–4x` concurrency, bandwidth cap), Queue management, and **live-streaming Compress/Extract progress** (`0% → 100%`, file counter, elapsed time) with `All` / `Transfers` / `Archives` filters
  - **Built-in Sysadmin `Tools` Suite** (Toolbar & macOS Menu Bar): **TFTP Server**, **DHCP Server** (RFC 2131 + PXE Option 66/67 + Leases + Static Reservations), **Syslog Receiver** (RFC 3164/5424 UDP, ANSI-sanitized), **Serial Console** (RS-232 / USB-to-Serial in `SwiftTerm`), **Network Diagnostics** (`Ping`, `Traceroute`, `TCP Port Check`, `DNS Lookup`), **Subnet / CIDR Calculator**, **HTTP / SSL Certificate Inspector**, **SSH Key Manager** (`ed25519` / `RSA-4096` + `ssh-copy-id`), and **Wake-on-LAN (WoL)**
  - **Directory Synchronize** (diff preview), **Keep Remote Up to Date** (`⌥⌘U`)
  - **External Password Managers + Encrypted Vault**: Fetch passwords dynamically at connect time (RAM-only) from **Bitwarden / Vaultwarden** (`rbw`/`bw`), **1Password** (`op` + Touch ID), **KeePassXC**, **macOS Keychain / Apple Passwords AutoFill**, **Unix `pass`**, or any **Custom Command** — or store locally in an **AES-256-GCM Encrypted Vault** (`0600`, zero Keychain popups) with auto-save on Connect
  - **In-App Help Center** (`⌘?`) and **Automatic GitHub Releases Updater** (SHA-256 verified)

## Screenshots

| Dark Mode | Full-Window SSH Client |
| :---: | :---: |
| ![Dark Mode](docs/screenshots/main-dark.png) | ![Full-Window SSH Client](docs/screenshots/ssh-terminal-full.png) |

| Saved Sessions, Groups & Password Managers | Side-by-Side File Diff |
| :---: | :---: |
| ![Saved Sessions](docs/screenshots/connection-sheet.png) | ![Side-by-Side Diff](docs/screenshots/file-diff.png) |

| Session Importer (Termius, WinSCP, FileZilla, Cyberduck) | Built-in TFTP Server |
| :---: | :---: |
| ![Session Importer](docs/screenshots/import-sessions.png) | ![TFTP Server](docs/screenshots/tftp-server.png) |

| In-App Help Center | |
| :---: | :---: |
| ![Help Center](docs/screenshots/help-center.png) | |

## Installation

**Requirements:** macOS 26 (Tahoe) or later on Apple silicon (arm64). Intel Macs are not supported.

### Option 1: Homebrew Tap (Recommended)

```bash
brew install --cask afifulh/tap/niscalascp
```

### Option 2: Direct Download (`.dmg`)

Download the latest standalone `.dmg` from [GitHub Releases](https://github.com/afifulh/NiscalaSCP/releases), open it, and drag **NiscalaSCP.app** into **Applications**. All required libraries (`libssh2`, `libcurl`, OpenSSL) are bundled inside the `.app` — no Homebrew installation needed!

> **First-launch note (Gatekeeper):** NiscalaSCP is currently ad-hoc signed rather than Apple-notarized. If macOS says the app cannot be opened or is damaged, clear the quarantine attribute once in Terminal:
> ```bash
> xattr -cr /Applications/NiscalaSCP.app
> ```

### Option 3: Local Cask Formula

```bash
brew install --cask Packaging/Homebrew/niscalascp.rb
```

This formula is a copy of the tap cask. Its `postflight` runs `xattr -cr` on `NiscalaSCP.app` to clear the quarantine attribute after install.

## Documentation

- [User Guide](docs/USER_GUIDE.md)
- [Supported Protocols Reference](docs/PROTOCOLS.md)
- [TFTP Client & Built-in Server Guide](docs/TFTP_GUIDE.md)
- [Keyboard Shortcuts](docs/SHORTCUTS.md)
- [Design System (Material Design 3)](DESIGN.md)
- [Changelog](CHANGELOG.md)
- [Contributing](CONTRIBUTING.md)
- [Security Policy](SECURITY.md)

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

# Regenerate Retina screenshots in docs/screenshots/
./scripts/capture_screenshots.sh
```

**Gerbang minos:** `scripts/bundle.sh` menjalankan `scripts/check_minos.sh`, yang menolak Mach-O bukan arm64 atau dengan minos di atas 26.0. Tidak ada override.

## CI/CD

Two GitHub Actions workflows run on macOS 26 (`macos-26`):

- **CI** (`.github/workflows/ci.yml`) runs on every pull request and push to `main`. It compiles the release build for arm64 with `MACOSX_DEPLOYMENT_TARGET=26.0`, runs the test runner, `swift test`, and the minos gate tests (`scripts/test_check_minos.sh`).
- **Release** (`.github/workflows/release.yml`) runs only on `v*` tags, inside the `release` environment, which requires maintainer approval before the job starts. It runs the test runner and `swift test` (not the minos gate tests), then builds, packages, and publishes `.dmg`, `.zip`, and `SHA256SUMS.txt`. The packaging step includes the minos gate.

## License

[MIT + No Capture License (MITNC-1.1)](LICENSE) (`SPDX-License-Identifier: LicenseRef-MITNC-1.1`) © 2026 afifulh

# NiscalaSCP

Native macOS dual-pane file transfer client inspired by **WinSCP** and **Material Design 3**, built with **Swift 6 + SwiftUI** via Swift Package Manager.

## Features

- **6 Transfer Protocols + Built-in TFTP Server**:
  - **SFTP** (`libssh2`: password, private key + passphrase, SSH agent, SHA-256 `known_hosts` verification)
  - **SCP** (`libssh2` SCP stream + safe POSIX shell-quoted operations)
  - **FTP / FTPS** (`libcurl`: plain FTP, Explicit TLS / FTPES, Implicit TLS / FTPS, `MLSD` + UNIX `LIST`)
  - **WebDAV** (`URLSession` + `XMLParser`: `PROPFIND`, `MKCOL`, `PUT`, `GET`, `DELETE`, `MOVE`)
  - **Amazon S3 & S3-Compatible** (`URLSession` + `CryptoKit` AWS SigV4: AWS S3, Cloudflare R2, MinIO, DigitalOcean Spaces)
  - **TFTP Client & Built-in TFTP Server** (pure Swift UDP RFC 1350 + RFC 2348 `OACK` `blksize`/`tsize`, GET by filename, Drag & Drop PUT, Tftpd64-style server with LAN IP display & path traversal protection)
- **Dual-Pane Commander UI (Material Design 3)**:
  - Left: Local macOS filesystem | Right: Remote server | Bottom: Always-dark native PTY Terminal
  - Auto / Light / Dark appearance toggle
  - Full column sorting: **Name**, **Size**, **Modified**, **Created**, **Owner**
  - Inline filter bar (`⌘F`), Quick Look (`⌘Y`), `chmod` (`⌘I`), `chown` (`⇧⌘I`), Rename (`F2`), Delete (`⌘⌫`)
- **Multi-Tab Sessions & Host Groups**:
  - Connect to multiple hosts simultaneously (`⌘T`, `⌘W`, `⌘1`–`⌘9`)
  - Organize saved sessions into **Host Groups** + one-click import from `~/.ssh/config`
  - **Single Sign-On** into both SFTP/SCP browser and bottom native SSH terminal (`forkpty` controlling terminal with full `Ctrl+C`, `Tab`, arrows, ANSI colors)
  - Guaranteed SSH & PTY cleanup on tab close and app quit (`⌘Q`)
- **Advanced Transfer & Sync**:
  - Two-way **Drag & Drop** (Local ↔ Remote & Finder → Remote)
  - **Overwrite / Conflict Prompt** (Overwrite, Skip, Keep Both, Overwrite if Newer, Apply to All)
  - **Transfer Queue** with Pause/Resume, Retry, Cancel, Parallel Concurrency (1x–4x), and Bandwidth Throttling
  - **Directory Synchronize** (1-way & bidirectional diff preview) + **Keep Remote Directory up to Date** (`⌥⌘U`)
  - **Remote File Editing** (open in default macOS editor + auto-upload on save)
- **Security & Auto-Updates**:
  - **AES-256-GCM Encrypted Local Vault** (`CryptoKit`, `0600` permissions) — zero Keychain popups across rebuilds/updates
  - **SSH Host Key Verification** (SHA-256 fingerprint dialog with MITM mismatch warning)
  - **GitHub Releases Auto-Updater** with SHA-256 checksum verification (`NiscalaSCP → Check for Updates…`)

## Installation

Download the latest `.dmg` from [GitHub Releases](https://github.com/afifulh/NiscalaSCP/releases), open it, and drag **NiscalaSCP.app** into **Applications**.

> Requires Homebrew `libssh2` and `curl`:
> ```bash
> brew install libssh2 curl
> ```

## Build from Source

```bash
# Run automated test suite (16 tests)
swift run --build-system native NiscalaSCPTestRunner

# Build NiscalaSCP.app
./scripts/bundle.sh
open build/NiscalaSCP.app

# Build release artifacts (.dmg, .zip, SHA256SUMS.txt)
./scripts/package_dmg.sh
```

## License

[MIT + No Capture License (MITNC-1.1)](LICENSE) (`SPDX-License-Identifier: LicenseRef-MITNC-1.1`) © 2026 afifulh

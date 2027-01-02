# Changelog

All notable changes to **NiscalaSCP** are documented in this file.

## [Unreleased]

### Added
- Tes gerbang minos untuk dylib minos 27 di dalam bundle dan bundle tanpa Mach-O.

### Changed
- `Package.swift` (swift-tools-version 6.2, `.macOS(.v26)`) dan target kompilasi bundle (`MACOSX_DEPLOYMENT_TARGET` 26.0) disamakan dengan minimum macOS 26; sebelumnya 14.0.
- `scripts/bundle.sh` gagal bila ada Mach-O di bundle yang bukan arm64 atau minos-nya di atas 26.0 (`scripts/check_minos.sh`). Batas ini konstanta, tidak dibaca dari lingkungan. Tidak ada override.

## [2.1.0] - 2027-01-01

### Security
- SSH host keys are now verified on the authenticating connection, including on reconnect and behind jump hosts.
- Embedded SSH terminals now confirm unknown host keys before auto-filling credentials and disable credential auto-fill when using a jump host.
- File names sent by a server can no longer write outside the destination folder.

### Changed
- NiscalaSCP now requires macOS 26 (Tahoe) or later on Apple silicon. Do not install this version on macOS 14 or 15: the app will not open there.
- Profiles that connect through a jump host ask once to trust the destination host key, and their embedded terminal no longer auto-fills the password.

## [2.0.4] - 2026-12-30

### Fixed
- Fixed a Swift 6 `@MainActor` `SIGTRAP` crash on disconnect in `SerialTerminalSession` by moving `DispatchSource.makeReadSource` creation to a `nonisolated static` helper.

## [2.0.3] - 2026-12-29

### Fixed
- Cleared failed tab state and closed empty failed tabs on connection error.
- Prevented duplicate concurrent connection attempts and deduplicated repeated error alerts.
- Added shared `HostActionButtons` with distinctive per-button hover states and smoother host inspector slide transition.
- Added SSH keep-alive options (`TCPKeepAlive`, `ServerAliveInterval=5`, `ServerAliveCountMax=2`, `ConnectTimeout=10`) in `EmbeddedTerminalSession` so dropped/rebooted hosts disconnect cleanly.

## [2.0.2] - 2026-12-29

### Fixed
- Added `ETag` / `If-None-Match` caching and `/releases/latest` HTML redirect fallback in `GitHubUpdater` to handle GitHub API HTTP `403` rate limits.

## [2.0.1] - 2026-12-29

### Changed
- Host editing inspector now opens strictly via the **Edit** button.
- Added connecting progress banner, spinner, and placeholder feedback while connecting to a host.

## [2.0.0] - 2026-12-29

### Added
- **Sysadmin `Tools` suite** (Toolbar & macOS Menu Bar): TFTP Server, DHCP Server (RFC 2131/2132 + PXE Option 66/67), Syslog Receiver (RFC 3164/5424), Serial Console (`/dev/cu.*` in `SwiftTerm`), Network Diagnostics (`Ping`, `Traceroute`, `TCP Port Check`, `DNS Lookup`), Subnet/CIDR Calculator, HTTP/SSL Inspector, SSH Key Manager (`ed25519` / `RSA-4096`), and Wake-on-LAN.
- **Unified `Activity` tab** combining transfers, queue, and real-time streaming compress/extract progress (`0% → 100%`, file counter, elapsed time).
- **Direct Termius local DB import** (opt-in, pure Swift, zero new dependencies) and 3-step import sheet — contributed by [@wafihafidzon](https://github.com/wafihafidzon) (PR #3).

### Fixed
- Fixed 5 CSV and SSH config parser bugs (CRLF, `Hostname/IP` header, UTF-8 BOM, `# Group:` association, and skipping `telnet` rows) — PR #3.

## [1.8.1] - 2026-12-29

### Changed
- Adopted Material Design 3 + anti-slop guidelines (`DESIGN.md`): flatter resting `HostGridCard` shadows, cleaner iconography (`dot.scope`), and removal of redundant `✓` prefixes.

## [1.8.0] - 2026-12-29

### Added
- Termius-style pinned `Hosts` tab with Grid/List toggle and instant inspector editing.
- 22 mainstream Linux distro & OS/device icons plus custom image upload and live tab icon sync.
- Windows Host (OpenSSH / PowerShell) mode.
- Native AppKit inline code/config editor with line-number gutter (`NSRulerView`), `Save ⌘S`, and unsaved-changes guard.

## [1.7.0] - 2026-12-28

### Added
- Inline bottom-drawer `Preview` tab with word wrap toggle.

## [1.6.1] - 2026-12-28

### Added
- Duplicate saved host/session including local encrypted vault credentials.

## [1.6.0] - 2026-12-28

### Changed
- Replaced terminal renderer with **SwiftTerm 1.21.0** for full VT100/XTerm/TrueColor support.

## [1.5.0] - 2026-12-28

### Added
- Auto-import scanner for locally installed tools (Termius, OpenSSH, Cyberduck, FileZilla, Tabby, and WinSCP exports).

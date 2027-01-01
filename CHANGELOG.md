# Changelog

All notable changes to **NiscalaSCP** are documented in this file.

## [Unreleased]

### Added
- `ALLOW_HIGHER_MINOS=1` untuk build lokal di macOS 15/26: kegagalan gerbang minos menjadi peringatan. Ditolak bila `CI=true`. Tidak memenuhi syarat macOS 14; jangan dipakai untuk rilis.
- Tes gerbang minos untuk dylib minos 15 di dalam bundle, bundle tanpa Mach-O, dan override.

### Changed
- `scripts/bundle.sh` now fails the build when any bundled Mach-O is not arm64 or has a minimum macOS (`minos`) above 14.0 (`scripts/check_minos.sh`). Batas 14.0 adalah konstanta, tidak dibaca dari lingkungan. Until the dependency build runs on macOS 14, the next release build is expected to fail this gate.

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

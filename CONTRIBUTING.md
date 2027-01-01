# Contributing to NiscalaSCP

Thank you for your interest in contributing to NiscalaSCP.

## Workflow

1. Fork the repository and create a new branch from `main` (for example `feat/my-feature` or `fix/some-bug`).
2. Keep changes focused and small.
3. Run the automated test suite and verify the app builds cleanly before opening a Pull Request.
4. Open a PR against `main` describing what changed, why, and how you tested it.

Please do not commit directly to `main`.

## Prerequisites (Building from Source)

- macOS 26+ (Tahoe or newer), Apple silicon (arm64). Intel Macs are not supported.
- Swift 6 toolchain (Xcode or Command Line Tools)
- Homebrew build dependencies:

```bash
brew install libssh2 curl
```

## Build & Test Commands

```bash
# Run the automated test suite
swift run --build-system native NiscalaSCPTestRunner

# Build the standalone .app bundle (bundles dylibs into Frameworks/)
./scripts/bundle.sh
open build/NiscalaSCP.app

# Package .dmg, .zip, and SHA256SUMS.txt
./scripts/package_dmg.sh
```

**Gerbang minos:** `scripts/bundle.sh` menjalankan `scripts/check_minos.sh`, yang menolak Mach-O bukan arm64 atau dengan minos di atas 26.0. Tidak ada override. Bila build dependensi gagal gerbang, laporkan; jangan melonggarkan batas.

## UI & Code Conventions

- Follow the Material Design 3 and anti-slop guidelines in [DESIGN.md](DESIGN.md).
- Avoid adding external dependencies when Swift standard library or Apple frameworks suffice.
- Keep comments concise and focused on *why* rather than restating the code.
- Ensure SSH/network inputs are validated and never interpolated unsafely into shell commands.

## Discussions & Issues

- Found a bug? Open a [Bug Report](.github/ISSUE_TEMPLATE/bug_report.yml).
- Have an idea? Open a [Feature Request](.github/ISSUE_TEMPLATE/feature_request.yml) or start a thread in GitHub Discussions.

## License

By contributing, you agree that your contributions will be licensed under the [MIT + No Capture License (MITNC-1.1)](LICENSE).

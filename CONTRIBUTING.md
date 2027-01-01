# Contributing to NiscalaSCP

Thank you for your interest in contributing to NiscalaSCP.

## Workflow

1. Fork the repository and create a new branch from `main` (for example `feat/my-feature` or `fix/some-bug`).
2. Keep changes focused and small.
3. Run the automated test suite and verify the app builds cleanly before opening a Pull Request.
4. Open a PR against `main` describing what changed, why, and how you tested it.

Please do not commit directly to `main`.

## Prerequisites (Building from Source)

- macOS 14+ (Sonoma or newer), Apple Silicon recommended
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

**Build lokal di macOS 15 atau 26:** bottle Homebrew (`libssh2`, `curl`, dan dependensinya) dibangun untuk versi macOS mesin, sehingga gerbang minos (`scripts/check_minos.sh`) akan menolak build lokal. Untuk build lokal saja:

```bash
ALLOW_HIGHER_MINOS=1 ./scripts/bundle.sh
```

Override ini mengubah kegagalan minos menjadi peringatan. Arsitektur non-arm64 tetap gagal. Override ditolak bila `CI=true`, dan tidak dipakai workflow rilis. App hasil build seperti ini **tidak memenuhi syarat macOS 14** dan tidak boleh dibagikan sebagai rilis.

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

# Security Policy

## Supported Versions

| Version | Supported |
| :--- | :---: |
| `2.x` | Yes |
| `< 2.0` | No |

## Reporting a Vulnerability

If you discover a security vulnerability in NiscalaSCP, **please do not open a public issue**.

Instead, use GitHub's private vulnerability reporting (**Security → Advisories → Report a vulnerability**) on the repository:
https://github.com/afifulh/NiscalaSCP/security/advisories/new

Include as much detail as possible:
- Affected version and macOS version
- Steps to reproduce or proof of concept
- Potential impact

We will acknowledge your report and work on a fix promptly.

## Security Design Overview

- **Credential Storage**: Saved passwords are stored in an encrypted local vault (`AES-256-GCM`, file mode `0600`) or fetched dynamically at connect time (RAM-only) from external password managers (Bitwarden/Vaultwarden, 1Password, KeePassXC, macOS Keychain, Unix `pass`, or custom CLI).
- **Termius Direct Import**: Opt-in only; reads a temporary read-only copy of the local Termius database after explicit user consent via the macOS Keychain prompt. Private keys are never written to disk.
- **Host Key Verification**: SFTP/SCP/SSH sessions verify server fingerprints against `known_hosts` (SHA-256).
- **Built-in Servers**: The TFTP server enforces path-traversal protection; the Syslog receiver sanitizes ANSI escape sequences before display; Network Diagnostics validates inputs with strict allowlists.
- **SSH Keys**: Generated keys use `ed25519` or `RSA-4096` with `0600` permissions.
- **Updates**: In-app updates from GitHub Releases verify SHA-256 checksums before installation.

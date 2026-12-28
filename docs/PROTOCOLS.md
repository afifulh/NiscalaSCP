# Supported Protocols Reference

NiscalaSCP implements a unified `RemoteFileSystem` actor abstraction supporting 7 protocols:

| Protocol | Transport / Backend | Default Port | Auth Modes | Capabilities |
| :--- | :--- | :---: | :--- | :--- |
| **SFTP** | `libssh2` (bundled) | `22` | Password, Private Key (+ Passphrase), SSH Agent, Jump Host (`ProxyJump`), Port Forwarding (`-L`/`-R`) | List, Upload, Download, Byte-Resume, Mkdir, Rename, Delete, `chmod`, `chown`, Remote Archive, `du -sh`, Keep-Alive, SHA-256 `known_hosts` |
| **SCP** | `libssh2` (bundled) | `22` | Password, Private Key (+ Passphrase), SSH Agent, Jump Host (`ProxyJump`), Port Forwarding (`-L`/`-R`) | List (graceful fallback on switches), Direct SCP GET bar, Upload, Download, Mkdir, Rename, Delete, `chmod`, `chown`, Remote Archive, `du -sh`, Legacy SSH algorithms |
| **SSH Terminal** | Native PTY (`/usr/bin/ssh`) | `22` | Password, Private Key (+ Passphrase), SSH Agent, Jump Host (`ProxyJump`), Port Forwarding (`-L`/`-R`) | Full-window always-dark interactive SSH client, Network Device / Switch Mode (`^H` Backspace, no `exec`), Legacy SSH algorithms, Snippets, Font Zoom |
| **FTP / FTPS** | `libcurl` (bundled) | `21` / `990` | Password, Anonymous, Plain / Explicit TLS / Implicit TLS | List (`MLSD` + `LIST`), Upload, Download, Byte-Resume, Mkdir, Rename, Delete, `SITE CHMOD`, `SITE CHOWN` |
| **WebDAV** | Native `URLSession` + `XMLParser` | `443` / `80` | Basic Auth (HTTP / HTTPS) | `PROPFIND`, `PUT`, `GET`, `MKCOL`, `MOVE`, `DELETE` |
| **Amazon S3** | Native `URLSession` + `CryptoKit` SigV4 | `443` | Access Key ID + Secret Access Key | `ListObjectsV2`, `PutObject`, `GetObject`, `CopyObject` + `DeleteObject`, **Pre-signed GET URLs** (1h / 24h / 7d) |
| **TFTP** | Pure Swift BSD UDP (`RFC 1350` + `RFC 2348`) | `69` | None (UDP) | `RRQ` (GET by filename), `WRQ` (PUT via Drag & Drop), `OACK` (`blksize`/`tsize`) |

## Network Devices & Switches (HPE/Aruba, Cisco, MikroTik, FortiGate)

- Choose **`SSH Terminal`** for CLI-only management in a full-window terminal, or **`SCP`** + **Network Device / Switch Mode** for transferring firmware/configs via the **Direct SCP GET Bar** (e.g. `/cfg/running-config`, `/os/primary`) without requiring POSIX `pwd`/`ls -la`.
- Enable **Allow Legacy SSH Algorithms** if connecting to older switches/routers requiring `ssh-rsa` or `diffie-hellman-group14-sha1` / `group1-sha1`.

## S3-Compatible Providers (Cloudflare R2, MinIO, Spaces)

When configuring an **Amazon S3** session for a non-AWS provider:
- **Cloudflare R2**: Set **Region** to `auto` and **Custom Endpoint** to `https://<account-id>.r2.cloudflarestorage.com`.
- **MinIO (local/self-hosted)**: Set **Region** to `us-east-1` and **Custom Endpoint** to `http://127.0.0.1:9000`.
- **DigitalOcean Spaces**: Set **Region** to your datacenter (e.g. `sgp1`) and **Custom Endpoint** to `https://sgp1.digitaloceanspaces.com`.

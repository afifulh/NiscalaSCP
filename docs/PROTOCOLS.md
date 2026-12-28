# Supported Protocols Reference

NiscalaSCP implements a unified `RemoteFileSystem` actor abstraction supporting 6 transfer protocols:

| Protocol | Transport / Backend | Default Port | Auth Modes | Capabilities |
| :--- | :--- | :---: | :--- | :--- |
| **SFTP** | `libssh2` (bundled) | `22` | Password, Private Key (+ Passphrase), SSH Agent | List, Upload, Download, Byte-Resume, Mkdir, Rename, Delete, `chmod`, `chown`, Keep-Alive, SHA-256 `known_hosts` |
| **SCP** | `libssh2` (bundled) | `22` | Password, Private Key (+ Passphrase), SSH Agent | List, Upload, Download, Mkdir, Rename, Delete, `chmod`, `chown`, Keep-Alive, SHA-256 `known_hosts` |
| **FTP / FTPS** | `libcurl` (bundled) | `21` / `990` | Password, Anonymous, Plain / Explicit TLS / Implicit TLS | List (`MLSD` + `LIST`), Upload, Download, Byte-Resume, Mkdir, Rename, Delete, `SITE CHMOD`, `SITE CHOWN` |
| **WebDAV** | Native `URLSession` + `XMLParser` | `443` / `80` | Basic Auth (HTTP / HTTPS) | `PROPFIND`, `PUT`, `GET`, `MKCOL`, `MOVE`, `DELETE` |
| **Amazon S3** | Native `URLSession` + `CryptoKit` SigV4 | `443` | Access Key ID + Secret Access Key | `ListObjectsV2`, `PutObject`, `GetObject`, `CopyObject` + `DeleteObject` (works with AWS S3, Cloudflare R2, MinIO, DigitalOcean Spaces) |
| **TFTP** | Pure Swift BSD UDP (`RFC 1350` + `RFC 2348`) | `69` | None (UDP) | `RRQ` (GET by filename), `WRQ` (PUT via Drag & Drop), `OACK` (`blksize`/`tsize`) |

## S3-Compatible Providers (Cloudflare R2, MinIO, Spaces)

When configuring an **Amazon S3** session for a non-AWS provider:
- **Cloudflare R2**: Set **Region** to `auto` and **Custom Endpoint** to `https://<account-id>.r2.cloudflarestorage.com`.
- **MinIO (local/self-hosted)**: Set **Region** to `us-east-1` and **Custom Endpoint** to `http://127.0.0.1:9000`.
- **DigitalOcean Spaces**: Set **Region** to your datacenter (e.g. `sgp1`) and **Custom Endpoint** to `https://sgp1.digitaloceanspaces.com`.

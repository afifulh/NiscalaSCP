# TFTP Client & Built-in TFTP Server Guide

NiscalaSCP includes both a **TFTP Client** and a **Tftpd64-style Built-in TFTP Server** written in pure Swift UDP (RFC 1350 + RFC 2347/2348/2349 `OACK` `blksize`/`tsize`).

![Built-in TFTP Server](screenshots/tftp-server.png)

## Built-in TFTP Server (Serving Firmware / Receiving Config Backups)

1. Click the **TFTP Server** antenna icon in the toolbar (or **Transfer → Built-in TFTP Server…**).
2. Copy your Mac's active **LAN IPv4 address** from the top bar (1-click copy).
3. Choose the **Root Folder** containing your firmware images or where config backups should be saved.
4. Choose the **UDP Port**:
   - Default **`6969`** works immediately without root privileges on macOS.
   - Standard **`69`** requires privileged launch on macOS (`sudo`).
5. Leave **Allow Uploads (WRQ / Write)** unchecked for Read-Only firmware serving, or enable it when backing up router/switch configs.
6. Click **Start Server** and watch incoming `GET` / `PUT` transfers in the **Live Transfer Log**.

### Security
- All requested paths are canonicalized against `Root Folder`. Any path traversal attempt (such as `../etc/passwd`) is immediately rejected with TFTP `ERROR 2: Access violation`.

## TFTP Client

1. Open **New Connection (`⌘N`)**, select protocol **TFTP**, and enter the server IP and port (default `69`).
2. Because TFTP has no directory listing command:
   - Use the **TFTP GET** bar at the top of the Remote pane to download a file by its remote filename (e.g. `running-config` or `firmware.bin`).
   - **Drag & Drop** any file from the Local pane or Finder into the Remote pane to **PUT (upload)** it to the TFTP server.

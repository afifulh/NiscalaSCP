import Darwin
import Foundation
import MacSCPCore

struct TestFailure: Error {
    let message: String
}

func assertEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ label: String = "", line: Int = #line) throws {
    if lhs != rhs {
        throw TestFailure(message: "Line \(line) \(label): expected \(rhs), got \(lhs)")
    }
}

func assertTrue(_ cond: Bool, _ label: String = "", line: Int = #line) throws {
    if !cond {
        throw TestFailure(message: "Line \(line) \(label): expected true")
    }
}

func runTest(_ name: String, _ body: () throws -> Void) -> Bool {
    do {
        try body()
        print("  [PASS] \(name)")
        return true
    } catch let err as TestFailure {
        print("  [FAIL] \(name): \(err.message)")
        return false
    } catch {
        print("  [FAIL] \(name): \(error)")
        return false
    }
}

print("Running MacSCPCore Automated Test Suite...")
var passed = 0
var failed = 0

@MainActor
func record(_ ok: Bool) {
    if ok { passed += 1 } else { failed += 1 }
}

record(runTest("PathUtilities normalize/join/parent/shellQuote") {
    try assertEqual(PathUtilities.normalizeRemotePath(""), "/")
    try assertEqual(PathUtilities.normalizeRemotePath("///var/www/../log/./nginx/"), "/var/log/nginx")
    try assertEqual(PathUtilities.joinRemotePath("/", "file.txt"), "/file.txt")
    try assertEqual(PathUtilities.joinRemotePath("/var/www", "index.html"), "/var/www/index.html")
    try assertEqual(PathUtilities.parentRemotePath("/var/www/index.html"), "/var/www")
    try assertEqual(PathUtilities.parentRemotePath("/"), "/")
    try assertEqual(
        PathUtilities.posixShellQuote("/tmp/my 'quoted' file; rm -rf /"),
        "'/tmp/my '\\''quoted'\\'' file; rm -rf /'"
    )
})

record(runTest("FTPListParser MLSD") {
    let sample = """
    type=cdir;modify=20260101120000; .
    type=pdir;modify=20260101120000; ..
    type=dir;modify=20260310153045;unix.mode=0755; backups
    type=file;size=2048;modify=20260311091500;unix.mode=0644;unix.owner=deploy; report final.pdf
    """
    let entries = FTPListParser.parseMLSD(output: sample, basePath: "/srv")
    try assertEqual(entries.count, 2)
    try assertEqual(entries[0].name, "backups")
    try assertTrue(entries[0].isDirectory)
    try assertEqual(entries[0].permissions, 0o755)
    try assertEqual(entries[1].name, "report final.pdf")
    try assertEqual(entries[1].size, 2048)
    try assertEqual(entries[1].owner, "deploy")
})

record(runTest("SCPListingParser UNIX ls -la") {
    let sample = """
    total 24
    drwxr-xr-x 2 root root 4096 Jan 15 10:20 .
    drwxr-xr-x 5 root root 4096 Jan 15 10:20 ..
    drwxr-x--- 3 app  www  4096 Feb 20 08:15 uploads
    -rw-r--r-- 1 app  www  12345 Mar 01 2025 my config.yaml
    lrwxrwxrwx 1 app  www    14 Mar 02 12:00 current -> /var/www/v2
    """
    let entries = SCPListingParser.parse(output: sample, basePath: "/var/www")
    try assertEqual(entries.count, 3)
    try assertEqual(entries[0].name, "uploads")
    try assertTrue(entries[0].isDirectory)
    try assertEqual(entries[0].permissions, 0o750)
    try assertEqual(entries[1].name, "my config.yaml")
    try assertEqual(entries[1].size, 12345)
    try assertEqual(entries[2].name, "current")
    try assertTrue(entries[2].isSymlink)
})

record(runTest("WebDAVXMLParser PROPFIND multistatus") {
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <D:multistatus xmlns:D="DAV:">
      <D:response>
        <D:href>/dav/docs/</D:href>
        <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/docs/notes.md</D:href>
        <D:propstat>
          <D:prop>
            <D:displayname>notes.md</D:displayname>
            <D:getcontentlength>512</D:getcontentlength>
            <D:getlastmodified>Mon, 12 Jan 2026 10:00:00 GMT</D:getlastmodified>
            <D:resourcetype/>
          </D:prop>
        </D:propstat>
      </D:response>
      <D:response>
        <D:href>/dav/docs/archive/</D:href>
        <D:propstat>
          <D:prop>
            <D:displayname>archive</D:displayname>
            <D:resourcetype><D:collection/></D:resourcetype>
          </D:prop>
        </D:propstat>
      </D:response>
    </D:multistatus>
    """
    let entries = WebDAVXMLParser.parse(data: Data(xml.utf8), requestedPath: "/docs", basePathPrefix: "/dav")
    try assertEqual(entries.count, 2)
    try assertEqual(entries[0].name, "notes.md")
    try assertEqual(entries[0].path, "/docs/notes.md")
    try assertEqual(entries[0].size, 512)
    try assertEqual(entries[1].name, "archive")
    try assertTrue(entries[1].isDirectory)
})

record(runTest("S3XMLParser ListObjectsV2") {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
      <Name>my-bucket</Name>
      <Prefix>assets/</Prefix>
      <Contents><Key>assets/</Key><Size>0</Size></Contents>
      <Contents>
        <Key>assets/logo.png</Key>
        <LastModified>2026-04-01T12:34:56.000Z</LastModified>
        <Size>4096</Size>
      </Contents>
      <CommonPrefixes><Prefix>assets/images/</Prefix></CommonPrefixes>
    </ListBucketResult>
    """
    let entries = S3XMLParser.parseListObjectsV2(data: Data(xml.utf8), currentPrefix: "assets/")
    try assertEqual(entries.count, 2)
    try assertEqual(entries[0].name, "logo.png")
    try assertEqual(entries[0].size, 4096)
    try assertEqual(entries[1].name, "images")
    try assertTrue(entries[1].isDirectory)
})

record(runTest("AWSSigV4Signer headers & Authorization") {
    let signer = AWSSigV4Signer(
        accessKeyId: "AKIAIOSFODNN7EXAMPLE",
        secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
        region: "us-east-1",
        service: "s3"
    )
    var req = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!)
    req.httpMethod = "GET"
    let fixedDate = ISO8601DateFormatter().date(from: "2013-05-24T00:00:00Z")!
    let signed = signer.sign(request: req, date: fixedDate)

    try assertEqual(signed.value(forHTTPHeaderField: "x-amz-date"), "20130524T000000Z")
    try assertEqual(
        signed.value(forHTTPHeaderField: "x-amz-content-sha256"),
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    )
    let auth = signed.value(forHTTPHeaderField: "Authorization") ?? ""
    try assertTrue(auth.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request"))
    try assertTrue(auth.contains("SignedHeaders=host;x-amz-content-sha256;x-amz-date"))
})

record(runTest("ProfileStore CRUD persistence") {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacSCPTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = ProfileStore(fileURL: tempDir.appendingPathComponent("profiles.json"))
    try assertTrue(try store.loadProfiles().isEmpty)

    let p1 = ConnectionProfile(
        name: "Prod SFTP",
        protocolType: .sftp,
        host: "10.0.0.10",
        port: 22,
        username: "deploy",
        authMethod: .privateKey(path: "~/.ssh/id_ed25519")
    )
    let afterAdd = try store.upsert(p1)
    try assertEqual(afterAdd.count, 1)

    var updated = p1
    updated.port = 2222
    let afterUpdate = try store.upsert(updated)
    try assertEqual(afterUpdate[0].port, 2222)

    let afterDelete = try store.delete(id: p1.id)
    try assertTrue(afterDelete.isEmpty)
})

record(runTest("ClientFactory instantiates all 6 protocol types") {
    for proto in ProtocolType.allCases {
        let profile = ConnectionProfile(protocolType: proto, host: "example.com")
        let client = ClientFactory.makeClient(profile: profile, credentials: ConnectionCredentials())
        if proto == .sftp || proto == .scp || proto == .ftp || proto == .ftps {
            try assertTrue(client.capabilities.contains(.chmod), "Expected chmod for \(proto)")
        } else {
            try assertTrue(!client.capabilities.contains(.chmod), "Expected no chmod for \(proto)")
        }
    }
})

record(runTest("SSHConfigImporter parses hosts and skips wildcards") {
    let config = """
    # Global defaults
    Host *
        ServerAliveInterval 60

    Host prod-web
        HostName 203.0.113.10
        User deploy
        Port 2222
        IdentityFile ~/.ssh/id_prod

    Host staging
        HostName staging.example.com
        User ubuntu
    """
    let parsed = SSHConfigImporter.parse(contents: config)
    try assertEqual(parsed.count, 2)
    try assertEqual(parsed[0].name, "prod-web")
    try assertEqual(parsed[0].host, "203.0.113.10")
    try assertEqual(parsed[0].port, 2222)
    try assertEqual(parsed[0].username, "deploy")
    try assertEqual(parsed[0].authMethod, .privateKey(path: "~/.ssh/id_prod"))

    try assertEqual(parsed[1].name, "staging")
    try assertEqual(parsed[1].host, "staging.example.com")
    try assertEqual(parsed[1].port, 22)
    try assertEqual(parsed[1].authMethod, .sshAgent)
})

record(runTest("FileEntry sorting by name, size, modified, and created") {
    let t1 = Date(timeIntervalSince1970: 1_700_000_000)
    let t2 = Date(timeIntervalSince1970: 1_750_000_000)
    let a = FileEntry(name: "alpha.txt", path: "/alpha.txt", isDirectory: false, size: 500, modifiedDate: t2, createdDate: t1)
    let b = FileEntry(name: "beta.txt", path: "/beta.txt", isDirectory: false, size: 100, modifiedDate: t1, createdDate: t2)

    let bySize = [a, b].sorted(using: KeyPathComparator(\FileEntry.size, order: .forward))
    try assertEqual(bySize.map(\.name), ["beta.txt", "alpha.txt"])

    let byModified = [a, b].sorted(using: KeyPathComparator(\FileEntry.sortModifiedTimestamp, order: .reverse))
    try assertEqual(byModified.map(\.name), ["alpha.txt", "beta.txt"])

    let byCreated = [a, b].sorted(using: KeyPathComparator(\FileEntry.sortCreatedTimestamp, order: .reverse))
    try assertEqual(byCreated.map(\.name), ["beta.txt", "alpha.txt"])
})

record(runTest("ConnectionProfile host group & backward-compatible JSON decode") {
    let legacyJSON = """
    {"id":"11111111-1111-1111-1111-111111111111","name":"Old Server","protocolType":"sftp","host":"10.0.0.1","port":22,"username":"root","authMethod":{"password":{}},"initialRemotePath":"/","initialLocalPath":"/tmp","ftpTLSMode":"explicit","useHTTPS":true,"allowInsecureCerts":false}
    """
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: Data(legacyJSON.utf8))
    try assertEqual(decoded.name, "Old Server")
    try assertEqual(decoded.group, "")
    try assertEqual(decoded.normalizedGroup, "Ungrouped")

    let grouped = ConnectionProfile(name: "API", group: "Production", protocolType: .sftp, host: "api.example.com")
    try assertEqual(grouped.normalizedGroup, "Production")
})

record(runTest("EncryptedVaultStore AES-256-GCM CRUD & 0600 permissions") {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("NiscalaVaultTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let vault = EncryptedVaultStore(directoryURL: tempDir)
    let id = UUID()
    try assertEqual(vault.loadSecret(for: id), nil)
    try vault.saveSecret("s3cr3t-p@ssw0rd!", for: id)
    try assertEqual(vault.loadSecret(for: id), "s3cr3t-p@ssw0rd!")

    let attrs = try FileManager.default.attributesOfItem(atPath: tempDir.appendingPathComponent("vault.enc").path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.uint16Value
    try assertEqual(perms, 0o600)

    vault.deleteSecret(for: id)
    try assertEqual(vault.loadSecret(for: id), nil)
})

record(runTest("SemVer parsing & version comparison") {
    let v100 = SemVer(string: "v1.0.0")!
    let v101 = SemVer(string: "1.0.1")!
    let v110 = SemVer(string: "v1.1.0-beta.1")!
    let v200 = SemVer(string: "2.0.0")!
    try assertTrue(v100 < v101)
    try assertTrue(v101 < v110)
    try assertTrue(v110 < v200)
    try assertEqual(v110.description, "1.1.0")
})

record(runTest("SSHKnownHostsManager unknown, matched, and mismatched") {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("NiscalaKnownHosts-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let mgr = SSHKnownHostsManager(fileURL: tempDir.appendingPathComponent("known_hosts.json"))
    let info1 = SSHHostKeyInfo(host: "10.0.0.5", port: 2222, keyType: "ssh-ed25519", sha256Fingerprint: "SHA256:aaa")
    let info2 = SSHHostKeyInfo(host: "10.0.0.5", port: 2222, keyType: "ssh-ed25519", sha256Fingerprint: "SHA256:bbb")

    try assertEqual(mgr.verify(info: info1), .unknown(info1))
    try mgr.trust(info: info1)
    try assertEqual(mgr.verify(info: info1), .matched)
    try assertEqual(mgr.verify(info: info2), .mismatched(expected: "SHA256:aaa", actual: info2))
})

record(runTest("ConflictNaming autoRename") {
    let existing: Set<String> = ["report.pdf", "report (1).pdf", "notes"]
    try assertEqual(ConflictNaming.autoRename("report.pdf", existingNames: existing), "report (2).pdf")
    try assertEqual(ConflictNaming.autoRename("notes", existingNames: existing), "notes (1)")
    try assertEqual(ConflictNaming.autoRename("fresh.txt", existingNames: existing), "fresh.txt")
})

record(runTest("DirectorySyncPlanner 1-way & bidirectional diff") {
    let tOld = Date(timeIntervalSince1970: 1_700_000_000)
    let tNew = Date(timeIntervalSince1970: 1_700_005_000)
    let local = [
        FileEntry(name: "only-local.txt", path: "/l/only-local.txt", isDirectory: false, size: 10, modifiedDate: tNew),
        FileEntry(name: "shared.txt", path: "/l/shared.txt", isDirectory: false, size: 20, modifiedDate: tNew)
    ]
    let remote = [
        FileEntry(name: "only-remote.txt", path: "/r/only-remote.txt", isDirectory: false, size: 15, modifiedDate: tNew),
        FileEntry(name: "shared.txt", path: "/r/shared.txt", isDirectory: false, size: 18, modifiedDate: tOld)
    ]

    let oneWay = DirectorySyncPlanner.plan(
        localDir: "/l", localEntries: local,
        remoteDir: "/r", remoteEntries: remote,
        direction: .localToRemote, deleteExtraneous: true
    )
    try assertEqual(oneWay.count, 3)
    try assertTrue(oneWay.contains { $0.fileName == "only-local.txt" && $0.operation == .upload })
    try assertTrue(oneWay.contains { $0.fileName == "shared.txt" && $0.operation == .upload })
    try assertTrue(oneWay.contains { $0.fileName == "only-remote.txt" && $0.operation == .deleteRemote })

    let bi = DirectorySyncPlanner.plan(
        localDir: "/l", localEntries: local,
        remoteDir: "/r", remoteEntries: remote,
        direction: .bidirectional, deleteExtraneous: false
    )
    try assertEqual(bi.count, 3)
    try assertTrue(bi.contains { $0.fileName == "only-remote.txt" && $0.operation == .download })
})

record(runTest("TFTPPacket RFC 1350 & OACK encode/decode round-trip") {
    let packets: [TFTPPacket] = [
        .rrq(filename: "firmware.bin", mode: "octet", options: ["blksize": "1468", "tsize": "0"]),
        .wrq(filename: "backup.cfg", mode: "octet", options: ["blksize": "1024", "tsize": "4096"]),
        .data(block: 42, payload: Data("Hello TFTP".utf8)),
        .ack(block: 42),
        .error(code: 2, message: "Access violation"),
        .oack(options: ["blksize": "1468", "tsize": "12345"])
    ]
    for pkt in packets {
        let decoded = TFTPPacket.decode(pkt.encode())
        try assertEqual(decoded, pkt)
    }
})

record(runTest("TFTPServer blocks path traversal outside rootDirectory") {
    let root = URL(fileURLWithPath: "/tmp/tftp-root", isDirectory: true)
    try assertEqual(TFTPServer.resolveSafePath(filename: "../etc/passwd", rootDirectory: root), nil)
    try assertEqual(TFTPServer.resolveSafePath(filename: "sub/../../secret", rootDirectory: root), nil)
    let valid = TFTPServer.resolveSafePath(filename: "images/router.bin", rootDirectory: root)
    try assertEqual(valid?.path, "/tmp/tftp-root/images/router.bin")
})

record(runTest("TFTPClient <-> TFTPServer end-to-end 32KB PUT & GET loopback") {
    let rootDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("NiscalaTFTPServer-\(UUID().uuidString)", isDirectory: true)
    let clientDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("NiscalaTFTPClient-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: clientDir, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: rootDir)
        try? FileManager.default.removeItem(at: clientDir)
    }

    let server = TFTPServer()
    try server.start(config: TFTPServerConfig(rootDirectory: rootDir, port: 0, allowWrite: true, maxBlockSize: 1468)) { _ in }
    defer { server.stop() }
    let port = Int(server.boundPort)
    try assertTrue(port > 0, "Expected ephemeral UDP port")

    // Create 32 KB pseudo-random payload (spans > 22 blocks at 1468B)
    let payloadBytes = (0..<32768).map { UInt8(($0 * 31 + 17) & 0xFF) }
    let payload = Data(payloadBytes)
    let uploadSrc = clientDir.appendingPathComponent("firmware.bin")
    let downloadDst = clientDir.appendingPathComponent("firmware-downloaded.bin")
    try payload.write(to: uploadSrc)

    let profile = ConnectionProfile(protocolType: .tftp, host: "127.0.0.1", port: port)
    let client = TFTPClient(profile: profile)

    final class Box: @unchecked Sendable { var error: Error? }
    let box = Box()
    let sem = DispatchSemaphore(value: 0)
    Task.detached {
        do {
            try await client.connect()
            try await client.upload(localURL: uploadSrc, remotePath: "/firmware.bin") { _ in }
            try await client.download(remotePath: "/firmware.bin", localURL: downloadDst) { _ in }
            await client.disconnect()
        } catch {
            box.error = error
        }
        sem.signal()
    }
    let waitResult = sem.wait(timeout: .now() + 10)
    try assertTrue(waitResult == .success, "TFTP loopback test timed out")
    if let err = box.error { throw err }

    let onServer = try Data(contentsOf: rootDir.appendingPathComponent("firmware.bin"))
    let downloaded = try Data(contentsOf: downloadDst)
    try assertEqual(onServer, payload, "Server file matches uploaded bytes")
    try assertEqual(downloaded, payload, "Downloaded file matches original bytes")
})

record(runTest("TransferProgress speed and ETA formatting") {
    let prog = TransferProgress(bytesTransferred: 5_000_000, totalBytes: 15_000_000, bytesPerSecond: 1_000_000)
    try assertTrue(!prog.formattedSpeed.isEmpty)
    try assertEqual(prog.formattedETA, "00:10")
})

record(runTest("ConnectionProfile favoriteRemotePaths backward compatibility") {
    let p = ConnectionProfile(name: "Web", protocolType: .sftp, host: "web.local", favoriteRemotePaths: ["/var/www", "/etc/nginx"])
    let data = try JSONEncoder().encode(p)
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: data)
    try assertEqual(decoded.favoriteRemotePaths, ["/var/www", "/etc/nginx"])
})

record(runTest("VT100ScreenBuffer 2D cursor positioning & clear") {
    var buf = VT100ScreenBuffer(rows: 5, cols: 20)
    buf.applyCSI(command: "H", params: [2, 4]) // row 1, col 3 (0-based)
    for ch in "HELLO" { buf.putCharacter(ch) }
    try assertEqual(buf.cursorRow, 1)
    try assertEqual(buf.cursorCol, 8)
    let lines = buf.renderPlainText().split(separator: "\n").map(String.init)
    try assertTrue(lines[1].contains("   HELLO"))
    buf.applyCSI(command: "J", params: [2])
    try assertEqual(buf.cursorRow, 0)
    try assertEqual(buf.cursorCol, 0)
})

record(runTest("TermiusAndCSVImporter parses Termius CSV & JSON") {
    let csv = """
    Label,Groups,Hostname,Port,Username,Protocol
    "Prod Web, EU",Production,10.0.1.10,2222,deploy,sftp
    DB Primary,Database,10.0.2.20,22,postgres,scp
    """
    let csvItems = TermiusAndCSVImporter.parseCSV(contents: csv)
    try assertEqual(csvItems.count, 2)
    try assertEqual(csvItems[0].source, .termius)
    try assertEqual(csvItems[0].profile.name, "Prod Web, EU")
    try assertEqual(csvItems[0].profile.group, "Production")
    try assertEqual(csvItems[0].profile.port, 2222)
    try assertEqual(csvItems[1].profile.protocolType, .scp)

    let termiusJSON = """
    {
      "groups": [{"id": "g1", "label": "Homelab"}],
      "hosts": [{"label": "pve-01", "address": "192.168.1.10", "port": 22, "username": "root", "group_id": "g1"}]
    }
    """
    let jsonItems = try TermiusAndCSVImporter.parseJSON(data: Data(termiusJSON.utf8))
    try assertEqual(jsonItems.count, 1)
    try assertEqual(jsonItems[0].profile.name, "pve-01")
    try assertEqual(jsonItems[0].profile.group, "Homelab")
    try assertEqual(jsonItems[0].profile.host, "192.168.1.10")
})

record(runTest("TermiusAndCSVImporter handles CRLF, BOM, Hostname/IP & telnet rows") {
    let csv = "\u{FEFF}Label,Groups,Hostname/IP,Protocol,Port\r\nweb,Prod,10.0.0.1,ssh,22\r\nswitch,Net,10.0.0.2,telnet,23\r\ndb,Prod,10.0.0.3,ssh,2222\r\n"
    let items = TermiusAndCSVImporter.parseCSV(contents: csv)
    try assertEqual(items.map(\.profile.name), ["web", "db"])
    try assertEqual(items.map(\.profile.host), ["10.0.0.1", "10.0.0.3"])
    try assertEqual(items.map(\.profile.port), [22, 2222])
    try assertEqual(items[0].source, .termius)
})

record(runTest("SSHConfigImporter keeps each host in its own # Group") {
    let config = """
    # Group: A
    Host a
        HostName 10.0.0.1

    # Group: B
    Host b
        HostName 10.0.0.2
    """
    let parsed = SSHConfigImporter.parse(contents: config)
    try assertEqual(parsed.map(\.name), ["a", "b"])
    try assertEqual(parsed.map(\.group), ["A", "B"])
})

/// Encrypted by libsodium with key 00 01 … 1f, so these also check our cipher against another implementation.
let termiusFixtures: [String: String] = [
    "Web Prod": "BAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQFeOo2gzbBhEnbvod/eeomhzsxisOCyH3U=",
    "10.0.0.5": "BAECAgICAgICAgICAgICAgICAgICAgICAgKOi8ZGua+C5Zr1TT5nROTNpjcyEH3qf4U=",
    "deploy": "BAEDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwOlN3Gz9QTgFJ1sSfB7nmf58HBkCabh",
    "s3cret-pass": "BAEEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBARfA0c+/wtCzlaxmvuhLylqW5gjUcZWRb+/kBI=",
    "DB Local": "BAEFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUDilnZqqr6QPrpD4KRFatluKx54ARNgF4=",
    "3232235777": "BAEGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgZsd8QOIL4POOxrQ+0Zd6x/mkudkKunAundcA==",
    "Production": "BAEHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwd/yYAjrdXiVgDC6P4wL9PhRKeALr0EZFCPLQ==",
    "EU": "BAEICAgICAgICAgICAgICAgICAgICAgICAiQ2+Qkx5ZNpSvF60WE8dOQpHU=",
    "ssh-ed25519 AAAATESTKEY user@mac": "BAEJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQlNUiJfevy/DqVN2aGweX2BMkYEFbYRWOJPfKjk4xbajmm+nkj4zI8l2sbrw/F9AHM=",
    "key-phrase": "BAEKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgodTaFhDhcKLyZA4e3WCkNJyVHvgzxlKOOUcA==",
    "long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-long-label-": "BAELCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwvmXVKdXK3Jaz9GzOvGUqhLyvvcMNDy+UMhi4QmMAIfYcqIKXtWwqUuaA2dgvAULuPAp8xr6Zk7q9iRwkPbV81MCNmQS0vSEDGnH7RVBUHqEj2teJaZvXYXNXRgw0jqayflS+S4DpH+NhMQ3eJZxbSdC0gGvrj8CsQd+6hHZZToMwqbMcEhbg/zItXInuSjBkjUTebSa1u1zYqwDhDcCrCsP7BcKRgOZBW1dLZSZG/LABYpqlyaWZ/ohM/YFSdcYOdqLBCqRfd8aJJ1aGpAg6YKbVUTk39Ozn2pYo1HjgAlWI3neg9R4TvNJN7wXQ==",
]

/// Writes a minimal Chromium IndexedDB folder: one LevelDB log holding V8-encoded records.
func writeTermiusDatabase(_ tables: [(name: String, rows: [[(String, Any?)]])], deletedHostRow: Int? = nil) throws -> URL {
    func varint(_ value: Int) -> [UInt8] {
        var value = value, out: [UInt8] = []
        while value > 127 { out.append(UInt8(value & 127 | 128)); value >>= 7 }
        return out + [UInt8(value)]
    }
    func utf16(_ text: String) -> [UInt8] { text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] } }
    func encode(_ value: Any?, wide: Bool = false) -> [UInt8] {
        switch value {
        case let text as String where wide:
            let bytes = text.utf16.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }
            return [0x63] + varint(bytes.count) + bytes
        case let text as String: return [0x22] + varint(text.utf8.count) + Array(text.utf8)
        case let number as Int: return [0x49] + varint(number * 2)
        case let object as [(String, Any?)]:
            // "label" uses a 16-bit name, as seen in real data.
            return [0x6f] + object.flatMap { encode($0.0, wide: $0.0 == "label") + encode($0.1) } + [0x7b] + varint(object.count)
        default: return [0x30]
        }
    }
    var operations: [UInt8] = []
    var count = 0
    func put(_ key: [UInt8], _ value: [UInt8]) {
        operations += [1] + varint(key.count) + key + varint(value.count) + value
        count += 1
    }
    // Like Chromium, keep `local_id` only in the primary key: type 3 plus a little-endian double.
    func recordKey(_ database: UInt8, _ row: Int, _ fields: [(String, Any?)]) -> [UInt8] {
        let number = fields.first { $0.0 == "local_id" }?.1 as? Int ?? 1000 + row
        let bits = Double(number).bitPattern
        return [0, database, 1, 1, 3] + (0..<8).map { UInt8(truncatingIfNeeded: bits >> (8 * UInt64($0))) }
    }
    for (index, table) in tables.enumerated() {
        let id = UInt8(index + 1)
        put([0, 0, 0, 0, 201] + varint(6) + utf16("file__") + varint(table.name.count) + utf16(table.name), [id])
        for (row, fields) in table.rows.enumerated() {
            put(recordKey(id, row, fields), [1, 0xff, 0x14, 0xff, 0x0f] + encode(fields.filter { $0.0 != "local_id" }))
        }
        if table.name == "hosts", let deletedHostRow {
            let key = recordKey(id, deletedHostRow, table.rows[deletedHostRow])
            operations += [0] + varint(key.count) + key
            count += 1
        }
    }
    let batch = [1, 0, 0, 0, 0, 0, 0, 0, UInt8(count), 0, 0, 0] + operations
    let log = [0, 0, 0, 0, UInt8(batch.count & 255), UInt8(batch.count >> 8), 1] + batch
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("termius-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(log).write(to: folder.appendingPathComponent("000001.log"))
    return folder
}

func termiusTestDatabase() throws -> URL {
    func enc(_ text: String) -> String { termiusFixtures[text]! }
    func link(_ id: Int?, _ local: Int?) -> [(String, Any?)] { [("id", id), ("local_id", local)] }
    let long = termiusFixtures.keys.first { $0.hasPrefix("long-label-") }!
    return try writeTermiusDatabase([
        ("hosts", [
            [("id", 1), ("address", enc("10.0.0.5")), ("label", enc("Web Prod")), ("ssh_config", link(7, nil)), ("group", link(20, nil))],
            [("local_id", 2), ("address", enc("3232235777")), ("label", enc("DB Local")), ("ssh_config", link(nil, 8)), ("group", nil)],
            [("id", 3), ("address", enc("10.0.0.5")), ("label", enc("Web Prod")), ("ssh_config", link(7, nil))],
            [("id", 4), ("address", enc("10.0.0.5")), ("label", enc(long)), ("ssh_config", nil), ("telnet_config", link(1, nil))]
        ]),
        ("groups", [
            [("id", 20), ("label", enc("EU")), ("parent_group", link(21, nil)), ("ssh_config", nil)],
            [("id", 21), ("label", enc("Production")), ("ssh_config", link(9, nil))]
        ]),
        // id 8 and local_id 8 are different records on purpose.
        ("ssh_configs", [
            [("id", 7), ("port", nil)],
            [("local_id", 8), ("port", 2200), ("identity", link(nil, 31))],
            [("id", 8), ("port", 1111)],
            [("id", 9), ("port", 2022)]
        ]),
        ("ssh_config_identities", [[("ssh_config", link(7, nil)), ("identity", link(30, nil))]]),
        ("ssh_identities", [
            [("id", 30), ("username", enc("deploy")), ("password", enc("s3cret-pass"))],
            [("local_id", 31), ("username", enc("deploy")), ("password", nil), ("ssh_key", link(40, nil))]
        ]),
        ("keys", [[("id", 40), ("public_key", enc("ssh-ed25519 AAAATESTKEY user@mac")), ("passphrase", enc("key-phrase"))]])
    ], deletedHostRow: 2)
}

record(runTest("TermiusLocalImporter joins hosts, groups, ports, passwords & skips deleted rows") {
    let folder = try termiusTestDatabase()
    defer { try? FileManager.default.removeItem(at: folder) }
    let result = try TermiusLocalImporter.load(databaseURL: folder, key: Data(0..<32), sshDirectory: folder)
    try assertEqual(result.sessions.map(\.profile.name), ["DB Local", "Web Prod"])
    try assertEqual(result.skipped, 1) // Telnet-only host
    try assertEqual(result.sessions.count(where: \.needsKeyFile), 1)
    let db = result.sessions[0].profile, web = result.sessions[1].profile
    try assertEqual(db.host, "192.168.1.1")
    try assertEqual(db.port, 2200)
    try assertEqual(db.group, "Termius")
    try assertEqual(db.authMethod, .sshAgent)
    try assertEqual(web.host, "10.0.0.5")
    try assertEqual(web.port, 2022) // inherited from the parent group
    try assertEqual(web.username, "deploy")
    try assertEqual(web.group, "Production / EU")
    try assertEqual(web.authMethod, .password)
    try assertEqual(result.sessions[1].secret, "s3cret-pass")
})

record(runTest("TermiusLocalImporter reuses a matching key file in ~/.ssh") {
    let folder = try termiusTestDatabase()
    defer { try? FileManager.default.removeItem(at: folder) }
    let ssh = folder.appendingPathComponent("ssh")
    try FileManager.default.createDirectory(at: ssh, withIntermediateDirectories: true)
    try Data("test".utf8).write(to: ssh.appendingPathComponent("id_test"))
    try Data("ssh-ed25519 AAAATESTKEY other-comment\n".utf8).write(to: ssh.appendingPathComponent("id_test.pub"))
    let result = try TermiusLocalImporter.load(databaseURL: folder, key: Data(0..<32), sshDirectory: ssh)
    try assertEqual(result.sessions.count(where: \.needsKeyFile), 0)
    guard case .privateKey(let path) = result.sessions[0].profile.authMethod else {
        throw MacSCPError.operationFailed(operation: "test", message: "expected a private key")
    }
    try assertEqual(URL(fileURLWithPath: path).lastPathComponent, "id_test")
    try assertEqual(result.sessions[0].secret, "key-phrase")
})

record(runTest("TermiusLocalImporter rejects a wrong key and an unknown format") {
    let folder = try termiusTestDatabase()
    defer { try? FileManager.default.removeItem(at: folder) }
    var failures = 0
    do { _ = try TermiusLocalImporter.load(databaseURL: folder, key: Data(1..<33)) } catch TermiusImportError.unsupportedFormat { failures += 1 }
    try Data([1, 2, 3]).write(to: folder.appendingPathComponent("000002.ldb"))
    do { _ = try TermiusLocalImporter.load(databaseURL: folder, key: Data(0..<32)) } catch TermiusImportError.unsupportedFormat { failures += 1 }
    try assertEqual(failures, 2)
})

record(runTest("WinSCPImporter parses WinSCP.ini groups & protocols") {
    let ini = """
    [Sessions\\Default%20Settings]
    HostName=ignored.local

    [Sessions\\Prod%20Servers/Web01]
    HostName=203.0.113.5
    PortNumber=2200
    UserName=ubuntu
    FSProtocol=5
    RemoteDirectory=%2Fvar%2Fwww

    [Sessions\\LegacyFTP]
    HostName=ftp.example.com
    UserName=ftpuser
    FSProtocol=6
    FTPS=3
    """
    let items = WinSCPImporter.parse(contents: ini)
    try assertEqual(items.count, 2)
    try assertEqual(items[0].profile.group, "Prod Servers")
    try assertEqual(items[0].profile.name, "Web01")
    try assertEqual(items[0].profile.protocolType, .sftp)
    try assertEqual(items[0].profile.port, 2200)
    try assertEqual(items[0].profile.initialRemotePath, "/var/www")
    try assertEqual(items[1].profile.protocolType, .ftp)
    try assertEqual(items[1].profile.ftpTLSMode, .explicit)
})

record(runTest("FileZillaImporter parses nested folders & base64 Pass") {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <FileZilla3>
      <Servers>
        <Folder expanded="1">Production
          <Server>
            <Host>sftp.prod.internal</Host>
            <Port>22</Port>
            <Protocol>1</Protocol>
            <User>deploy</User>
            <Pass encoding="base64">c2VjcmV0MTIz</Pass>
            <Name>Prod SFTP</Name>
            <RemoteDir>1 0 3 var 3 www</RemoteDir>
          </Server>
        </Folder>
      </Servers>
    </FileZilla3>
    """
    let items = FileZillaImporter.parse(data: Data(xml.utf8))
    try assertEqual(items.count, 1)
    try assertEqual(items[0].profile.group, "Production")
    try assertEqual(items[0].profile.protocolType, .sftp)
    try assertEqual(items[0].profile.initialRemotePath, "/var/www")
    try assertEqual(items[0].secret, "secret123")
})

record(runTest("CyberduckImporter parses .duck plist bookmark") {
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Protocol</key><string>sftp</string>
        <key>Nickname</key><string>Duck Server</string>
        <key>Hostname</key><string>duck.example.com</string>
        <key>Port</key><string>2222</string>
        <key>Username</key><string>alice</string>
        <key>Path</key><string>/srv/app</string>
        <key>Labels</key><array><string>Cloud</string></array>
    </dict>
    </plist>
    """
    let item = CyberduckImporter.parseBookmark(data: Data(plist.utf8))
    try assertTrue(item != nil)
    try assertEqual(item?.profile.name, "Duck Server")
    try assertEqual(item?.profile.group, "Cloud")
    try assertEqual(item?.profile.port, 2222)
    try assertEqual(item?.profile.initialRemotePath, "/srv/app")
})

record(runTest("SSHConfigImporter # Group export & round-trip + JSON export") {
    let profiles = [
        ConnectionProfile(name: "web-01", group: "Production", protocolType: .sftp, host: "10.0.0.1", port: 2202, username: "deploy", authMethod: .privateKey(path: "~/.ssh/id_ed25519")),
        ConnectionProfile(name: "ftp-box", group: "Legacy", protocolType: .ftp, host: "10.0.0.2", port: 21, username: "ftp")
    ]
    let exportedSSH = SessionImporter.exportProfilesToSSHConfig(profiles)
    try assertTrue(exportedSSH.contains("# Group: Production"))
    try assertTrue(exportedSSH.contains("Host web-01"))
    try assertTrue(!exportedSSH.contains("ftp-box"), "Non-SSH profiles should not be in SSH config export")

    let reparsed = SSHConfigImporter.parse(contents: exportedSSH)
    try assertEqual(reparsed.count, 1)
    try assertEqual(reparsed[0].group, "Production")
    try assertEqual(reparsed[0].port, 2202)

    let jsonData = try SessionImporter.exportProfilesToJSON(profiles)
    let jsonRoundTrip = try TermiusAndCSVImporter.parseJSON(data: jsonData)
    try assertEqual(jsonRoundTrip.count, 2)
    try assertEqual(jsonRoundTrip[0].source, .niscalaJSON)
})

record(runTest("ConnectionProfile passwordSource Codable & backward compatibility") {
    let ref = PasswordManagerReference(provider: .bitwarden, reference: "prod-web-01")
    let p = ConnectionProfile(name: "Prod", protocolType: .sftp, host: "10.0.0.5", passwordSource: ref)
    let data = try JSONEncoder().encode(p)
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: data)
    try assertEqual(decoded.passwordSource, ref)
})

record(runTest("PasswordManagerResolver customCommand execution") {
    let ref = PasswordManagerReference(provider: .customCommand, reference: "echo 's3cr3t-pass'")
    let resolved = try PasswordManagerResolver.resolve(reference: ref)
    try assertEqual(resolved, "s3cr3t-pass")
})

record(runTest("PasswordManagerResolver Bitwarden & 1Password JSON item parsing") {
    let bwJSON = """
    [{"id":"uuid-1","name":"prod-web","login":{"username":"deploy"}}]
    """
    let bwItems = PasswordManagerResolver.parseBitwardenItemsJSON(Data(bwJSON.utf8))
    try assertEqual(bwItems.count, 1)
    try assertEqual(bwItems[0].name, "prod-web")
    try assertEqual(bwItems[0].username, "deploy")

    let opJSON = """
    [{"id":"item-1","title":"Staging DB","vault":{"name":"Engineering"}}]
    """
    let opItems = PasswordManagerResolver.parseOnePasswordItemsJSON(Data(opJSON.utf8))
    try assertEqual(opItems.count, 1)
    try assertEqual(opItems[0].id, "op://Engineering/Staging DB/password")
    try assertEqual(opItems[0].subtitle, "Engineering")
})

record(runTest("SSHTunnelRule & ConnectionProfile jumpHost Codable round-trip") {
    let localRule = SSHTunnelRule(direction: .local, localPort: 5432, remoteHost: "127.0.0.1", remotePort: 5432)
    let remoteRule = SSHTunnelRule(direction: .remote, localPort: 3000, remoteHost: "127.0.0.1", remotePort: 8080)
    try assertEqual(localRule.sshFlagArguments, ["-L", "127.0.0.1:5432:127.0.0.1:5432"])
    try assertEqual(remoteRule.sshFlagArguments, ["-R", "8080:127.0.0.1:3000"])

    let p = ConnectionProfile(name: "Private DB", protocolType: .sftp, host: "10.0.5.12", jumpHost: "ops@bastion.example.com", sshTunnels: [localRule, remoteRule])
    let data = try JSONEncoder().encode(p)
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: data)
    try assertEqual(decoded.jumpHost, "ops@bastion.example.com")
    try assertEqual(decoded.sshTunnels.count, 2)
})

record(runTest("AWSSigV4Signer presignGET generates valid query-signed URL") {
    let signer = AWSSigV4Signer(accessKeyId: "AKIAEXAMPLE", secretAccessKey: "SECRETEXAMPLE", region: "ap-southeast-1")
    let objURL = URL(string: "https://s3.ap-southeast-1.amazonaws.com/my-bucket/backups/db.sql.gz")!
    let presigned = signer.presignGET(url: objURL, expiresInSeconds: 3600)
    try assertTrue(presigned != nil)
    let s = presigned!.absoluteString
    try assertTrue(s.contains("X-Amz-Algorithm=AWS4-HMAC-SHA256"))
    try assertTrue(s.contains("X-Amz-Expires=3600"))
    try assertTrue(s.contains("X-Amz-Signature="))
})

record(runTest("LineDiffEngine computes added, removed & modified rows") {
    let left = "line1\noldLine\nline3"
    let right = "line1\nnewLine\nline3\nline4"
    let diff = LineDiffEngine.diff(left: left, right: right)
    try assertTrue(!diff.isIdentical)
    try assertEqual(diff.modifiedCount, 1)
    try assertEqual(diff.addedCount, 1)
    try assertEqual(diff.removedCount, 0)

    let same = LineDiffEngine.diff(left: left, right: left)
    try assertTrue(same.isIdentical)
})

record(runTest("Network Device / Switch flags & SSH Terminal protocol") {
    let sw = ConnectionProfile(name: "Aruba Core", protocolType: .ssh, host: "10.10.101.10", username: "admin", isNetworkDevice: true, allowLegacySSH: true)
    let data = try JSONEncoder().encode(sw)
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: data)
    try assertEqual(decoded.protocolType, .ssh)
    try assertTrue(decoded.isNetworkDevice)
    try assertTrue(decoded.allowLegacySSH)
    let client = ClientFactory.makeClient(profile: decoded, credentials: ConnectionCredentials())
    try assertTrue(client is SSHOnlyClient)
})

record(runTest("TabbyImporter parses config.yaml SSH profiles") {
    let yaml = """
    profiles:
      - type: ssh
        name: Prod Bastion
        group: Cloud
        options:
          host: 203.0.113.20
          port: 2222
          user: ops
          privateKeys:
            - ~/.ssh/id_ed25519
      - type: local
        name: Local Zsh
    """
    let items = TabbyImporter.parse(contents: yaml)
    try assertEqual(items.count, 1)
    try assertEqual(items[0].source, .tabby)
    try assertEqual(items[0].profile.name, "Prod Bastion")
    try assertEqual(items[0].profile.group, "Cloud")
    try assertEqual(items[0].profile.host, "203.0.113.20")
    try assertEqual(items[0].profile.port, 2222)
    try assertEqual(items[0].profile.username, "ops")
})

record(runTest("LocalToolScanner.importAll merges and deduplicates across sources") {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiscalaScanTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let sshURL = tmp.appendingPathComponent("config")
    try """
    Host web01
      HostName 10.0.0.10
      Port 22
      User deploy
    """.write(to: sshURL, atomically: true, encoding: .utf8)

    let csvURL = tmp.appendingPathComponent("termius.csv")
    try """
    Label,Groups,Hostname,Port,Username,Protocol
    web01,Production,10.0.0.10,22,deploy,sftp
    db01,Database,10.0.0.20,22,postgres,sftp
    """.write(to: csvURL, atomically: true, encoding: .utf8)

    let entries = [
        ScannedToolEntry(id: "ssh", source: .sshConfig, name: "SSH", status: .readyToImport, detail: "", url: sshURL),
        ScannedToolEntry(id: "csv", source: .termius, name: "Termius", status: .exportFound, detail: "", url: csvURL)
    ]
    let merged = LocalToolScanner.importAll(from: entries)
    try assertEqual(merged.count, 2, "Duplicate web01 should be deduplicated across sources")
})

record(runTest("HostDeviceIcon backward-compatible JSON decode & resolve heuristics") {
    let legacyJSON = """
    {"protocolType":"sftp","host":"10.10.101.10","name":"Core-Switch-01"}
    """.data(using: .utf8)!
    let decoded = try JSONDecoder().decode(ConnectionProfile.self, from: legacyJSON)
    try assertEqual(decoded.deviceIcon, .auto)
    try assertEqual(HostDeviceIcon.resolve(for: decoded), .switchDevice)

    var explicit = ConnectionProfile(name: "Core-Switch-01", protocolType: .ssh, host: "10.10.101.10", deviceIcon: .ubuntu)
    try assertEqual(HostDeviceIcon.resolve(for: explicit), .ubuntu)

    explicit.deviceIcon = .auto
    explicit.name = "Edge Firewall"
    try assertEqual(HostDeviceIcon.resolve(for: explicit), .firewall)

    let s3Profile = ConnectionProfile(name: "Backups", protocolType: .s3, host: "s3.wasabisys.com")
    try assertEqual(HostDeviceIcon.resolve(for: s3Profile), .cloud)

    let rtrProfile = ConnectionProfile(name: "MikroTik GW", protocolType: .ssh, host: "192.168.1.1")
    try assertEqual(HostDeviceIcon.resolve(for: rtrProfile), .router)
})

record(runTest("ImportPlan counts only hosts that will be written") {
    func item(_ name: String, _ host: String) -> ImportedSession {
        ImportedSession(profile: ConnectionProfile(name: name, host: host, username: "deploy"), source: .termius)
    }
    let saved = item("web", "203.0.113.1")
    let fresh = item("db", "203.0.113.2")
    let repeated = item("DB", "203.0.113.2")
    let items = [saved, fresh, repeated]
    let all = Set(items.map(\.id))

    let skipping = ImportPlan(items: items, selectedIDs: all, existing: [saved.profile], skipDuplicates: true)
    try assertEqual(skipping.sessions.map(\.id), [fresh.id])
    try assertEqual(skipping.alreadyAddedIDs, [saved.id, repeated.id])
    try assertEqual(skipping.skipped, 2)
    try assertEqual(skipping.replacing, 0)

    let replacing = ImportPlan(items: items, selectedIDs: all, existing: [saved.profile], skipDuplicates: false)
    try assertEqual(replacing.sessions.count, 2)
    try assertEqual(replacing.replacing, 1)
    try assertEqual(replacing.skipped, 0)

    let allSaved = ImportPlan(items: items, selectedIDs: all, existing: items.map(\.profile), skipDuplicates: true)
    try assertEqual(allSaved.sessions.count, 0)
    try assertEqual(allSaved.alreadyAddedIDs.count, 3)

    let none = ImportPlan(items: items, selectedIDs: [], existing: [], skipDuplicates: true)
    try assertEqual(none.sessions.count, 0)
})

record(runTest("ArchiveActivityItem lifecycle & terminal state") {
    var item = ArchiveActivityItem(kind: .compress, archiveName: "backup.tar.gz", remotePath: "/var/www", detail: "2 item(s) • tar.gz")
    try assertTrue(!item.status.isTerminal)
    item.status = .completed
    item.finishedAt = item.startedAt.addingTimeInterval(1.5)
    try assertTrue(item.status.isTerminal)
    try assertEqual(item.status.label, "Done")
    try assertTrue((item.durationSeconds ?? 0) >= 1.4)
})

record(runTest("SubnetCalculator CIDR, wildcard mask, /31 edge case & split") {
    guard let calc = SubnetCalculator.calculate(cidr: "10.10.101.10/24") else {
        throw TestFailure(message:"Expected valid calculation")
    }
    try assertEqual(calc.networkAddress, "10.10.101.0")
    try assertEqual(calc.broadcastAddress, "10.10.101.255")
    try assertEqual(calc.firstUsableIP, "10.10.101.1")
    try assertEqual(calc.lastUsableIP, "10.10.101.254")
    try assertEqual(calc.subnetMask, "255.255.255.0")
    try assertEqual(calc.wildcardMask, "0.0.0.255")
    try assertEqual(calc.usableHosts, 254)
    try assertTrue(calc.isPrivate)

    guard let p2p = SubnetCalculator.calculate(cidr: "10.0.0.0/31") else {
        throw TestFailure(message:"Expected valid /31 calculation")
    }
    try assertEqual(p2p.usableHosts, 2)

    let splits = SubnetCalculator.split(cidr: "192.168.1.0/24", intoPrefix: 26)
    try assertEqual(splits.count, 4)
    try assertEqual(splits[0].cidr, "192.168.1.0/26")
    try assertEqual(splits[3].cidr, "192.168.1.192/26")

    try assertTrue(SubnetCalculator.calculate(cidr: "999.1.1.1/24") == nil)
    try assertTrue(SubnetCalculator.calculate(cidr: "10.0.0.1/33") == nil)
})

record(runTest("WakeOnLAN MAC parsing & 102-byte Magic Packet") {
    let packet = try WakeOnLAN.buildMagicPacket(mac: "AA-BB-CC-DD-EE-FF")
    try assertEqual(packet.count, 102)
    try assertEqual(Array(packet.prefix(6)), [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
    try assertEqual(Array(packet[6..<12]), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
    try assertEqual(Array(packet[96..<102]), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])

    try assertTrue(WakeOnLAN.parseMAC("aabb.ccdd.eeff") != nil)
    try assertTrue(WakeOnLAN.parseMAC("not-a-mac") == nil)
})

record(runTest("DHCPPacket RFC 2131 round-trip & malformed rejection") {
    let orig = DHCPPacket(
        op: 2,
        xid: 0x12345678,
        yiaddr: SubnetCalculator.parseIPv4("192.168.10.105")!,
        chaddr: [0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02],
        messageType: .offer,
        serverIdentifier: SubnetCalculator.parseIPv4("192.168.10.1")!,
        subnetMask: SubnetCalculator.parseIPv4("255.255.255.0")!,
        router: SubnetCalculator.parseIPv4("192.168.10.1")!,
        dnsServers: [SubnetCalculator.parseIPv4("1.1.1.1")!],
        leaseTime: 3600,
        tftpServerName: "192.168.10.1",
        bootfileName: "pxelinux.0"
    )
    let encoded = orig.encode()
    guard let decoded = DHCPPacket.decode(from: encoded) else {
        throw TestFailure(message:"Failed to decode DHCPPacket")
    }
    try assertEqual(decoded.xid, orig.xid)
    try assertEqual(decoded.yiaddr, orig.yiaddr)
    try assertEqual(decoded.macAddressString, "DE:AD:BE:EF:01:02")
    try assertEqual(decoded.messageType, .offer)
    try assertEqual(decoded.tftpServerName, "192.168.10.1")
    try assertEqual(decoded.bootfileName, "pxelinux.0")

    // Truncated / bad cookie must return nil safely
    try assertTrue(DHCPPacket.decode(from: Data(repeating: 0, count: 100)) == nil)
    try assertTrue(DHCPPacket.decode(from: Data(repeating: 0, count: 300)) == nil)
})

record(runTest("DHCPServer end-to-end loopback DISCOVER -> OFFER -> REQUEST -> ACK") {
    // Bind ephemeral client UDP socket first to receive server replies
    let clientFD = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard clientFD >= 0 else { throw TestFailure(message:"Failed to create client UDP socket") }
    defer { Darwin.close(clientFD) }

    var tv = timeval(tv_sec: 2, tv_usec: 0)
    Darwin.setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var cAddr = sockaddr_in()
    cAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    cAddr.sin_family = sa_family_t(AF_INET)
    cAddr.sin_port = 0
    inet_pton(AF_INET, "127.0.0.1", &cAddr.sin_addr)
    let cBind = withUnsafePointer(to: &cAddr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(clientFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    try assertEqual(cBind, 0)
    var boundClient = sockaddr_in()
    var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &boundClient) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.getsockname(clientFD, $0, &boundLen) }
    }
    let clientPort = UInt16(bigEndian: boundClient.sin_port)

    let server = DHCPServer()
    defer { server.stop() }
    let cfg = DHCPServerConfig(
        serverIP: "192.168.50.1",
        listenPort: 0,
        replyPort: clientPort,
        replyHostOverride: "127.0.0.1",
        poolStart: "192.168.50.100",
        poolEnd: "192.168.50.110",
        staticReservations: [DHCPStaticReservation(macAddress: "00:11:22:33:44:55", ipAddress: "192.168.50.42", label: "core-sw")]
    )
    try server.start(config: cfg) { _, _ in }

    var srvAddr = sockaddr_in()
    srvAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    srvAddr.sin_family = sa_family_t(AF_INET)
    srvAddr.sin_port = server.boundPort.bigEndian
    inet_pton(AF_INET, "127.0.0.1", &srvAddr.sin_addr)

    func sendAndRecv(_ pkt: DHCPPacket) throws -> DHCPPacket {
        let data = pkt.encode()
        _ = data.withUnsafeBytes { raw in
            withUnsafePointer(to: &srvAddr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.sendto(clientFD, raw.baseAddress!, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        var buf = [UInt8](repeating: 0, count: 1500)
        let n = Darwin.recv(clientFD, &buf, buf.count, 0)
        guard n > 0, let resp = DHCPPacket.decode(from: Data(buf[0..<n])) else {
            throw TestFailure(message:"Did not receive valid DHCP reply")
        }
        return resp
    }

    let mac: [UInt8] = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55]
    let offer = try sendAndRecv(DHCPPacket(op: 1, xid: 0xABCD, chaddr: mac, messageType: .discover, hostname: "core-sw"))
    try assertEqual(offer.messageType, .offer)
    try assertEqual(SubnetCalculator.formatIPv4(offer.yiaddr), "192.168.50.42")

    let ack = try sendAndRecv(DHCPPacket(op: 1, xid: 0xABCD, chaddr: mac, messageType: .request, requestedIP: offer.yiaddr, serverIdentifier: offer.serverIdentifier, hostname: "core-sw"))
    try assertEqual(ack.messageType, .ack)
    try assertEqual(SubnetCalculator.formatIPv4(ack.yiaddr), "192.168.50.42")
    try assertEqual(server.currentLeases().count, 1)
})

record(runTest("SyslogParser RFC 3164/5424 decoding & ANSI sanitization") {
    let rfc3164 = "<35>Dec 29 16:00:01 core-sw sshd[123]: \u{001B}[31mFailed password\u{001B}[0m for root"
    let msg1 = SyslogParser.parse(raw: rfc3164, sourceIP: "10.10.101.10")
    try assertEqual(msg1.facility, 4) // auth
    try assertEqual(msg1.severity, .error)
    try assertEqual(msg1.hostname, "core-sw")
    try assertEqual(msg1.message, "Failed password for root")

    let rfc5424 = "<165>1 2026-12-29T16:00:00Z fw01 filterlog - - - blocked TCP"
    let msg2 = SyslogParser.parse(raw: rfc5424, sourceIP: "10.10.101.1")
    try assertEqual(msg2.severity, .notice)
    try assertEqual(msg2.hostname, "fw01")
    try assertEqual(msg2.tag, "filterlog")
    try assertEqual(msg2.message, "blocked TCP")
})

record(runTest("NetworkDiagnostics strict hostname allowlist blocks injection") {
    try assertEqual(NetworkDiagnostics.validateTarget("1.1.1.1"), "1.1.1.1")
    try assertEqual(NetworkDiagnostics.validateTarget("core-sw.lan"), "core-sw.lan")
    try assertTrue(NetworkDiagnostics.validateTarget("1.1.1.1; rm -rf /") == nil)
    try assertTrue(NetworkDiagnostics.validateTarget("$(whoami)") == nil)
    try assertTrue(NetworkDiagnostics.validateTarget("-f 1.1.1.1") == nil)
    try assertTrue(NetworkDiagnostics.validateTarget("host|cat /etc/passwd") == nil)
})

record(runTest("SSHKeyManager key validation, generation & 0600 permissions") {
    try assertTrue(SSHKeyManager.validatePublicKey("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockKeyDataForTestingOnly1234567890 user@mac") != nil)
    try assertTrue(SSHKeyManager.validatePublicKey("not-a-key\nrm -rf /") == nil)
    try assertTrue(SSHKeyManager.validateKeyName("../evil") == nil)

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiscalaSSHKeyTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let created = try SSHKeyManager.generateKey(name: "test_ed25519", type: .ed25519, comment: "test@mac", in: tmp)
    try assertTrue(created.publicKeyContent.hasPrefix("ssh-ed25519 "))
    let attrs = try FileManager.default.attributesOfItem(atPath: created.privateKeyPath)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    try assertEqual(perms & 0o777, 0o600)
})

record(runTest("SerialPortScanner strict /dev/cu.* path allowlist") {
    try assertTrue(SerialPortScanner.isAllowedDevicePath("/dev/cu.usbserial-1410"))
    try assertTrue(SerialPortScanner.isAllowedDevicePath("/dev/cu.usbmodem101"))
    try assertTrue(!SerialPortScanner.isAllowedDevicePath("/etc/passwd"))
    try assertTrue(!SerialPortScanner.isAllowedDevicePath("/dev/cu.../etc/passwd"))
    try assertTrue(!SerialPortScanner.isAllowedDevicePath("/dev/tty.usbserial"))
})

record(runTest("SSH host key gate refuses unknown and changed keys") {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("NiscalaHostKeyGate-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let mgr = SSHKnownHostsManager(fileURL: tempDir.appendingPathComponent("known_hosts.json"))
    let approved = SSHHostKeyInfo(host: "10.0.0.9", port: 22, keyType: "ssh-ed25519", sha256Fingerprint: "SHA256:aaa")
    let changed = SSHHostKeyInfo(host: "10.0.0.9", port: 22, keyType: "ssh-ed25519", sha256Fingerprint: "SHA256:bbb")

    do {
        try mgr.requireTrusted(approved)
        throw TestFailure(message: "unknown host key was accepted")
    } catch let error as SSHHostKeyNotTrustedError {
        try assertEqual(error.result, .unknown(approved))
    }

    try mgr.trust(info: approved)
    try mgr.requireTrusted(approved)

    do {
        try mgr.requireTrusted(changed)
        throw TestFailure(message: "changed host key was accepted")
    } catch let error as SSHHostKeyNotTrustedError {
        try assertEqual(error.result, .mismatched(expected: "SHA256:aaa", actual: changed))
    }
})

record(runTest("Server-supplied file names cannot leave the target directory") {
    for good in ["report.pdf", ".zshenv", "..hidden", "name with spaces", "a\\b"] {
        try assertTrue(PathUtilities.isSafeFileName(good), "should accept \(good.debugDescription)")
    }
    for bad in ["", ".", "..", "../x", "a/b", "/etc", "a\u{0}b", "../\u{0301}x"] {
        try assertTrue(!PathUtilities.isSafeFileName(bad), "should reject \(bad.debugDescription)")
    }

    let mlsd = "type=file;size=1; ../../.zshenv\ntype=file;size=1; ok.txt"
    try assertEqual(FTPListParser.parseMLSD(output: mlsd, basePath: "/srv").map(\.name), ["ok.txt"])

    let ls = """
    -rw-r--r-- 1 app www 1 Jan 15 10:20 ../../.zshenv
    -rw-r--r-- 1 app www 1 Jan 15 10:20 ok.txt
    """
    try assertEqual(SCPListingParser.parse(output: ls, basePath: "/srv").map(\.name), ["ok.txt"])

    let s3 = """
    <ListBucketResult>
      <Contents><Key>assets/..</Key><Size>1</Size></Contents>
      <Contents><Key>assets/sub/evil</Key><Size>1</Size></Contents>
      <Contents><Key>assets/ok.txt</Key><Size>1</Size></Contents>
      <CommonPrefixes><Prefix>assets/../</Prefix></CommonPrefixes>
    </ListBucketResult>
    """
    try assertEqual(S3XMLParser.parseListObjectsV2(data: Data(s3.utf8), currentPrefix: "assets/").map(\.name), ["ok.txt"])

    let dav = """
    <D:multistatus xmlns:D="DAV:">
      <D:response><D:href>/dav/docs/notes.md</D:href>
        <D:propstat><D:prop><D:displayname>../../.zshenv</D:displayname></D:prop></D:propstat>
      </D:response>
    </D:multistatus>
    """
    let davEntries = WebDAVXMLParser.parse(data: Data(dav.utf8), requestedPath: "/docs", basePathPrefix: "/dav")
    try assertEqual(davEntries.map(\.name), ["notes.md"])

    let plan = DirectorySyncPlanner.plan(
        localDir: "/l", localEntries: [],
        remoteDir: "/r",
        remoteEntries: [FileEntry(name: "../../.zshenv", path: "/r/x", isDirectory: false, size: 1)],
        direction: .remoteToLocal, deleteExtraneous: false
    )
    try assertTrue(plan.isEmpty, "planner must ignore unsafe remote names")
})

record(runTest("TerminalAutoAuth skips jump hosts and matches only the expected prompt") {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    // Jump host configured on profile: auto-fill must be disabled completely.
    let jumpPasswordProfile = ConnectionProfile(
        protocolType: .sftp,
        host: "10.0.0.5",
        username: "admin",
        authMethod: .password,
        jumpHost: "ops@bastion.lan"
    )
    try assertTrue(TerminalAutoAuth(profile: jumpPasswordProfile, secret: "target-pass", now: t0) == nil)

    let jumpKeyProfile = ConnectionProfile(
        protocolType: .ssh,
        host: "10.0.0.5",
        username: "admin",
        authMethod: .privateKey(path: "/tmp/id_target"),
        jumpHost: " bastion.lan "
    )
    try assertTrue(TerminalAutoAuth(profile: jumpKeyProfile, secret: "key-pass", now: t0) == nil)

    // Empty secret or non-secret auth method: disabled.
    let directPasswordProfile = ConnectionProfile(
        protocolType: .sftp,
        host: "10.0.0.5",
        username: "admin",
        authMethod: .password
    )
    try assertTrue(TerminalAutoAuth(profile: directPasswordProfile, secret: "", now: t0) == nil)
    let agentProfile = ConnectionProfile(protocolType: .sftp, host: "10.0.0.5", username: "admin", authMethod: .sshAgent)
    try assertTrue(TerminalAutoAuth(profile: agentProfile, secret: "unused", now: t0) == nil)

    // Direct password auth: refuses another host's prompt (e.g. ~/.ssh/config ProxyJump),
    // local key passphrases, banners, and host key prompts; fills once on target prompt.
    guard var pwAuth = TerminalAutoAuth(profile: directPasswordProfile, secret: "target-pass", now: t0) else {
        throw TestFailure(message: "expected TerminalAutoAuth for direct password profile")
    }
    try assertEqual(pwAuth.consume("ops@bastion.lan's password: ", now: t0), nil)
    try assertEqual(pwAuth.consume("\r\nEnter passphrase for key '/tmp/id_ed25519': ", now: t0), nil)
    try assertEqual(pwAuth.consume("\r\nPolicy: never share your password: ok\r\n", now: t0), nil)
    try assertEqual(pwAuth.consume("Are you sure you want to continue connecting (yes/no/[fingerprint])? ", now: t0), nil)
    try assertTrue(pwAuth.isPending)
    try assertEqual(pwAuth.consume("\r\nadmin@10.0.0.", now: t0), nil)
    try assertEqual(pwAuth.consume("5's password: ", now: t0), "target-pass")
    try assertTrue(!pwAuth.isPending)
    try assertEqual(pwAuth.consume("admin@10.0.0.5's password: ", now: t0), nil)

    // Generic PAM / switch prompt with CRLF and ANSI codes still works on direct connections.
    guard var switchAuth = TerminalAutoAuth(profile: directPasswordProfile, secret: "switch-pass", now: t0) else {
        throw TestFailure(message: "expected TerminalAutoAuth for switch profile")
    }
    try assertEqual(switchAuth.consume("User Access Verification\r\n\u{1B}[0mPassword: ", now: t0), "switch-pass")

    // IPv6 bracketed host matches OpenSSH's unbracketed prompt.
    let ipv6Profile = ConnectionProfile(protocolType: .ssh, host: "[2001:db8::1]", username: "admin", authMethod: .password)
    guard var ipv6Auth = TerminalAutoAuth(profile: ipv6Profile, secret: "v6-pass", now: t0) else {
        throw TestFailure(message: "expected TerminalAutoAuth for IPv6 profile")
    }
    try assertEqual(ipv6Auth.consume("admin@2001:db8::1's password: ", now: t0), "v6-pass")

    // Timeout clears pending secret.
    guard var expiredAuth = TerminalAutoAuth(profile: directPasswordProfile, secret: "expired-pass", now: t0, timeout: 12) else {
        throw TestFailure(message: "expected TerminalAutoAuth for timeout check")
    }
    try assertEqual(expiredAuth.consume("admin@10.0.0.5's password: ", now: t0.addingTimeInterval(13)), nil)
    try assertTrue(!expiredAuth.isPending)

    // Direct private key auth: never sends the passphrase to a remote password prompt or a different key.
    let directKeyProfile = ConnectionProfile(
        protocolType: .sftp,
        host: "10.0.0.5",
        username: "admin",
        authMethod: .privateKey(path: "/tmp/id_target")
    )
    guard var keyAuth = TerminalAutoAuth(profile: directKeyProfile, secret: "key-pass", now: t0) else {
        throw TestFailure(message: "expected TerminalAutoAuth for direct private key profile")
    }
    try assertEqual(keyAuth.consume("admin@10.0.0.5's password: ", now: t0), nil)
    try assertEqual(keyAuth.consume("\r\nPassword: ", now: t0), nil)
    try assertEqual(keyAuth.consume("\r\nEnter passphrase for key '/tmp/id_other': ", now: t0), nil)
    try assertTrue(keyAuth.isPending)
    try assertEqual(keyAuth.consume("\r\nEnter passphrase for key '/tmp/id_target': ", now: t0), "key-pass")
    try assertTrue(!keyAuth.isPending)
})

print("Results: \(passed) passed, \(failed) failed.")
if failed > 0 {
    exit(1)
}

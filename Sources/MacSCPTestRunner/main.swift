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

print("Results: \(passed) passed, \(failed) failed.")
if failed > 0 {
    exit(1)
}

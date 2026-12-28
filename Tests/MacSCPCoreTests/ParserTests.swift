import Foundation
import Testing
@testable import MacSCPCore

@Suite("Protocol Parsers & Path Utilities")
struct ParserTests {
    @Test("Path normalization, joining, parent, and POSIX shell quoting")
    func pathUtilitiesNormalizeAndJoin() {
        #expect(PathUtilities.normalizeRemotePath("") == "/")
        #expect(PathUtilities.normalizeRemotePath("///var/www/../log/./nginx/") == "/var/log/nginx")
        #expect(PathUtilities.joinRemotePath("/", "file.txt") == "/file.txt")
        #expect(PathUtilities.joinRemotePath("/var/www", "index.html") == "/var/www/index.html")
        #expect(PathUtilities.parentRemotePath("/var/www/index.html") == "/var/www")
        #expect(PathUtilities.parentRemotePath("/") == "/")
        #expect(
            PathUtilities.posixShellQuote("/tmp/my 'quoted' file; rm -rf /")
                == "'/tmp/my '\\''quoted'\\'' file; rm -rf /'"
        )
    }

    @Test("FTP MLSD listing parser")
    func ftpMLSDParser() {
        let sample = """
        type=cdir;modify=20260101120000; .
        type=pdir;modify=20260101120000; ..
        type=dir;modify=20260310153045;unix.mode=0755; backups
        type=file;size=2048;modify=20260311091500;unix.mode=0644;unix.owner=deploy; report final.pdf
        """
        let entries = FTPListParser.parseMLSD(output: sample, basePath: "/srv")
        #expect(entries.count == 2)

        #expect(entries[0].name == "backups")
        #expect(entries[0].isDirectory == true)
        #expect(entries[0].path == "/srv/backups")
        #expect(entries[0].permissions == 0o755)

        #expect(entries[1].name == "report final.pdf")
        #expect(entries[1].isDirectory == false)
        #expect(entries[1].size == 2048)
        #expect(entries[1].permissions == 0o644)
        #expect(entries[1].owner == "deploy")
    }

    @Test("SCP UNIX ls -la listing parser")
    func scpUnixListingParser() {
        let sample = """
        total 24
        drwxr-xr-x 2 root root 4096 Jan 15 10:20 .
        drwxr-xr-x 5 root root 4096 Jan 15 10:20 ..
        drwxr-x--- 3 app  www  4096 Feb 20 08:15 uploads
        -rw-r--r-- 1 app  www  12345 Mar 01 2025 my config.yaml
        lrwxrwxrwx 1 app  www    14 Mar 02 12:00 current -> /var/www/v2
        """
        let entries = SCPListingParser.parse(output: sample, basePath: "/var/www")
        #expect(entries.count == 3)

        #expect(entries[0].name == "uploads")
        #expect(entries[0].isDirectory == true)
        #expect(entries[0].permissions == 0o750)

        #expect(entries[1].name == "my config.yaml")
        #expect(entries[1].size == 12345)
        #expect(entries[1].permissions == 0o644)

        #expect(entries[2].name == "current")
        #expect(entries[2].isSymlink == true)
    }

    @Test("WebDAV PROPFIND multistatus XML parser")
    func webDAVXMLParser() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/docs/</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype><D:collection/></D:resourcetype>
              </D:prop>
            </D:propstat>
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
        let entries = WebDAVXMLParser.parse(
            data: Data(xml.utf8),
            requestedPath: "/docs",
            basePathPrefix: "/dav"
        )
        #expect(entries.count == 2)
        #expect(entries[0].name == "notes.md")
        #expect(entries[0].path == "/docs/notes.md")
        #expect(entries[0].size == 512)
        #expect(entries[0].isDirectory == false)

        #expect(entries[1].name == "archive")
        #expect(entries[1].path == "/docs/archive")
        #expect(entries[1].isDirectory == true)
    }

    @Test("Amazon S3 ListObjectsV2 XML parser")
    func s3XMLParser() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
          <Name>my-bucket</Name>
          <Prefix>assets/</Prefix>
          <Contents>
            <Key>assets/</Key>
            <Size>0</Size>
          </Contents>
          <Contents>
            <Key>assets/logo.png</Key>
            <LastModified>2026-04-01T12:34:56.000Z</LastModified>
            <Size>4096</Size>
          </Contents>
          <CommonPrefixes>
            <Prefix>assets/images/</Prefix>
          </CommonPrefixes>
        </ListBucketResult>
        """
        let entries = S3XMLParser.parseListObjectsV2(data: Data(xml.utf8), currentPrefix: "assets/")
        #expect(entries.count == 2)
        #expect(entries[0].name == "logo.png")
        #expect(entries[0].path == "/assets/logo.png")
        #expect(entries[0].size == 4096)
        #expect(entries[0].isDirectory == false)

        #expect(entries[1].name == "images")
        #expect(entries[1].path == "/assets/images")
        #expect(entries[1].isDirectory == true)
    }
}

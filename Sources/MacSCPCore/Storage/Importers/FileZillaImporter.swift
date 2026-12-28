import Foundation

/// Parses FileZilla `sitemanager.xml` / exported `FileZilla.xml` using Foundation's `XMLParser`.
public enum FileZillaImporter {

    public static func parse(data: Data) -> [ImportedSession] {
        let delegate = FileZillaXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.sessions
    }

    private final class FileZillaXMLDelegate: NSObject, XMLParserDelegate {
        var sessions: [ImportedSession] = []

        private var folderStack: [String] = []
        private var inServer = false
        private var currentElement = ""
        private var currentText = ""
        private var currentPassEncoding = ""

        private var serverFields: [String: String] = [:]
        private var serverPassEncoding = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            currentElement = elementName
            currentText = ""

            if elementName == "Folder" {
                folderStack.append("")
            } else if elementName == "Server" {
                inServer = true
                serverFields = [:]
                serverPassEncoding = ""
            } else if elementName == "Pass" && inServer {
                currentPassEncoding = attributeDict["encoding"] ?? ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !inServer && currentElement == "Folder" && !folderStack.isEmpty {
                let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    folderStack[folderStack.count - 1] += trimmed
                }
            } else if inServer {
                currentText += string
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "Folder" {
                if !folderStack.isEmpty {
                    folderStack.removeLast()
                }
            } else if elementName == "Server" {
                commitCurrentServer()
                inServer = false
                serverFields = [:]
            } else if inServer {
                let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                serverFields[elementName] = trimmed
                if elementName == "Pass" {
                    serverPassEncoding = currentPassEncoding
                }
            }
            currentText = ""
            currentElement = ""
        }

        private func commitCurrentServer() {
            guard let host = serverFields["Host"], !host.isEmpty else { return }

            let protoCode = Int(serverFields["Protocol"] ?? "0") ?? 0
            let protocolType: ProtocolType
            let ftpTLS: FTPTLSMode
            switch protoCode {
            case 1:
                protocolType = .sftp
                ftpTLS = .none
            case 4:
                protocolType = .ftp
                ftpTLS = .implicit
            case 6:
                protocolType = .ftp
                ftpTLS = .explicit
            case 8:
                protocolType = .s3
                ftpTLS = .none
            case 9, 10:
                protocolType = .webdav
                ftpTLS = .none
            default:
                protocolType = .ftp
                ftpTLS = .none
            }

            let port = Int(serverFields["Port"] ?? "") ?? protocolType.defaultPort
            let name = serverFields["Name"] ?? host
            let user = serverFields["User"] ?? ""
            let keyfile = serverFields["Keyfile"] ?? ""
            let localDir = serverFields["LocalDir"] ?? ""
            let remoteDir = decodeFileZillaRemoteDir(serverFields["RemoteDir"] ?? "")

            var secret: String?
            if let rawPass = serverFields["Pass"], !rawPass.isEmpty {
                if serverPassEncoding.lowercased() == "base64",
                   let decodedData = Data(base64Encoded: rawPass),
                   let decodedStr = String(data: decodedData, encoding: .utf8) {
                    secret = decodedStr
                } else if serverPassEncoding.isEmpty || serverPassEncoding.lowercased() == "plain" {
                    secret = rawPass
                }
            }

            let auth: AuthMethod
            if !keyfile.isEmpty {
                auth = .privateKey(path: keyfile)
            } else if user.isEmpty && protocolType == .ftp {
                auth = .anonymous
            } else {
                auth = .password
            }

            let cleanFolders = folderStack.filter { !$0.isEmpty }
            let group = cleanFolders.isEmpty ? "FileZilla" : cleanFolders.joined(separator: "/")

            let profile = ConnectionProfile(
                name: name.isEmpty ? host : name,
                group: group,
                protocolType: protocolType,
                host: host,
                port: port,
                username: user,
                authMethod: auth,
                initialRemotePath: remoteDir.isEmpty ? "/" : remoteDir,
                initialLocalPath: localDir.isEmpty ? NSHomeDirectory() : localDir,
                ftpTLSMode: ftpTLS,
                useHTTPS: protoCode == 10
            )
            sessions.append(ImportedSession(profile: profile, secret: secret, source: .filezilla))
        }

        /// FileZilla encodes remote paths as `1 0 <len> <seg> <len> <seg>` (e.g. `1 0 3 var 3 www`).
        private func decodeFileZillaRemoteDir(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "/" }
            if trimmed.hasPrefix("/") { return trimmed }

            let tokens = trimmed.split(separator: " ").map(String.init)
            guard tokens.count >= 4, tokens[0] == "1" else { return "/" }
            var segments: [String] = []
            var idx = 2
            while idx + 1 < tokens.count {
                // tokens[idx] is segment length, tokens[idx + 1] is segment name
                segments.append(tokens[idx + 1])
                idx += 2
            }
            return segments.isEmpty ? "/" : "/" + segments.joined(separator: "/")
        }
    }
}

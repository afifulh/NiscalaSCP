import Foundation

public final class WebDAVXMLParser: NSObject, XMLParserDelegate {
    private var entries: [FileEntry] = []
    private let requestedPath: String
    private let basePathPrefix: String

    private var inResponse = false
    private var currentElement = ""
    private var currentText = ""

    private var href = ""
    private var isCollection = false
    private var contentLength: Int64 = 0
    private var lastModified: Date?
    private var displayName = ""

    private init(requestedPath: String, basePathPrefix: String) {
        self.requestedPath = PathUtilities.normalizeRemotePath(requestedPath)
        self.basePathPrefix = basePathPrefix
    }

    public static func parse(data: Data, requestedPath: String, basePathPrefix: String = "") -> [FileEntry] {
        let handler = WebDAVXMLParser(requestedPath: requestedPath, basePathPrefix: basePathPrefix)
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.parse()
        return handler.entries
    }

    private func localName(_ elementName: String) -> String {
        if let idx = elementName.lastIndex(of: ":") {
            return String(elementName[elementName.index(after: idx)...]).lowercased()
        }
        return elementName.lowercased()
    }

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = localName(elementName)
        currentElement = tag
        currentText = ""

        if tag == "response" {
            inResponse = true
            href = ""
            isCollection = false
            contentLength = 0
            lastModified = nil
            displayName = ""
        } else if tag == "collection" && inResponse {
            isCollection = true
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = localName(elementName)
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if inResponse {
            switch tag {
            case "href":
                href = trimmed
            case "getcontentlength":
                contentLength = Int64(trimmed) ?? 0
            case "getlastmodified":
                lastModified = parseHTTPDate(trimmed)
            case "displayname":
                displayName = trimmed
            case "response":
                finalizeCurrentResponse()
                inResponse = false
            default:
                break
            }
        }
        currentText = ""
    }

    private func finalizeCurrentResponse() {
        guard !href.isEmpty else { return }

        let rawPath: String
        if let url = URL(string: href), url.scheme != nil {
            rawPath = url.path
        } else {
            rawPath = href.removingPercentEncoding ?? href
        }

        var relativePath = rawPath
        if !basePathPrefix.isEmpty && basePathPrefix != "/" && relativePath.hasPrefix(basePathPrefix) {
            relativePath = String(relativePath.dropFirst(basePathPrefix.count))
        }
        let normalized = PathUtilities.normalizeRemotePath(relativePath)

        // Skip the directory itself in PROPFIND Depth: 1 responses
        if normalized == requestedPath {
            return
        }

        // `displayname` is free text from the server; fall back to the URL segment when it is not a usable file name.
        let name = PathUtilities.isSafeFileName(displayName) ? displayName : PathUtilities.lastPathComponent(normalized)
        guard PathUtilities.isSafeFileName(name) else { return }

        entries.append(FileEntry(
            name: name,
            path: normalized,
            isDirectory: isCollection,
            isSymlink: false,
            size: isCollection ? 0 : contentLength,
            modifiedDate: lastModified,
            permissions: nil
        ))
    }

    private func parseHTTPDate(_ value: String) -> Date? {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        ]
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        for f in formats {
            fmt.dateFormat = f
            if let d = fmt.date(from: value) { return d }
        }
        return nil
    }
}

import Foundation

public final class S3XMLParser: NSObject, XMLParserDelegate {
    private var entries: [FileEntry] = []
    private let currentPrefix: String

    private var inContents = false
    private var inCommonPrefixes = false
    private var currentText = ""

    private var key = ""
    private var size: Int64 = 0
    private var lastModified: Date?
    private var prefix = ""

    private init(currentPrefix: String) {
        self.currentPrefix = currentPrefix
    }

    public static func parseListObjectsV2(data: Data, currentPrefix: String) -> [FileEntry] {
        let handler = S3XMLParser(currentPrefix: currentPrefix)
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.parse()
        return handler.entries
    }

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentText = ""
        switch elementName {
        case "Contents":
            inContents = true
            key = ""
            size = 0
            lastModified = nil
        case "CommonPrefixes":
            inCommonPrefixes = true
            prefix = ""
        default:
            break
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
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if inContents {
            switch elementName {
            case "Key":
                key = trimmed
            case "Size":
                size = Int64(trimmed) ?? 0
            case "LastModified":
                lastModified = parseISO8601(trimmed)
            case "Contents":
                finalizeObject()
                inContents = false
            default:
                break
            }
        } else if inCommonPrefixes {
            switch elementName {
            case "Prefix":
                prefix = trimmed
            case "CommonPrefixes":
                finalizePrefix()
                inCommonPrefixes = false
            default:
                break
            }
        }
        currentText = ""
    }

    private func finalizeObject() {
        // Skip directory placeholder object matching current prefix
        if key == currentPrefix || key.hasSuffix("/") { return }
        let name: String
        if !currentPrefix.isEmpty && key.hasPrefix(currentPrefix) {
            name = String(key.dropFirst(currentPrefix.count))
        } else {
            name = key
        }
        guard PathUtilities.isSafeFileName(name) else { return }

        entries.append(FileEntry(
            name: name,
            path: "/" + key,
            isDirectory: false,
            isSymlink: false,
            size: size,
            modifiedDate: lastModified,
            permissions: nil
        ))
    }

    private func finalizePrefix() {
        let clean = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !clean.isEmpty else { return }
        let stripped: String
        let prefixTrimmed = currentPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !prefixTrimmed.isEmpty && clean.hasPrefix(prefixTrimmed + "/") {
            stripped = String(clean.dropFirst(prefixTrimmed.count + 1))
        } else {
            stripped = clean
        }
        guard PathUtilities.isSafeFileName(stripped) else { return }

        entries.append(FileEntry(
            name: stripped,
            path: "/" + clean,
            isDirectory: true,
            isSymlink: false,
            size: 0,
            modifiedDate: nil,
            permissions: nil
        ))
    }

    private func parseISO8601(_ str: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: str) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: str)
    }
}

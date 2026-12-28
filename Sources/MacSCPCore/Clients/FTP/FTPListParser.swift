import Foundation

public enum FTPListParser {
    /// Parses RFC 3659 MLSD listing output into FileEntry items.
    public static func parseMLSD(output: String, basePath: String) -> [FileEntry] {
        let normalizedBase = PathUtilities.normalizeRemotePath(basePath)
        var entries: [FileEntry] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            guard let spaceIdx = line.firstIndex(of: " ") else { continue }
            let factsPart = String(line[..<spaceIdx])
            let name = String(line[line.index(after: spaceIdx)...])
            if name.isEmpty || name == "." || name == ".." { continue }

            var facts: [String: String] = [:]
            for pair in factsPart.split(separator: ";") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    facts[kv[0].lowercased()] = String(kv[1])
                }
            }

            let type = facts["type"]?.lowercased() ?? "file"
            if type == "cdir" || type == "pdir" { continue }

            let isDir = (type == "dir")
            let isSymlink = type.hasPrefix("os.unix=slink") || type == "link"
            let size = Int64(facts["size"] ?? "") ?? 0
            let modDate = facts["modify"].flatMap(parseMLSDDate)
            let perms: UInt16? = facts["unix.mode"].flatMap { UInt16($0, radix: 8) }

            entries.append(FileEntry(
                name: name,
                path: PathUtilities.joinRemotePath(normalizedBase, name),
                isDirectory: isDir,
                isSymlink: isSymlink,
                size: size,
                modifiedDate: modDate,
                permissions: perms,
                owner: facts["unix.owner"],
                group: facts["unix.group"]
            ))
        }
        return entries
    }

    /// Parses standard FTP UNIX LIST output (reuses SCPListingParser).
    public static func parseLIST(output: String, basePath: String) -> [FileEntry] {
        SCPListingParser.parse(output: output, basePath: basePath)
    }

    private static func parseMLSDDate(_ value: String) -> Date? {
        let clean = value.split(separator: ".").first.map(String.init) ?? value
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMddHHmmss"
        return fmt.date(from: clean)
    }
}

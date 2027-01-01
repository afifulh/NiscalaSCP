import Foundation

public enum SCPListingParser {
    /// Parses UNIX `ls -la` (including GNU `--full-time` and BSD/macOS formats) into FileEntry items.
    public static func parse(output: String, basePath: String) -> [FileEntry] {
        let normalizedBase = PathUtilities.normalizeRemotePath(basePath)
        var entries: [FileEntry] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("total ") { continue }
            guard let entry = parseLine(line, basePath: normalizedBase) else { continue }
            guard PathUtilities.isSafeFileName(entry.name) else { continue }
            entries.append(entry)
        }
        return entries
    }

    private static func parseLine(_ line: String, basePath: String) -> FileEntry? {
        // Expected UNIX format:
        // drwxr-xr-x 2 user group 4096 2026-01-15 10:20:30.000 +0000 folder name
        // -rw-r--r-- 1 user group 1234 Jan 15 10:20 file name.txt
        // lrwxrwxrwx 1 user group   11 Jan 15  2025 link -> target
        let parts = line.split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count >= 9 else { return nil }

        let permString = String(parts[0])
        guard permString.count >= 10 else { return nil }
        let firstChar = permString.first!
        guard ["-", "d", "l", "b", "c", "p", "s"].contains(firstChar) else { return nil }

        let isDir = (firstChar == "d")
        let isSymlink = (firstChar == "l")
        let permissions = parsePermissions(permString)
        let owner = String(parts[2])
        let group = String(parts[3])
        let size = Int64(parts[4]) ?? 0

        // Handle both ISO date (`2026-01-15 10:20:30 +0000 name`) and classic (`Jan 15 10:20 name`)
        let dateToken1 = String(parts[5])
        let rawName: String
        let modDate: Date?

        if dateToken1.count == 10, dateToken1.contains("-") {
            // ISO format from --full-time or --time-style=long-iso
            let rest = String(parts[8])
            let subParts = rest.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            if subParts.count == 2, (subParts[0].hasPrefix("+") || subParts[0].hasPrefix("-")) {
                rawName = String(subParts[1])
                modDate = parseISODate("\(dateToken1) \(parts[6])")
            } else {
                rawName = rest
                modDate = parseISODate("\(dateToken1) \(parts[6])")
            }
        } else {
            rawName = String(parts[8])
            modDate = parseClassicDate(month: String(parts[5]), day: String(parts[6]), timeOrYear: String(parts[7]))
        }

        let cleanName: String
        if isSymlink, let arrowRange = rawName.range(of: " -> ") {
            cleanName = String(rawName[..<arrowRange.lowerBound])
        } else {
            cleanName = rawName
        }

        let fullPath = PathUtilities.joinRemotePath(basePath, cleanName)
        return FileEntry(
            name: cleanName,
            path: fullPath,
            isDirectory: isDir,
            isSymlink: isSymlink,
            size: size,
            modifiedDate: modDate,
            permissions: permissions,
            owner: owner,
            group: group
        )
    }

    public static func parsePermissions(_ perm: String) -> UInt16 {
        let chars = Array(perm)
        guard chars.count >= 10 else { return 0 }
        var mode: UInt16 = 0
        if chars[1] == "r" { mode |= 0o400 }
        if chars[2] == "w" { mode |= 0o200 }
        if chars[3] == "x" || chars[3] == "s" { mode |= 0o100 }
        if chars[4] == "r" { mode |= 0o040 }
        if chars[5] == "w" { mode |= 0o020 }
        if chars[6] == "x" || chars[6] == "s" { mode |= 0o010 }
        if chars[7] == "r" { mode |= 0o004 }
        if chars[8] == "w" { mode |= 0o002 }
        if chars[9] == "x" || chars[9] == "t" { mode |= 0o001 }
        return mode
    }

    private static func parseISODate(_ value: String) -> Date? {
        let trimmed = value.split(separator: ".").first.map(String.init) ?? value
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = fmt.date(from: trimmed) { return d }
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt.date(from: trimmed)
    }

    private static func parseClassicDate(month: String, day: String, timeOrYear: String) -> Date? {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        if timeOrYear.contains(":") {
            let year = Calendar.current.component(.year, from: Date())
            fmt.dateFormat = "MMM d HH:mm yyyy"
            return fmt.date(from: "\(month) \(day) \(timeOrYear) \(year)")
        } else {
            fmt.dateFormat = "MMM d yyyy"
            return fmt.date(from: "\(month) \(day) \(timeOrYear)")
        }
    }
}

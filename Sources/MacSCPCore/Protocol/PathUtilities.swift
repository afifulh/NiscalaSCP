import Foundation

public enum PathUtilities {
    public static func normalizeRemotePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "/" }
        var components: [String] = []
        for part in trimmed.split(separator: "/") {
            if part == "." || part.isEmpty { continue }
            if part == ".." {
                if !components.isEmpty { components.removeLast() }
            } else {
                components.append(String(part))
            }
        }
        return "/" + components.joined(separator: "/")
    }

    public static func joinRemotePath(_ base: String, _ child: String) -> String {
        let normBase = normalizeRemotePath(base)
        let cleanChild = child.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleanChild.isEmpty { return normBase }
        if normBase == "/" {
            return "/" + cleanChild
        }
        return normBase + "/" + cleanChild
    }

    public static func parentRemotePath(_ path: String) -> String {
        let norm = normalizeRemotePath(path)
        if norm == "/" { return "/" }
        var parts = norm.split(separator: "/").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        return "/" + parts.joined(separator: "/")
    }

    public static func lastPathComponent(_ path: String) -> String {
        let norm = normalizeRemotePath(path)
        if norm == "/" { return "/" }
        return norm.split(separator: "/").last.map(String.init) ?? "/"
    }

    /// True when `name` is a single file name that cannot leave the directory it is joined to.
    /// Names in directory listings are chosen by the server and must pass this before use.
    /// Compares UTF-8 bytes: `String.contains("/")` misses a slash followed by a combining mark.
    public static func isSafeFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && !name.utf8.contains { $0 == UInt8(ascii: "/") || $0 == 0 }
    }

    /// Safely single-quotes a path for POSIX sh remote commands (prevents command injection).
    public static func posixShellQuote(_ input: String) -> String {
        "'" + input.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

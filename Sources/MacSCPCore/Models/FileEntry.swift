import Foundation

public struct FileEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: Int64
    public let modifiedDate: Date?
    public let createdDate: Date?
    public let permissions: UInt16?
    public let owner: String?
    public let group: String?

    public init(
        id: String? = nil,
        name: String,
        path: String,
        isDirectory: Bool,
        isSymlink: Bool = false,
        size: Int64 = 0,
        modifiedDate: Date? = nil,
        createdDate: Date? = nil,
        permissions: UInt16? = nil,
        owner: String? = nil,
        group: String? = nil
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.size = size
        self.modifiedDate = modifiedDate
        self.createdDate = createdDate
        self.permissions = permissions
        self.owner = owner
        self.group = group
    }

    public var isHidden: Bool {
        name.hasPrefix(".")
    }

    public var sortModifiedTimestamp: TimeInterval {
        modifiedDate?.timeIntervalSince1970 ?? 0
    }

    public var sortCreatedTimestamp: TimeInterval {
        createdDate?.timeIntervalSince1970 ?? modifiedDate?.timeIntervalSince1970 ?? 0
    }

    public var formattedPermissions: String {
        guard let perms = permissions else { return "—" }
        let typeChar: Character = isSymlink ? "l" : (isDirectory ? "d" : "-")
        let bits: [(UInt16, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        var result = String(typeChar)
        for (mask, ch) in bits {
            result.append((perms & mask) != 0 ? ch : "-")
        }
        return result
    }

    public var octalPermissions: String {
        guard let perms = permissions else { return "" }
        return String(format: "%04o", perms & 0o7777)
    }

    public var formattedSize: String {
        if isDirectory { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    public var formattedOwnerGroup: String {
        switch (owner, group) {
        case let (o?, g?) where !o.isEmpty && !g.isEmpty:
            return "\(o):\(g)"
        case let (o?, _) where !o.isEmpty:
            return o
        case let (_, g?) where !g.isEmpty:
            return ":\(g)"
        default:
            return "—"
        }
    }
}

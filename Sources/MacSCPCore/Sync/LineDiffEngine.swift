import Foundation

public enum DiffLineKind: Sendable, Equatable {
    case unchanged
    case added
    case removed
    case modified
}

public struct SideBySideDiffRow: Identifiable, Sendable, Equatable {
    public let id: Int
    public let leftNumber: Int?
    public let leftText: String
    public let rightNumber: Int?
    public let rightText: String
    public let kind: DiffLineKind

    public init(id: Int, leftNumber: Int?, leftText: String, rightNumber: Int?, rightText: String, kind: DiffLineKind) {
        self.id = id
        self.leftNumber = leftNumber
        self.leftText = leftText
        self.rightNumber = rightNumber
        self.rightText = rightText
        self.kind = kind
    }
}

public struct FileDiffResult: Sendable {
    public let rows: [SideBySideDiffRow]
    public let addedCount: Int
    public let removedCount: Int
    public let modifiedCount: Int

    public var isIdentical: Bool {
        addedCount == 0 && removedCount == 0 && modifiedCount == 0
    }
}

/// Computes a side-by-side line diff between two text files (Local vs Remote).
public enum LineDiffEngine {

    public static func diff(left: String, right: String) -> FileDiffResult {
        let a = splitLines(left)
        let b = splitLines(right)

        // Use Swift's built-in Myers `difference(from:)` for O((N+M)D) performance
        let changes = b.difference(from: a)
        var removedSet = Set<Int>()
        var insertedMap: [Int: String] = [:]

        for change in changes {
            switch change {
            case let .remove(offset, _, _):
                removedSet.insert(offset)
            case let .insert(offset, element, _):
                insertedMap[offset] = element
            }
        }

        // Walk both arrays in lockstep, pairing consecutive remove+insert blocks as `.modified`
        var rows: [SideBySideDiffRow] = []
        var i = 0
        var j = 0
        var rowID = 0
        var added = 0
        var removed = 0
        var modified = 0

        while i < a.count || j < b.count {
            var remBlock: [(Int, String)] = []
            while i < a.count && removedSet.contains(i) {
                remBlock.append((i + 1, a[i]))
                i += 1
            }

            var insBlock: [(Int, String)] = []
            while j < b.count && insertedMap[j] != nil {
                insBlock.append((j + 1, b[j]))
                j += 1
            }

            if !remBlock.isEmpty || !insBlock.isEmpty {
                let pairCount = max(remBlock.count, insBlock.count)
                for k in 0..<pairCount {
                    let l = k < remBlock.count ? remBlock[k] : nil
                    let r = k < insBlock.count ? insBlock[k] : nil
                    let kind: DiffLineKind
                    if l != nil && r != nil {
                        kind = .modified
                        modified += 1
                    } else if l != nil {
                        kind = .removed
                        removed += 1
                    } else {
                        kind = .added
                        added += 1
                    }
                    rows.append(SideBySideDiffRow(
                        id: rowID,
                        leftNumber: l?.0,
                        leftText: l?.1 ?? "",
                        rightNumber: r?.0,
                        rightText: r?.1 ?? "",
                        kind: kind
                    ))
                    rowID += 1
                }
            }

            if i < a.count && j < b.count && !removedSet.contains(i) && insertedMap[j] == nil {
                rows.append(SideBySideDiffRow(
                    id: rowID,
                    leftNumber: i + 1,
                    leftText: a[i],
                    rightNumber: j + 1,
                    rightText: b[j],
                    kind: .unchanged
                ))
                rowID += 1
                i += 1
                j += 1
            }
        }

        return FileDiffResult(
            rows: rows,
            addedCount: added,
            removedCount: removed,
            modifiedCount: modified
        )
    }

    private static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }
}

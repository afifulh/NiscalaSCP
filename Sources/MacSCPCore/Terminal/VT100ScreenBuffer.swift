import Foundation

/// Pure-Swift 2D VT100/XTerm screen buffer used for alternate-screen TUI apps (vim, nano, htop, less).
public struct VT100ScreenBuffer: Sendable {
    public private(set) var rows: Int
    public private(set) var cols: Int
    public private(set) var cursorRow: Int = 0
    public private(set) var cursorCol: Int = 0
    public private(set) var grid: [[Character]]

    public init(rows: Int = 24, cols: Int = 120) {
        self.rows = max(4, rows)
        self.cols = max(20, cols)
        self.grid = Array(repeating: Array(repeating: " ", count: self.cols), count: self.rows)
    }

    public mutating func resize(rows newRows: Int, cols newCols: Int) {
        let r = max(4, newRows)
        let c = max(20, newCols)
        guard r != rows || c != cols else { return }
        var next = Array(repeating: Array(repeating: Character(" "), count: c), count: r)
        for row in 0..<min(rows, r) {
            for col in 0..<min(cols, c) {
                next[row][col] = grid[row][col]
            }
        }
        self.rows = r
        self.cols = c
        self.grid = next
        self.cursorRow = min(cursorRow, r - 1)
        self.cursorCol = min(cursorCol, c - 1)
    }

    public mutating func clearAll() {
        grid = Array(repeating: Array(repeating: " ", count: cols), count: rows)
        cursorRow = 0
        cursorCol = 0
    }

    public mutating func putCharacter(_ ch: Character) {
        if cursorCol >= cols {
            cursorCol = 0
            newLine()
        }
        grid[cursorRow][cursorCol] = ch
        cursorCol += 1
    }

    public mutating func carriageReturn() {
        cursorCol = 0
    }

    public mutating func backspace() {
        if cursorCol > 0 { cursorCol -= 1 }
    }

    public mutating func newLine() {
        if cursorRow < rows - 1 {
            cursorRow += 1
        } else {
            grid.removeFirst()
            grid.append(Array(repeating: " ", count: cols))
        }
    }

    public mutating func moveCursor(row: Int, col: Int) {
        cursorRow = max(0, min(rows - 1, row))
        cursorCol = max(0, min(cols - 1, col))
    }

    public mutating func applyCSI(command: Character, params: [Int]) {
        switch command {
        case "H", "f": // CUP: 1-based row;col
            let r = (params.count >= 1 ? max(1, params[0]) : 1) - 1
            let c = (params.count >= 2 ? max(1, params[1]) : 1) - 1
            moveCursor(row: r, col: c)
        case "A": // CUU
            let n = max(1, params.first ?? 1)
            cursorRow = max(0, cursorRow - n)
        case "B": // CUD
            let n = max(1, params.first ?? 1)
            cursorRow = min(rows - 1, cursorRow + n)
        case "C": // CUF
            let n = max(1, params.first ?? 1)
            cursorCol = min(cols - 1, cursorCol + n)
        case "D": // CUB
            let n = max(1, params.first ?? 1)
            cursorCol = max(0, cursorCol - n)
        case "G": // CHA
            let c = max(1, params.first ?? 1) - 1
            cursorCol = min(cols - 1, c)
        case "d": // VPA (1-based row)
            let r = max(1, params.first ?? 1) - 1
            cursorRow = min(rows - 1, r)
        case "E": // CNL (next line col 0)
            let n = max(1, params.first ?? 1)
            cursorRow = min(rows - 1, cursorRow + n)
            cursorCol = 0
        case "F": // CPL (prev line col 0)
            let n = max(1, params.first ?? 1)
            cursorRow = max(0, cursorRow - n)
            cursorCol = 0
        case "P": // DCH (delete characters)
            let n = max(1, params.first ?? 1)
            let row = grid[cursorRow]
            var next = Array(row[0..<cursorCol])
            if cursorCol + n < cols {
                next.append(contentsOf: row[(cursorCol + n)..<cols])
            }
            while next.count < cols { next.append(" ") }
            grid[cursorRow] = next
        case "X": // ECH (erase characters)
            let n = max(1, params.first ?? 1)
            for c in cursorCol..<min(cols, cursorCol + n) {
                grid[cursorRow][c] = " "
            }
        case "L": // IL (insert blank lines)
            let n = max(1, params.first ?? 1)
            for _ in 0..<min(n, rows - cursorRow) {
                grid.insert(Array(repeating: " ", count: cols), at: cursorRow)
                grid.removeLast()
            }
        case "M": // DL (delete lines)
            let n = max(1, params.first ?? 1)
            for _ in 0..<min(n, rows - cursorRow) {
                grid.remove(at: cursorRow)
                grid.append(Array(repeating: " ", count: cols))
            }
        case "J": // ED
            let mode = params.first ?? 0
            if mode == 2 || mode == 3 {
                clearAll()
            } else if mode == 0 {
                for c in cursorCol..<cols { grid[cursorRow][c] = " " }
                if cursorRow + 1 < rows {
                    for r in (cursorRow + 1)..<rows {
                        grid[r] = Array(repeating: " ", count: cols)
                    }
                }
            } else if mode == 1 {
                for r in 0..<cursorRow {
                    grid[r] = Array(repeating: " ", count: cols)
                }
                for c in 0...min(cursorCol, cols - 1) {
                    grid[cursorRow][c] = " "
                }
            }
        case "K": // EL
            let mode = params.first ?? 0
            if mode == 0 {
                for c in cursorCol..<cols { grid[cursorRow][c] = " " }
            } else if mode == 1 {
                for c in 0...min(cursorCol, cols - 1) { grid[cursorRow][c] = " " }
            } else if mode == 2 {
                grid[cursorRow] = Array(repeating: " ", count: cols)
            }
        default:
            break
        }
    }

    public func renderPlainText() -> String {
        grid.map { String($0) }.joined(separator: "\n")
    }

    public var linearCursorOffset: Int {
        cursorRow * (cols + 1) + min(cursorCol, cols)
    }
}

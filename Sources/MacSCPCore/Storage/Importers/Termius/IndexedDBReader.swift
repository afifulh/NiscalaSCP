import Foundation

/// A value from V8's structured clone format, limited to what plain records use.
indirect enum V8Value {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case object([String: V8Value])
    case array([V8Value])

    var string: String? { if case .string(let value) = self { return value } else { return nil } }
    var object: [String: V8Value]? { if case .object(let value) = self { return value } else { return nil } }
    var int: Int? { if case .number(let value) = self { return Int(exactly: value) } else { return nil } }
}

/// Reads Chromium IndexedDB records on top of LevelDB.
struct IndexedDBReader {
    private let snapshot: LevelDBSnapshot
    private var databaseIDs: [String: UInt64] = [:]

    init(directory: URL) throws {
        snapshot = try LevelDBSnapshot(directory: directory)
        for (key, value) in snapshot.entries {
            // Global metadata: prefix (0, 0, 0), type 201, origin, database name -> database id
            guard var reader = try? Self.prefix(key), reader.ids == [0, 0, 0],
                  (try? reader.rest.byte()) == 201,
                  (try? Self.name(&reader.rest)) != nil,
                  let name = try? Self.name(&reader.rest), value.count <= 8 else { continue }
            databaseIDs[name] = value.reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }
    }

    func hasDatabase(_ name: String) -> Bool { databaseIDs[name] != nil }

    /// Every live record in a database, plus how many could not be decoded.
    /// Chromium leaves auto-generated IDs out of the stored value and adds them back on read, so
    /// `keyPath` names the field to fill from the record's primary key when it is missing.
    func records(in database: String, keyPath: String) -> (rows: [[String: V8Value]], unreadable: Int) {
        guard let id = databaseIDs[database] else { return ([], 0) }
        var rows: [[String: V8Value]] = []
        var unreadable = 0
        for (key, value) in snapshot.entries {
            guard var (ids, primaryKey) = try? Self.prefix(key), ids[0] == id, ids[1] > 0, ids[2] == 1 else { continue }
            guard var row = try? Self.decode(value).object else { unreadable += 1; continue }
            if row[keyPath]?.int == nil, (try? primaryKey.byte()) == 3, let bits = try? primaryKey.littleEndian(8) {
                row[keyPath] = .number(Double(bitPattern: bits))
            }
            rows.append(row)
        }
        return (rows, unreadable)
    }

    private static func prefix(_ key: [UInt8]) throws -> (ids: [UInt64], rest: ByteReader) {
        var reader = ByteReader(key)
        let sizes = Int(try reader.byte())
        let ids = [try reader.littleEndian((sizes >> 5) + 1),
                   try reader.littleEndian((sizes >> 2 & 7) + 1),
                   try reader.littleEndian((sizes & 3) + 1)]
        return (ids, reader)
    }

    private static func name(_ reader: inout ByteReader) throws -> String {
        let count = try reader.length()
        guard count <= reader.data.count else { throw ByteReader.OutOfBounds() }
        return String(bytes: try reader.bytes(count * 2), encoding: .utf16BigEndian) ?? ""
    }

    private static func decode(_ value: [UInt8]) throws -> V8Value {
        var reader = ByteReader(value)
        _ = try reader.varint() // record version
        var payload = try reader.bytes(value.count - reader.position)
        if payload.starts(with: [0xff, 0x11, 0x02]) {
            payload = try Snappy.decompress(Array(payload.dropFirst(3)))
        }
        var decoder = V8Decoder(payload)
        return try decoder.decode()
    }
}

private struct V8Decoder {
    struct Unsupported: Error {}

    private var reader: ByteReader
    private var objects: [V8Value] = []

    init(_ bytes: [UInt8]) { reader = ByteReader(bytes) }

    mutating func decode() throws -> V8Value {
        // Blink and V8 each write a 0xFF version header. Newer Blink adds a 12-byte trailer offset.
        while try reader.peek() == 0xff {
            _ = try reader.byte()
            _ = try reader.varint()
            if try reader.peek() == 0xfe { _ = try reader.bytes(13) }
        }
        return try value(depth: 0)
    }

    private mutating func value(depth: Int) throws -> V8Value {
        guard depth < 32 else { throw Unsupported() }
        var tag = try reader.byte()
        while tag == 0 { tag = try reader.byte() } // alignment padding
        switch tag {
        case UInt8(ascii: "_"), UInt8(ascii: "0"), UInt8(ascii: "-"): return .null
        case UInt8(ascii: "T"): return .bool(true)
        case UInt8(ascii: "F"): return .bool(false)
        case UInt8(ascii: "I"):
            let raw = try reader.varint()
            return .number(Double(Int64(raw >> 1) ^ -Int64(raw & 1)))
        case UInt8(ascii: "U"): return .number(Double(try reader.varint()))
        case UInt8(ascii: "N"): return .number(Double(bitPattern: try reader.littleEndian(8)))
        case UInt8(ascii: "D"):
            let date = V8Value.number(Double(bitPattern: try reader.littleEndian(8)))
            objects.append(date)
            return date
        case UInt8(ascii: "\""): return .string(try text(.isoLatin1))
        case UInt8(ascii: "c"): return .string(try text(.utf16LittleEndian))
        case UInt8(ascii: "S"): return .string(try text(.utf8))
        case UInt8(ascii: "^"):
            let index = try reader.length()
            guard index < objects.count else { throw Unsupported() }
            return objects[index]
        case UInt8(ascii: "o"):
            let slot = reserveObject()
            objects[slot] = .object(try properties(until: UInt8(ascii: "{"), depth: depth))
            _ = try reader.varint()
            return objects[slot]
        case UInt8(ascii: "A"):
            let slot = reserveObject()
            let count = try reader.length()
            var items: [V8Value] = []
            for _ in 0..<count { items.append(try value(depth: depth + 1)) }
            _ = try properties(until: UInt8(ascii: "$"), depth: depth)
            _ = try reader.varint()
            _ = try reader.varint()
            objects[slot] = .array(items)
            return objects[slot]
        default: throw Unsupported()
        }
    }

    private mutating func reserveObject() -> Int {
        objects.append(.null)
        return objects.count - 1
    }

    private mutating func properties(until end: UInt8, depth: Int) throws -> [String: V8Value] {
        var result: [String: V8Value] = [:]
        while true {
            while try reader.peek() == 0 { _ = try reader.byte() }
            if try reader.peek() == end { _ = try reader.byte(); return result }
            // Names can be stored as 8-bit or 16-bit text, even when they are plain ASCII.
            let key = try value(depth: depth + 1)
            let item = try value(depth: depth + 1)
            if let name = key.string { result[name] = item }
        }
    }

    private mutating func text(_ encoding: String.Encoding) throws -> String {
        guard let string = String(bytes: try reader.bytes(reader.length()), encoding: encoding) else {
            throw Unsupported()
        }
        return string
    }
}

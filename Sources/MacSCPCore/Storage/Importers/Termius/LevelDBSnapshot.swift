import Foundation

/// Bounds-checked cursor. The database belongs to another app, so nothing in it is trusted.
struct ByteReader {
    struct OutOfBounds: Error {}

    let data: [UInt8]
    var position = 0

    init(_ data: [UInt8], at position: Int = 0) {
        self.data = data
        self.position = position
    }

    var isAtEnd: Bool { position >= data.count }

    func peek() throws -> UInt8 {
        guard position >= 0, position < data.count else { throw OutOfBounds() }
        return data[position]
    }

    mutating func byte() throws -> UInt8 {
        let value = try peek()
        position += 1
        return value
    }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, position >= 0, count <= data.count - position else { throw OutOfBounds() }
        defer { position += count }
        return Array(data[position..<position + count])
    }

    mutating func littleEndian(_ count: Int) throws -> UInt64 {
        try bytes(count).reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while shift < 64 {
            let next = try byte()
            result |= UInt64(next & 0x7f) << shift
            if next & 0x80 == 0 { return result }
            shift += 7
        }
        throw OutOfBounds()
    }

    mutating func length() throws -> Int {
        guard let value = Int(exactly: try varint()) else { throw OutOfBounds() }
        return value
    }
}

enum Snappy {
    static func decompress(_ input: [UInt8]) throws -> [UInt8] {
        var reader = ByteReader(input)
        let expected = try reader.length()
        guard expected <= 256 << 20 else { throw ByteReader.OutOfBounds() }
        var output: [UInt8] = []
        output.reserveCapacity(expected)
        while !reader.isAtEnd {
            let tag = Int(try reader.byte())
            if tag & 3 == 0 {
                var count = tag >> 2
                if count >= 60 { count = Int(try reader.littleEndian(count - 59)) }
                output += try reader.bytes(count + 1)
            } else {
                var count = (tag >> 2) + 1
                var offset: Int
                switch tag & 3 {
                case 1:
                    count = ((tag >> 2) & 7) + 4
                    offset = (tag >> 5) << 8 | Int(try reader.byte())
                case 2: offset = Int(try reader.littleEndian(2))
                default: offset = Int(try reader.littleEndian(4))
                }
                guard offset > 0, offset <= output.count, output.count + count <= expected else {
                    throw ByteReader.OutOfBounds()
                }
                for _ in 0..<count { output.append(output[output.count - offset]) }
            }
        }
        guard output.count == expected else { throw ByteReader.OutOfBounds() }
        return output
    }
}

/// Read-only, in-memory view of a LevelDB folder. It never takes the LOCK file or writes,
/// so it is safe while the owning app is running.
struct LevelDBSnapshot {
    private(set) var entries: [[UInt8]: [UInt8]] = [:]

    init(directory: URL) throws {
        // The owner may compact between listing and reading, which removes files. List again then.
        var attempt = 0
        while true {
            do {
                try load(directory)
                return
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile && attempt < 2 {
                attempt += 1
            }
        }
    }

    private mutating func load(_ directory: URL) throws {
        // The newest sequence number wins. Deletions are kept until the end so they hide old values.
        var latest: [[UInt8]: (sequence: UInt64, value: [UInt8]?)] = [:]
        func record(_ key: [UInt8], _ sequence: UInt64, _ value: [UInt8]?) {
            if let known = latest[key], known.sequence > sequence { return }
            latest[key] = (sequence, value)
        }

        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            switch url.pathExtension {
            case "ldb", "sst": try Self.readTable([UInt8](Data(contentsOf: url)), record)
            case "log": try Self.readLog([UInt8](Data(contentsOf: url)), record)
            default: continue
            }
        }
        entries = latest.compactMapValues(\.value)
    }

    // MARK: - Sorted tables

    private static func readTable(_ file: [UInt8], _ record: ([UInt8], UInt64, [UInt8]?) -> Void) throws {
        var footer = ByteReader(file, at: file.count - 48)
        _ = try footer.varint()
        _ = try footer.varint()
        let index = try block(file, offset: footer.length(), size: footer.length())
        for (_, handle) in try blockEntries(index) {
            var reader = ByteReader(handle)
            let data = try block(file, offset: reader.length(), size: reader.length())
            for (internalKey, value) in try blockEntries(data) {
                guard internalKey.count >= 8 else { continue }
                var trailer = ByteReader(internalKey, at: internalKey.count - 8)
                let packed = try trailer.littleEndian(8)
                record(Array(internalKey.dropLast(8)), packed >> 8, packed & 0xff == 1 ? value : nil)
            }
        }
    }

    private static func block(_ file: [UInt8], offset: Int, size: Int) throws -> [UInt8] {
        var reader = ByteReader(file, at: offset)
        let raw = try reader.bytes(size)
        switch try reader.byte() {
        case 0: return raw
        case 1: return try Snappy.decompress(raw)
        default: throw ByteReader.OutOfBounds()
        }
    }

    private static func blockEntries(_ block: [UInt8]) throws -> [(key: [UInt8], value: [UInt8])] {
        var tail = ByteReader(block, at: block.count - 4)
        let end = block.count - 4 - 4 * Int(try tail.littleEndian(4))
        var reader = ByteReader(block)
        var key: [UInt8] = []
        var result: [(key: [UInt8], value: [UInt8])] = []
        while reader.position < end {
            let shared = try reader.length()
            let unshared = try reader.length()
            let valueLength = try reader.length()
            guard shared <= key.count else { throw ByteReader.OutOfBounds() }
            key = Array(key[0..<shared]) + (try reader.bytes(unshared))
            result.append((key, try reader.bytes(valueLength)))
        }
        return result
    }

    // MARK: - Write-ahead log

    private static func readLog(_ file: [UInt8], _ record: ([UInt8], UInt64, [UInt8]?) -> Void) throws {
        let blockSize = 32768
        var reader = ByteReader(file)
        var pending: [UInt8] = []
        while file.count - reader.position >= 7 {
            let left = blockSize - reader.position % blockSize
            if left < 7 { reader.position += left; continue }
            _ = try reader.littleEndian(4) // checksum
            let length = Int(try reader.littleEndian(2))
            let type = try reader.byte()
            if type == 0 { reader.position += left - 7; continue }
            // A half-written record at the end is normal while the other app is running.
            guard let fragment = try? reader.bytes(length) else { return }
            switch type {
            case 1: try readBatch(fragment, record)
            case 2: pending = fragment
            case 3: pending += fragment
            case 4: try readBatch(pending + fragment, record); pending = []
            default: throw ByteReader.OutOfBounds()
            }
        }
    }

    private static func readBatch(_ batch: [UInt8], _ record: ([UInt8], UInt64, [UInt8]?) -> Void) throws {
        var reader = ByteReader(batch)
        var sequence = try reader.littleEndian(8)
        _ = try reader.littleEndian(4)
        while !reader.isAtEnd {
            let isValue = try reader.byte() == 1
            let key = try reader.bytes(reader.length())
            record(key, sequence, isValue ? try reader.bytes(reader.length()) : nil)
            sequence += 1
        }
    }
}

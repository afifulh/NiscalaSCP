import Foundation

public enum TFTPOpcode: UInt16, Sendable {
    case rrq = 1
    case wrq = 2
    case data = 3
    case ack = 4
    case error = 5
    case oack = 6
}

public enum TFTPErrorCode: UInt16, Sendable {
    case notDefined = 0
    case fileNotFound = 1
    case accessViolation = 2
    case diskFull = 3
    case illegalOperation = 4
    case unknownTransferID = 5
    case fileAlreadyExists = 6
    case noSuchUser = 7
    case optionNegotiationFailed = 8
}

public enum TFTPPacket: Equatable, Sendable {
    case rrq(filename: String, mode: String, options: [String: String])
    case wrq(filename: String, mode: String, options: [String: String])
    case data(block: UInt16, payload: Data)
    case ack(block: UInt16)
    case error(code: UInt16, message: String)
    case oack(options: [String: String])

    public func encode() -> Data {
        var out = Data()
        switch self {
        case let .rrq(filename, mode, options):
            appendUInt16(TFTPOpcode.rrq.rawValue, to: &out)
            appendNullString(filename, to: &out)
            appendNullString(mode, to: &out)
            for key in options.keys.sorted() {
                if let val = options[key] {
                    appendNullString(key, to: &out)
                    appendNullString(val, to: &out)
                }
            }

        case let .wrq(filename, mode, options):
            appendUInt16(TFTPOpcode.wrq.rawValue, to: &out)
            appendNullString(filename, to: &out)
            appendNullString(mode, to: &out)
            for key in options.keys.sorted() {
                if let val = options[key] {
                    appendNullString(key, to: &out)
                    appendNullString(val, to: &out)
                }
            }

        case let .data(block, payload):
            appendUInt16(TFTPOpcode.data.rawValue, to: &out)
            appendUInt16(block, to: &out)
            out.append(payload)

        case let .ack(block):
            appendUInt16(TFTPOpcode.ack.rawValue, to: &out)
            appendUInt16(block, to: &out)

        case let .error(code, message):
            appendUInt16(TFTPOpcode.error.rawValue, to: &out)
            appendUInt16(code, to: &out)
            appendNullString(message, to: &out)

        case let .oack(options):
            appendUInt16(TFTPOpcode.oack.rawValue, to: &out)
            for key in options.keys.sorted() {
                if let val = options[key] {
                    appendNullString(key, to: &out)
                    appendNullString(val, to: &out)
                }
            }
        }
        return out
    }

    public static func decode(_ data: Data) -> TFTPPacket? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let rawOp = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        guard let opcode = TFTPOpcode(rawValue: rawOp) else { return nil }

        switch opcode {
        case .rrq, .wrq:
            let strings = readNullStrings(bytes, startIndex: 2)
            guard strings.count >= 2 else { return nil }
            let filename = strings[0]
            let mode = strings[1].lowercased()
            var opts: [String: String] = [:]
            var i = 2
            while i + 1 < strings.count {
                opts[strings[i].lowercased()] = strings[i + 1]
                i += 2
            }
            return opcode == .rrq
                ? .rrq(filename: filename, mode: mode, options: opts)
                : .wrq(filename: filename, mode: mode, options: opts)

        case .data:
            guard bytes.count >= 4 else { return nil }
            let block = (UInt16(bytes[2]) << 8) | UInt16(bytes[3])
            let payload = bytes.count > 4 ? Data(bytes[4...]) : Data()
            return .data(block: block, payload: payload)

        case .ack:
            guard bytes.count >= 4 else { return nil }
            let block = (UInt16(bytes[2]) << 8) | UInt16(bytes[3])
            return .ack(block: block)

        case .error:
            guard bytes.count >= 4 else { return nil }
            let code = (UInt16(bytes[2]) << 8) | UInt16(bytes[3])
            let strings = readNullStrings(bytes, startIndex: 4)
            let msg = strings.first ?? ""
            return .error(code: code, message: msg)

        case .oack:
            let strings = readNullStrings(bytes, startIndex: 2)
            var opts: [String: String] = [:]
            var i = 0
            while i + 1 < strings.count {
                opts[strings[i].lowercased()] = strings[i + 1]
                i += 2
            }
            return .oack(options: opts)
        }
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private func appendNullString(_ string: String, to data: inout Data) {
        data.append(contentsOf: string.utf8)
        data.append(0)
    }

    private static func readNullStrings(_ bytes: [UInt8], startIndex: Int) -> [String] {
        var result: [String] = []
        var idx = startIndex
        while idx < bytes.count {
            var end = idx
            while end < bytes.count && bytes[end] != 0 {
                end += 1
            }
            let str = String(decoding: bytes[idx..<end], as: UTF8.self)
            result.append(str)
            idx = end + 1
        }
        return result
    }
}

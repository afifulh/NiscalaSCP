import Foundation

public struct SerialPortInfo: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

public enum SerialPortScanner {
    public static let commonBaudRates: [Int] = [9600, 19200, 38400, 57600, 115200, 230400]

    /// Strict allowlist ensuring only `/dev/cu.*` call-out serial devices can ever be opened.
    public static func isAllowedDevicePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/dev/cu."), !trimmed.contains("..") else { return false }
        let suffix = String(trimmed.dropFirst("/dev/cu.".count))
        guard !suffix.isEmpty, !suffix.contains("/") else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return suffix.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Lists available macOS `/dev/cu.*` serial devices, sorting USB-to-Serial adapters first.
    public static func listPorts() -> [SerialPortInfo] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: "/dev") else {
            return []
        }
        let cuDevices = entries
            .filter { $0.hasPrefix("cu.") }
            .map { name -> SerialPortInfo in
                SerialPortInfo(name: name, path: "/dev/\(name)")
            }
            .filter { isAllowedDevicePath($0.path) }

        return cuDevices.sorted { lhs, rhs in
            let lPriority = isUSBAdapter(lhs.name)
            let rPriority = isUSBAdapter(rhs.name)
            if lPriority != rPriority { return lPriority && !rPriority }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static func isUSBAdapter(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("usb") || lower.contains("serial") || lower.contains("ftdi")
            || lower.contains("slab") || lower.contains("wch") || lower.contains("pl2303")
    }
}

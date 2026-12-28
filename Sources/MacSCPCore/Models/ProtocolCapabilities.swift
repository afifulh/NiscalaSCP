import Foundation

public struct ProtocolCapabilities: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let chmod    = ProtocolCapabilities(rawValue: 1 << 0)
    public static let symlinks = ProtocolCapabilities(rawValue: 1 << 1)
    public static let rename   = ProtocolCapabilities(rawValue: 1 << 2)
    public static let folders  = ProtocolCapabilities(rawValue: 1 << 3)
    public static let resume   = ProtocolCapabilities(rawValue: 1 << 4)
    public static let chown    = ProtocolCapabilities(rawValue: 1 << 5)
}

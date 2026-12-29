import Foundation

public enum SyslogSeverity: Int, CaseIterable, Identifiable, Sendable {
    case emergency = 0
    case alert = 1
    case critical = 2
    case error = 3
    case warning = 4
    case notice = 5
    case info = 6
    case debug = 7

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .emergency: return "EMERG"
        case .alert: return "ALERT"
        case .critical: return "CRIT"
        case .error: return "ERROR"
        case .warning: return "WARN"
        case .notice: return "NOTICE"
        case .info: return "INFO"
        case .debug: return "DEBUG"
        }
    }
}

public struct SyslogMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let receivedAt: Date
    public let sourceIP: String
    public let facility: Int
    public let severity: SyslogSeverity
    public let hostname: String
    public let tag: String
    public let message: String

    public init(
        id: UUID = UUID(),
        receivedAt: Date = Date(),
        sourceIP: String,
        facility: Int,
        severity: SyslogSeverity,
        hostname: String,
        tag: String,
        message: String
    ) {
        self.id = id
        self.receivedAt = receivedAt
        self.sourceIP = sourceIP
        self.facility = facility
        self.severity = severity
        self.hostname = hostname
        self.tag = tag
        self.message = message
    }

    public var facilityName: String {
        let names = [
            "kern", "user", "mail", "daemon", "auth", "syslog", "lpr", "news",
            "uucp", "cron", "authpriv", "ftp", "ntp", "audit", "alert", "clock",
            "local0", "local1", "local2", "local3", "local4", "local5", "local6", "local7"
        ]
        return facility >= 0 && facility < names.count ? names[facility] : "fac\(facility)"
    }
}

public enum SyslogParser {
    /// Parses RFC 3164 and RFC 5424 UDP syslog payloads while stripping control/ANSI characters.
    public static func parse(raw: String, sourceIP: String, receivedAt: Date = Date()) -> SyslogMessage {
        let cleaned = sanitize(raw)
        var facility = 1 // user
        var severity: SyslogSeverity = .info
        var body = cleaned

        // Parse <PRI> prefix
        if body.hasPrefix("<"), let closeIdx = body.firstIndex(of: ">") {
            let priStr = body[body.index(after: body.startIndex)..<closeIdx]
            if let pri = Int(priStr), pri >= 0, pri <= 191 {
                facility = pri / 8
                severity = SyslogSeverity(rawValue: pri % 8) ?? .info
                body = String(body[body.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }

        // RFC 5424: VERSION SP TIMESTAMP SP HOSTNAME SP APP-NAME SP PROCID SP MSGID SP SD SP MSG
        if body.hasPrefix("1 ") {
            let parts = body.split(separator: " ", maxSplits: 6, omittingEmptySubsequences: false)
            if parts.count >= 6 {
                let host = parts[2] == "-" ? sourceIP : String(parts[2])
                let app = parts[3] == "-" ? "" : String(parts[3])
                let remainder = parts.count > 6 ? String(parts[6]) : ""
                let msg = stripStructuredData(remainder)
                return SyslogMessage(
                    receivedAt: receivedAt,
                    sourceIP: sourceIP,
                    facility: facility,
                    severity: severity,
                    hostname: host,
                    tag: app,
                    message: msg.isEmpty ? body : msg
                )
            }
        }

        // RFC 3164: Mmm dd hh:mm:ss HOST TAG: MSG
        var host = sourceIP
        var tag = ""
        var msg = body

        if let colonRange = body.range(of: ": ") {
            let header = String(body[..<colonRange.lowerBound])
            msg = String(body[colonRange.upperBound...])
            let tokens = header.split(separator: " ").map(String.init)
            if tokens.count >= 5 {
                // Mmm dd hh:mm:ss HOST TAG
                host = tokens[3]
                tag = tokens[4...].joined(separator: " ")
            } else if let last = tokens.last {
                tag = last
            }
        }

        return SyslogMessage(
            receivedAt: receivedAt,
            sourceIP: sourceIP,
            facility: facility,
            severity: severity,
            hostname: host,
            tag: tag,
            message: msg
        )
    }

    private static func stripStructuredData(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") {
            return String(trimmed.dropFirst(2))
        }
        if trimmed.hasPrefix("["), let end = trimmed.lastIndex(of: "]") {
            let after = trimmed.index(after: end)
            return String(trimmed[after...]).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    /// Removes ANSI escape sequences and non-printable control characters to prevent terminal/log spoofing.
    public static func sanitize(_ input: String) -> String {
        let ansiStripped = input.replacingOccurrences(
            of: "\u{001B}\\[[0-9;?]*[ -/]*[@-~]",
            with: "",
            options: .regularExpression
        )
        let scalars = ansiStripped.unicodeScalars.compactMap { scalar -> UnicodeScalar? in
            if scalar == "\t" { return " " }
            if scalar.value >= 0x20 && scalar.value != 0x7F { return scalar }
            return nil
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

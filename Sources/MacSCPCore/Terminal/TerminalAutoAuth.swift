import Foundation

/// Decides when the embedded SSH terminal may auto-fill a saved secret into the PTY.
///
/// Auto-fill is disabled whenever a jump host is configured on the profile: the jump host
/// and target host share the same PTY stream, so a password or passphrase prompt from the
/// jump host could otherwise receive the target host's secret.
public struct TerminalAutoAuth: Sendable {
    public enum ExpectedPrompt: Equatable, Sendable {
        case password(targetHost: String)
        case privateKeyPassphrase(expandedPath: String)
    }

    public let expectedPrompt: ExpectedPrompt
    private var pendingSecret: String?
    private let deadline: Date
    private var buffer: String = ""
    private let maxBufferLength: Int = 512

    public var isPending: Bool {
        pendingSecret != nil
    }

    /// Returns `nil` when auto-fill must not be used for this profile (empty secret,
    /// jump host configured, or an authentication method that does not take a PTY secret).
    public init?(
        profile: ConnectionProfile,
        secret: String,
        now: Date = Date(),
        timeout: TimeInterval = 12
    ) {
        guard !secret.isEmpty else { return nil }
        guard profile.jumpHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        switch profile.authMethod {
        case .password:
            let normalizedHost = Self.normalizeHost(profile.host)
            guard !normalizedHost.isEmpty else { return nil }
            self.expectedPrompt = .password(targetHost: normalizedHost)

        case .privateKey(let keyPath):
            guard !keyPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            let expanded = NSString(string: keyPath).expandingTildeInPath
            self.expectedPrompt = .privateKeyPassphrase(expandedPath: expanded)

        case .sshAgent, .awsCredentials, .anonymous:
            return nil
        }

        self.pendingSecret = secret
        self.deadline = now.addingTimeInterval(timeout)
    }

    /// Feeds raw PTY output and returns the secret (once) when the trailing line matches
    /// the expected prompt before the deadline. Returns `nil` otherwise.
    public mutating func consume(_ chunk: String, now: Date = Date()) -> String? {
        guard let secret = pendingSecret else { return nil }
        if now > deadline {
            clear()
            return nil
        }

        buffer += chunk
        if buffer.count > maxBufferLength {
            buffer = String(buffer.suffix(maxBufferLength))
        }

        let currentLine = Self.trailingLine(in: buffer)
        guard Self.matches(line: currentLine, expected: expectedPrompt) else {
            return nil
        }

        // Clear immediately so credentials are only sent once and never retained.
        clear()
        return secret
    }

    public mutating func clear() {
        pendingSecret = nil
        buffer = ""
    }

    static func matches(line: String, expected: ExpectedPrompt) -> Bool {
        let cleaned = stripANSIEscapes(line).trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return false }

        switch expected {
        case .password(let targetHost):
            let lower = cleaned.lowercased()
            guard lower.hasSuffix("password:") else { return false }

            // OpenSSH formats direct password prompts as `user@host's password:`.
            // If that marker is present, verify the host matches the profile so a
            // jump host configured outside the profile (e.g. ~/.ssh/config ProxyJump)
            // cannot receive the target's password.
            if lower.hasSuffix("'s password:") {
                let prefix = String(lower.dropLast("'s password:".count))
                guard let promptHost = extractPromptHost(from: prefix) else {
                    return false
                }
                return promptHost == targetHost
            }
            return true

        case .privateKeyPassphrase(let expandedPath):
            let lowerLine = cleaned.lowercased()
            let fullMarker = "passphrase for key '\(expandedPath.lowercased())':"
            if lowerLine.hasSuffix(fullMarker) {
                return true
            }
            if expandedPath.count > 100 {
                let truncated = String(expandedPath.prefix(100)).lowercased()
                let truncatedMarker = "passphrase for key '\(truncated)':"
                if lowerLine.hasSuffix(truncatedMarker) {
                    return true
                }
            }
            return false
        }
    }

    private static func trailingLine(in text: String) -> String {
        let scalars = text.unicodeScalars
        guard let idx = scalars.lastIndex(where: { $0 == "\n" || $0 == "\r" }) else {
            return text
        }
        return String(text[scalars.index(after: idx)...])
    }

    private static func extractPromptHost(from prefix: String) -> String? {
        let trimmed = prefix.trimmingCharacters(in: .whitespaces)
        let rawHost: String
        if let sepIdx = trimmed.lastIndex(where: { $0 == "@" || $0.isWhitespace }) {
            rawHost = String(trimmed[trimmed.index(after: sepIdx)...])
        } else {
            rawHost = trimmed
        }
        let normalized = normalizeHost(rawHost)
        return normalized.isEmpty ? nil : normalized
    }

    private static func normalizeHost(_ host: String) -> String {
        var s = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("[") && s.hasSuffix("]") && s.count >= 2 {
            s = String(s.dropFirst().dropLast())
        }
        return s
    }

    /// Removes CSI escape sequences (e.g. `\u{1B}[32m`) that some switches or banners emit
    /// before a prompt on the same line.
    private static func stripANSIEscapes(_ input: String) -> String {
        var out = String.UnicodeScalarView()
        let scalars = input.unicodeScalars
        var i = scalars.startIndex
        while i < scalars.endIndex {
            if scalars[i].value == 0x1B {
                let next = scalars.index(after: i)
                if next < scalars.endIndex && scalars[next] == "[" {
                    var j = scalars.index(after: next)
                    while j < scalars.endIndex {
                        let v = scalars[j].value
                        j = scalars.index(after: j)
                        if v >= 0x40 && v <= 0x7E {
                            break
                        }
                    }
                    i = j
                    continue
                }
            }
            out.append(scalars[i])
            i = scalars.index(after: i)
        }
        return String(out)
    }
}

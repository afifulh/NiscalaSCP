import Foundation
import Network

public enum DNSRecordType: String, CaseIterable, Identifiable, Sendable {
    case A, AAAA, MX, TXT, NS, CNAME, PTR
    public var id: String { rawValue }
}

public struct PortCheckResult: Identifiable, Sendable {
    public var id: UInt16 { port }
    public let port: UInt16
    public let isOpen: Bool
    public let latencyMs: Double?
    public let serviceHint: String
}

public enum NetworkDiagnosticsError: LocalizedError, Equatable, Sendable {
    case invalidTarget(String)
    case processFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidTarget(let target):
            return "Invalid hostname or IP address '\(target)'."
        case .processFailed(let msg):
            return msg
        }
    }
}

public enum NetworkDiagnostics {
    /// Strict hostname / IPv4 / IPv6 allowlist preventing command or flag injection.
    public static func validateTarget(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 253, !trimmed.hasPrefix("-") else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard !trimmed.contains("..") else { return nil }
        return trimmed
    }

    public static func parsePortList(_ raw: String) -> [UInt16] {
        var ports: [UInt16] = []
        var seen: Set<UInt16> = []
        for token in raw.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" }) {
            if let p = UInt16(token), p > 0, !seen.contains(p) {
                seen.insert(p)
                ports.append(p)
            }
            if ports.count >= 64 { break }
        }
        return ports
    }

    public static func runPing(target: String, count: Int = 4) async throws -> String {
        guard let host = validateTarget(target) else {
            throw NetworkDiagnosticsError.invalidTarget(target)
        }
        let clampedCount = max(1, min(20, count))
        return try await runProcess(
            executable: "/sbin/ping",
            arguments: ["-c", "\(clampedCount)", "-t", "10", host]
        )
    }

    public static func runTraceroute(target: String, maxHops: Int = 20) async throws -> String {
        guard let host = validateTarget(target) else {
            throw NetworkDiagnosticsError.invalidTarget(target)
        }
        let clampedHops = max(1, min(30, maxHops))
        return try await runProcess(
            executable: "/usr/sbin/traceroute",
            arguments: ["-n", "-m", "\(clampedHops)", "-q", "1", "-w", "2", host]
        )
    }

    public static func runDNSLookup(target: String, recordType: DNSRecordType) async throws -> String {
        guard let host = validateTarget(target) else {
            throw NetworkDiagnosticsError.invalidTarget(target)
        }
        let args: [String] = recordType == .PTR
            ? ["+noall", "+answer", "+stats", "-x", host]
            : ["+noall", "+answer", "+stats", host, recordType.rawValue]
        return try await runProcess(executable: "/usr/bin/dig", arguments: args)
    }

    public static func checkTCPPorts(target: String, ports: [UInt16], timeoutSeconds: Double = 2.0) async throws -> [PortCheckResult] {
        guard let host = validateTarget(target) else {
            throw NetworkDiagnosticsError.invalidTarget(target)
        }
        let safePorts = Array(ports.prefix(64))
        return await withTaskGroup(of: PortCheckResult.self) { group in
            for port in safePorts {
                group.addTask {
                    await probeSingleTCPPort(host: host, port: port, timeoutSeconds: timeoutSeconds)
                }
            }
            var results: [PortCheckResult] = []
            for await res in group {
                results.append(res)
            }
            return results.sorted { $0.port < $1.port }
        }
    }

    private static func probeSingleTCPPort(host: String, port: UInt16, timeoutSeconds: Double) async -> PortCheckResult {
        let start = Date()
        let hint = commonServiceHint(port)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return PortCheckResult(port: port, isOpen: false, latencyMs: nil, serviceHint: hint)
        }

        let isOpen: Bool = await withCheckedContinuation { cont in
            let queue = DispatchQueue(label: "niscalascp.portprobe.\(port)")
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let state = ProbeGate()

            let finish: @Sendable (Bool) -> Void = { ok in
                if state.tryFinish() {
                    conn.cancel()
                    cont.resume(returning: ok)
                }
            }

            conn.stateUpdateHandler = { newState in
                switch newState {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                finish(false)
            }
        }

        let elapsed = Date().timeIntervalSince(start) * 1000
        return PortCheckResult(port: port, isOpen: isOpen, latencyMs: isOpen ? elapsed : nil, serviceHint: hint)
    }

    private static func runProcess(executable: String, arguments: [String]) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            try process.run()
            let outData = stdout.fileHandleForReading.readDataToEndOfFile()
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let outText = String(data: outData, encoding: .utf8) ?? ""
            let errText = String(data: errData, encoding: .utf8) ?? ""
            let combined = [outText, errText].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
            if combined.isEmpty && process.terminationStatus != 0 {
                throw NetworkDiagnosticsError.processFailed("Command exited with status \(process.terminationStatus).")
            }
            return combined
        }.value
    }

    public static func commonServiceHint(_ port: UInt16) -> String {
        switch port {
        case 21: return "FTP"
        case 22: return "SSH / SFTP"
        case 23: return "Telnet"
        case 25: return "SMTP"
        case 53: return "DNS"
        case 80: return "HTTP"
        case 110: return "POP3"
        case 143: return "IMAP"
        case 161: return "SNMP"
        case 443: return "HTTPS"
        case 445: return "SMB"
        case 990: return "FTPS"
        case 1433: return "MSSQL"
        case 3306: return "MySQL"
        case 3389: return "RDP"
        case 5432: return "PostgreSQL"
        case 6379: return "Redis"
        case 8080: return "HTTP-Alt"
        case 8443: return "HTTPS-Alt"
        case 9000: return "MinIO / App"
        default: return ""
        }
    }
}

private final class ProbeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func tryFinish() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        finished = true
        return true
    }
}

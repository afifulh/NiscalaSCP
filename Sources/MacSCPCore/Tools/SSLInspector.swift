import CryptoKit
import Foundation
import Network
import Security

public struct SSLInspectionResult: Sendable {
    public let host: String
    public let port: UInt16
    public let subject: String
    public let issuer: String
    public let serialNumber: String
    public let validFrom: Date?
    public let validUntil: Date?
    public let daysRemaining: Int?
    public let sha256Fingerprint: String
    public let chainSummaries: [String]
    public let isTrustedBySystem: Bool
    public let httpStatusCode: Int?
    public let httpServerHeader: String?
}

public enum SSLInspectorError: LocalizedError, Sendable {
    case invalidHost(String)
    case handshakeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidHost(let h): return "Invalid host '\(h)'."
        case .handshakeFailed(let msg): return "TLS handshake failed: \(msg)"
        }
    }
}

public enum SSLInspector {
    /// Performs a read-only TLS handshake using Network.framework + Security.framework and an optional HTTP HEAD check.
    public static func inspect(rawInput: String, defaultPort: UInt16 = 443) async throws -> SSLInspectionResult {
        let parsed = parseHostAndPort(rawInput, defaultPort: defaultPort)
        guard let host = NetworkDiagnostics.validateTarget(parsed.host) else {
            throw SSLInspectorError.invalidHost(rawInput)
        }
        let port = parsed.port

        let tlsInfo = try await performTLSHandshake(host: host, port: port)
        let httpInfo = await fetchHTTPHead(host: host, port: port)

        return SSLInspectionResult(
            host: host,
            port: port,
            subject: tlsInfo.subject,
            issuer: tlsInfo.issuer,
            serialNumber: tlsInfo.serial,
            validFrom: tlsInfo.validFrom,
            validUntil: tlsInfo.validUntil,
            daysRemaining: tlsInfo.validUntil.map { Calendar.current.dateComponents([.day], from: Date(), to: $0).day ?? 0 },
            sha256Fingerprint: tlsInfo.sha256,
            chainSummaries: tlsInfo.chain,
            isTrustedBySystem: tlsInfo.trusted,
            httpStatusCode: httpInfo.statusCode,
            httpServerHeader: httpInfo.serverHeader
        )
    }

    private struct TLSInfo: Sendable {
        let subject: String
        let issuer: String
        let serial: String
        let validFrom: Date?
        let validUntil: Date?
        let sha256: String
        let chain: [String]
        let trusted: Bool
    }

    private static func performTLSHandshake(host: String, port: UInt16) async throws -> TLSInfo {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw SSLInspectorError.invalidHost("\(host):\(port)")
        }

        return try await withCheckedThrowingContinuation { cont in
            let queue = DispatchQueue(label: "niscalascp.sslinspector")
            let gate = SSLGate()
            let tlsOptions = NWProtocolTLS.Options()

            sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, host)
            sec_protocol_options_set_verify_block(tlsOptions.securityProtocolOptions, { _, secTrust, complete in
                let trust = sec_trust_copy_ref(secTrust).takeRetainedValue()
                var trustErr: CFError?
                let isTrusted = SecTrustEvaluateWithError(trust, &trustErr)

                let certs = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
                let summaries = certs.map { (SecCertificateCopySubjectSummary($0) as String?) ?? "Certificate" }

                if let leaf = certs.first {
                    let der = SecCertificateCopyData(leaf) as Data
                    let digest = SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined(separator: ":")
                    let subject = (SecCertificateCopySubjectSummary(leaf) as String?) ?? host
                    let values = (SecCertificateCopyValues(leaf, [
                        kSecOIDX509V1ValidityNotBefore,
                        kSecOIDX509V1ValidityNotAfter,
                        kSecOIDX509V1IssuerName,
                        kSecOIDX509V1SerialNumber
                    ] as CFArray, nil) as? [CFString: Any]) ?? [:]

                    let validFrom = extractDate(from: values, key: kSecOIDX509V1ValidityNotBefore)
                    let validUntil = extractDate(from: values, key: kSecOIDX509V1ValidityNotAfter)
                    let issuer = extractIssuer(from: values) ?? (summaries.count > 1 ? summaries[1] : "Self-signed / Unknown")
                    let serial = extractString(from: values, key: kSecOIDX509V1SerialNumber) ?? "—"

                    gate.finishSuccess(TLSInfo(
                        subject: subject,
                        issuer: issuer,
                        serial: serial,
                        validFrom: validFrom,
                        validUntil: validUntil,
                        sha256: digest,
                        chain: summaries,
                        trusted: isTrusted
                    ), continuation: cont)
                }
                // Always allow inspection to complete even for expired/self-signed certs
                complete(true)
            }, queue)

            let params = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.cancel()
                    if !gate.hasFinished {
                        gate.finishFailure(SSLInspectorError.handshakeFailed("No certificate presented by server."), continuation: cont)
                    }
                case .failed(let err):
                    conn.cancel()
                    gate.finishFailure(SSLInspectorError.handshakeFailed(err.localizedDescription), continuation: cont)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 10) {
                conn.cancel()
                gate.finishFailure(SSLInspectorError.handshakeFailed("Timed out after 10 seconds."), continuation: cont)
            }
        }
    }

    private static func fetchHTTPHead(host: String, port: UInt16) async -> (statusCode: Int?, serverHeader: String?) {
        let portSuffix = port == 443 ? "" : ":\(port)"
        guard let url = URL(string: "https://\(host)\(portSuffix)/") else { return (nil, nil) }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 5
        guard let (_, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse else {
            return (nil, nil)
        }
        return (http.statusCode, http.value(forHTTPHeaderField: "Server"))
    }

    private static func extractDate(from dict: [CFString: Any], key: CFString) -> Date? {
        guard let entry = dict[key] as? [CFString: Any],
              let val = entry[kSecPropertyKeyValue] else { return nil }
        if let date = val as? Date { return date }
        if let num = val as? NSNumber {
            return Date(timeIntervalSinceReferenceDate: num.doubleValue)
        }
        return nil
    }

    private static func extractString(from dict: [CFString: Any], key: CFString) -> String? {
        guard let entry = dict[key] as? [CFString: Any],
              let val = entry[kSecPropertyKeyValue] else { return nil }
        return "\(val)"
    }

    private static func extractIssuer(from dict: [CFString: Any]) -> String? {
        guard let entry = dict[kSecOIDX509V1IssuerName] as? [CFString: Any],
              let items = entry[kSecPropertyKeyValue] as? [[CFString: Any]] else { return nil }
        var cn: String?
        var org: String?
        for item in items {
            let label = item[kSecPropertyKeyLabel] as? String ?? ""
            let val = item[kSecPropertyKeyValue] as? String ?? ""
            if label == (kSecOIDCommonName as String) { cn = val }
            if label == (kSecOIDOrganizationName as String) { org = val }
        }
        if let cn, let org, cn != org { return "\(cn) (\(org))" }
        return cn ?? org
    }

    public static func parseHostAndPort(_ raw: String, defaultPort: UInt16 = 443) -> (host: String, port: UInt16) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = s.range(of: "://") {
            s = String(s[range.upperBound...])
        }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let p = UInt16(parts[1]), p > 0 {
            return (parts[0], p)
        }
        return (s, defaultPort)
    }

    private final class SSLGate: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false

        var hasFinished: Bool {
            lock.lock()
            defer { lock.unlock() }
            return finished
        }

        func finishSuccess(_ value: TLSInfo, continuation: CheckedContinuation<TLSInfo, Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            lock.unlock()
            continuation.resume(returning: value)
        }

        func finishFailure(_ error: Error, continuation: CheckedContinuation<TLSInfo, Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            lock.unlock()
            continuation.resume(throwing: error)
        }
    }
}

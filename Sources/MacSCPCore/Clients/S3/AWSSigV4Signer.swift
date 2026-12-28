import CryptoKit
import Foundation

public struct AWSSigV4Signer: Sendable {
    public let accessKeyId: String
    public let secretAccessKey: String
    public let region: String
    public let service: String

    public init(accessKeyId: String, secretAccessKey: String, region: String, service: String = "s3") {
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
        self.region = region
        self.service = service
    }

    public func sign(
        request: URLRequest,
        payloadHash: String? = nil,
        date: Date = Date()
    ) -> URLRequest {
        var signed = request
        guard let url = request.url, let host = url.host else { return signed }

        let amzDate = Self.formatAMZDate(date)
        let dateStamp = Self.formatDateStamp(date)
        let bodyHash = payloadHash ?? Self.sha256Hex(request.httpBody ?? Data())

        let hostHeader: String
        if let port = url.port, port != 80 && port != 443 {
            hostHeader = "\(host):\(port)"
        } else {
            hostHeader = host
        }

        signed.setValue(hostHeader, forHTTPHeaderField: "Host")
        signed.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        signed.setValue(bodyHash, forHTTPHeaderField: "x-amz-content-sha256")

        let method = signed.httpMethod ?? "GET"
        let canonicalURI = Self.canonicalURI(from: url)
        let canonicalQuery = Self.canonicalQueryString(from: url)

        let allHeaders = signed.allHTTPHeaderFields ?? [:]
        let normalizedHeaders = allHeaders
            .map { ($0.key.lowercased(), $0.value.trimmingCharacters(in: .whitespaces)) }
            .sorted { $0.0 < $1.0 }

        let canonicalHeaders = normalizedHeaders
            .map { "\($0.0):\($0.1)\n" }
            .joined()
        let signedHeaders = normalizedHeaders
            .map { $0.0 }
            .joined(separator: ";")

        let canonicalRequest = [
            method,
            canonicalURI,
            canonicalQuery,
            canonicalHeaders,
            signedHeaders,
            bodyHash
        ].joined(separator: "\n")

        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            Self.sha256Hex(Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let kDate = Self.hmacSHA256(key: Data("AWS4\(secretAccessKey)".utf8), data: Data(dateStamp.utf8))
        let kRegion = Self.hmacSHA256(key: kDate, data: Data(region.utf8))
        let kService = Self.hmacSHA256(key: kRegion, data: Data(service.utf8))
        let kSigning = Self.hmacSHA256(key: kService, data: Data("aws4_request".utf8))
        let signature = Self.hmacSHA256(key: kSigning, data: Data(stringToSign.utf8)).map { String(format: "%02x", $0) }.joined()

        let authHeader = "AWS4-HMAC-SHA256 Credential=\(accessKeyId)/\(credentialScope), SignedHeaders=\(signedHeaders), Signature=\(signature)"
        signed.setValue(authHeader, forHTTPHeaderField: "Authorization")
        return signed
    }

    /// Generates a SigV4 query-string pre-signed GET URL valid for `expiresInSeconds` (max 604800 = 7 days).
    public func presignGET(
        url: URL,
        expiresInSeconds: Int = 3600,
        date: Date = Date()
    ) -> URL? {
        guard let host = url.host else { return nil }
        let clampedExpires = max(60, min(604_800, expiresInSeconds))
        let amzDate = Self.formatAMZDate(date)
        let dateStamp = Self.formatDateStamp(date)
        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let hostHeader: String
        if let port = url.port, port != 80 && port != 443 {
            hostHeader = "\(host):\(port)"
        } else {
            hostHeader = host
        }

        let canonicalURI = Self.canonicalURI(from: url)
        var queryPairs: [(String, String)] = [
            ("X-Amz-Algorithm", "AWS4-HMAC-SHA256"),
            ("X-Amz-Credential", "\(accessKeyId)/\(credentialScope)"),
            ("X-Amz-Date", amzDate),
            ("X-Amz-Expires", "\(clampedExpires)"),
            ("X-Amz-SignedHeaders", "host")
        ]
        queryPairs.sort { $0.0 < $1.0 }
        let canonicalQuery = queryPairs
            .map { "\(Self.awsPercentEncode($0.0))=\(Self.awsPercentEncode($0.1))" }
            .joined(separator: "&")

        let canonicalRequest = [
            "GET",
            canonicalURI,
            canonicalQuery,
            "host:\(hostHeader)\n",
            "host",
            "UNSIGNED-PAYLOAD"
        ].joined(separator: "\n")

        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            Self.sha256Hex(Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let kDate = Self.hmacSHA256(key: Data("AWS4\(secretAccessKey)".utf8), data: Data(dateStamp.utf8))
        let kRegion = Self.hmacSHA256(key: kDate, data: Data(region.utf8))
        let kService = Self.hmacSHA256(key: kRegion, data: Data(service.utf8))
        let kSigning = Self.hmacSHA256(key: kService, data: Data("aws4_request".utf8))
        let signature = Self.hmacSHA256(key: kSigning, data: Data(stringToSign.utf8))
            .map { String(format: "%02x", $0) }
            .joined()

        let base = url.absoluteString.split(separator: "?").first.map(String.init) ?? url.absoluteString
        return URL(string: "\(base)?\(canonicalQuery)&X-Amz-Signature=\(signature)")
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func hmacSHA256(key: Data, data: Data) -> Data {
        let symKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: symKey)
        return Data(mac)
    }

    private static func canonicalURI(from url: URL) -> String {
        let path = url.path
        if path.isEmpty { return "/" }
        return path
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { awsPercentEncode(String($0)) }
            .joined(separator: "/")
    }

    private static func canonicalQueryString(from url: URL) -> String {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems, !items.isEmpty else {
            return ""
        }
        let encodedPairs: [(String, String)] = items.map { item in
            (awsPercentEncode(item.name), awsPercentEncode(item.value ?? ""))
        }
        let sortedPairs = encodedPairs.sorted { lhs, rhs in
            if lhs.0 == rhs.0 {
                return lhs.1 < rhs.1
            }
            return lhs.0 < rhs.0
        }
        let queryParts: [String] = sortedPairs.map { pair in
            "\(pair.0)=\(pair.1)"
        }
        return queryParts.joined(separator: "&")
    }

    public static func awsPercentEncode(_ input: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input
    }

    private static func formatAMZDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return fmt.string(from: date)
    }

    private static func formatDateStamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMdd"
        return fmt.string(from: date)
    }
}

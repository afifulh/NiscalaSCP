import Foundation
import Testing
@testable import MacSCPCore

@Suite("AWS SigV4 Signer")
struct AWSSigV4SignerTests {
    @Test("Generates valid SigV4 headers and Authorization string")
    func sigV4SignatureGeneration() throws {
        let signer = AWSSigV4Signer(
            accessKeyId: "AKIAIOSFODNN7EXAMPLE",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
            region: "us-east-1",
            service: "s3"
        )

        var req = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!)
        req.httpMethod = "GET"

        let fixedDate = try #require(ISO8601DateFormatter().date(from: "2013-05-24T00:00:00Z"))
        let signed = signer.sign(request: req, date: fixedDate)

        #expect(signed.value(forHTTPHeaderField: "x-amz-date") == "20130524T000000Z")
        #expect(
            signed.value(forHTTPHeaderField: "x-amz-content-sha256")
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        let auth = signed.value(forHTTPHeaderField: "Authorization") ?? ""
        #expect(auth.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request"))
        #expect(auth.contains("SignedHeaders=host;x-amz-content-sha256;x-amz-date"))
        #expect(auth.contains("Signature="))
    }
}

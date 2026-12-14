import CryptoKit
import Foundation
import Security

public final class TLSSessionDelegate: NSObject, URLSessionDelegate, Sendable {
    public let policy: TLSPolicy

    public init(policy: TLSPolicy) {
        self.policy = policy
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        switch policy {
        case .systemTrust:
            completionHandler(.performDefaultHandling, nil)

        case .allowSelfSigned:
            completionHandler(.useCredential, URLCredential(trust: serverTrust))

        case .pinnedSHA256(let expectedFingerprint):
            let normalizedExpected = Self.normalizeFingerprint(expectedFingerprint)
            guard !normalizedExpected.isEmpty,
                  let leafCert = Self.leafCertificate(from: serverTrust) else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }

            let derData = SecCertificateCopyData(leafCert) as Data
            let digest = SHA256.hash(data: derData)
            let actual = digest.map { String(format: "%02x", $0) }.joined()

            if actual == normalizedExpected {
                completionHandler(.useCredential, URLCredential(trust: serverTrust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
    }

    public static func normalizeFingerprint(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func leafCertificate(from trust: SecTrust) -> SecCertificate? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate] else {
            return nil
        }
        return chain.first
    }
}

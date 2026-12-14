import CryptoKit
import Foundation
import Security

public final class TLSSessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    public let policy: TLSPolicy
    private let lock = NSLock()
    private var pinRejectedTaskIDs: Set<Int> = []
    private var untaggedPinRejectionCount: Int = 0

    public init(policy: TLSPolicy) {
        self.policy = policy
    }

    public func consumePinRejection(forTaskIdentifier taskID: Int) -> Bool {
        lock.withLock {
            if pinRejectedTaskIDs.remove(taskID) != nil {
                return true
            }
            if untaggedPinRejectionCount > 0 {
                untaggedPinRejectionCount -= 1
                return true
            }
            return false
        }
    }

    /// Non-consuming check used when multiple callbacks on the same WebSocket task (send + receive)
    /// may observe the same TLS pin cancellation concurrently. Call `clearPinRejection(forTaskIdentifier:)`
    /// once the task terminates.
    public func hasPinRejection(forTaskIdentifier taskID: Int) -> Bool {
        lock.withLock {
            pinRejectedTaskIDs.contains(taskID) || untaggedPinRejectionCount > 0
        }
    }

    public func clearPinRejection(forTaskIdentifier taskID: Int) {
        lock.withLock {
            if pinRejectedTaskIDs.remove(taskID) == nil && untaggedPinRejectionCount > 0 {
                untaggedPinRejectionCount -= 1
            }
        }
    }

    /// Exposed for unit testing session-level vs task-level pin rejection accounting.
    func recordPinRejectionForTesting(taskID: Int?) {
        markPinRejected(taskID: taskID)
    }

    private func markPinRejected(taskID: Int?) {
        lock.withLock {
            if let taskID {
                _ = pinRejectedTaskIDs.insert(taskID)
            } else {
                untaggedPinRejectionCount += 1
            }
        }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // Never follow HTTP redirects for JSON-RPC endpoints: a 307/308 redirect could replay
        // the POST body (including rpc-secret) or proxy auth headers across origins or onto plaintext HTTP.
        completionHandler(nil)
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, taskID: task.taskIdentifier, completionHandler: completionHandler)
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, taskID: nil, completionHandler: completionHandler)
    }

    private func handleChallenge(
        _ challenge: URLAuthenticationChallenge,
        taskID: Int?,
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
                markPinRejected(taskID: taskID)
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }

            let derData = SecCertificateCopyData(leafCert) as Data
            let digest = SHA256.hash(data: derData)
            let actual = digest.map { String(format: "%02x", $0) }.joined()

            if actual == normalizedExpected {
                completionHandler(.useCredential, URLCredential(trust: serverTrust))
            } else {
                markPinRejected(taskID: taskID)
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

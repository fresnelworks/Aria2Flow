import Foundation

public enum ActiveTransportKind: String, Codable, Sendable, Hashable {
    case http = "HTTP"
    case https = "HTTPS"
    case ws = "WS"
    case wss = "WSS"

    public var isSecure: Bool {
        self == .https || self == .wss
    }

    public var isWebSocket: Bool {
        self == .ws || self == .wss
    }
}

public struct ConnectionDiagnostics: Sendable, Equatable {
    public let version: String
    public let enabledFeatures: [String]
    public let transport: ActiveTransportKind
    public let latencyMs: Int
    public let fellBackFromWebSocket: Bool
    public let webSocketFallbackReason: String?
    public let detectedDownloadDir: String?
    public let resolvedRPCURL: String?

    public init(
        version: String,
        enabledFeatures: [String],
        transport: ActiveTransportKind,
        latencyMs: Int,
        fellBackFromWebSocket: Bool = false,
        webSocketFallbackReason: String? = nil,
        detectedDownloadDir: String? = nil,
        resolvedRPCURL: String? = nil
    ) {
        self.version = version
        self.enabledFeatures = enabledFeatures
        self.transport = transport
        self.latencyMs = latencyMs
        self.fellBackFromWebSocket = fellBackFromWebSocket
        self.webSocketFallbackReason = webSocketFallbackReason
        self.detectedDownloadDir = detectedDownloadDir
        self.resolvedRPCURL = resolvedRPCURL
    }
}

public enum Aria2Error: Error, Sendable, Equatable, LocalizedError {
    case invalidURL(String)
    case httpError(statusCode: Int, detail: String?)
    case tlsError(String)
    case connectionFailed(String)
    case timeout
    case webSocketUpgradeFailed(String)
    case unauthorizedSecret
    case rpcError(code: Int, message: String)
    case decodingError(String)
    case notConnected
    case invalidInput(String)
    case secretStoreError(String)
    case localDaemonError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let msg):
            return "Invalid server URL: \(msg)"
        case .httpError(let statusCode, let detail):
            let hint: String
            switch statusCode {
            case 401:
                hint = "Authentication required by proxy or server (check Proxy Auth or RPC secret)."
            case 403:
                hint = "Access forbidden by proxy or server (check Proxy Auth / custom headers)."
            case 404:
                hint = "Endpoint not found (check the RPC path, usually /jsonrpc)."
            case 502, 503, 504:
                hint = "Reverse proxy could not reach aria2c upstream."
            default:
                hint = detail ?? "Unexpected HTTP response."
            }
            return "HTTP \(statusCode): \(hint)"
        case .tlsError(let msg):
            return "TLS certificate error: \(msg). If using a self-signed certificate, adjust the server's TLS policy."
        case .connectionFailed(let msg):
            return "Connection failed: \(msg)"
        case .timeout:
            return "Request timed out while contacting aria2 server."
        case .webSocketUpgradeFailed(let msg):
            return "WebSocket upgrade failed (\(msg)). Try Auto or HTTPS transport."
        case .unauthorizedSecret:
            return "aria2 rejected the RPC secret (Unauthorized). Verify your RPC passphrase."
        case .rpcError(let code, let message):
            return "aria2 RPC error \(code): \(message)"
        case .decodingError(let msg):
            return "Invalid JSON-RPC response: \(msg)"
        case .notConnected:
            return "Not connected to an aria2 server."
        case .invalidInput(let msg):
            return msg
        case .secretStoreError(let msg):
            return "Keychain error: \(msg)"
        case .localDaemonError(let msg):
            return "Local aria2c error: \(msg)"
        }
    }

    public static func classifyURLError(_ error: URLError) -> Aria2Error {
        switch error.code {
        case .timedOut:
            return .timeout
        case .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired,
             .secureConnectionFailed:
            return .tlsError(error.localizedDescription)
        case .cannotFindHost, .dnsLookupFailed:
            return .connectionFailed("Host not found (\(error.localizedDescription))")
        case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
            return .connectionFailed(error.localizedDescription)
        default:
            return .connectionFailed(error.localizedDescription)
        }
    }
}

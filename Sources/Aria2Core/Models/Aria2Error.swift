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
    case localDaemonNotInstalled
    case localDaemonStartFailed(String)
    case localDaemonError(String)

    public var errorDescription: String? {
        localizedMessage(zh: false)
    }

    public func localizedMessage(zh: Bool) -> String {
        switch self {
        case .invalidURL(let msg):
            return zh ? "服务器地址无效：\(msg)" : "Invalid server URL: \(msg)"
        case .httpError(let statusCode, let detail):
            let hint: String
            switch statusCode {
            case 401:
                hint = zh
                    ? "代理或服务器需要身份验证（请检查代理认证或 RPC 密钥）。"
                    : "Authentication required by proxy or server (check Proxy Auth or RPC secret)."
            case 403:
                hint = zh
                    ? "代理或服务器拒绝访问（请检查代理认证或自定义请求头）。"
                    : "Access forbidden by proxy or server (check Proxy Auth / custom headers)."
            case 404:
                hint = zh
                    ? "未找到接口路径（请检查 RPC 路径，通常为 /jsonrpc）。"
                    : "Endpoint not found (check the RPC path, usually /jsonrpc)."
            case 502, 503, 504:
                hint = zh
                    ? "反向代理无法连接到后端 aria2c 服务。"
                    : "Reverse proxy could not reach aria2c upstream."
            default:
                hint = detail ?? (zh ? "服务器返回了异常 HTTP 状态码。" : "Unexpected HTTP response.")
            }
            return "HTTP \(statusCode): \(hint)"
        case .tlsError(let msg):
            return zh
                ? "TLS 证书错误：\(msg)。如使用自签名证书，请在手动模式调整 TLS 证书策略。"
                : "TLS certificate error: \(msg). If using a self-signed certificate, adjust the server's TLS policy."
        case .connectionFailed(let msg):
            return zh ? "连接失败：\(msg)" : "Connection failed: \(msg)"
        case .timeout:
            return zh ? "连接 aria2 服务器超时。" : "Request timed out while contacting aria2 server."
        case .webSocketUpgradeFailed(let msg):
            return zh
                ? "WebSocket 握手失败（\(msg)），请尝试自动或 HTTP/HTTPS 传输。"
                : "WebSocket upgrade failed (\(msg)). Try Auto or HTTPS transport."
        case .unauthorizedSecret:
            return zh
                ? "aria2 拒绝了 RPC 密钥（Unauthorized），请核对密钥是否正确。"
                : "aria2 rejected the RPC secret (Unauthorized). Verify your RPC passphrase."
        case .rpcError(let code, let message):
            return zh ? "aria2 RPC 错误 \(code)：\(message)" : "aria2 RPC error \(code): \(message)"
        case .decodingError(let msg):
            return zh ? "JSON-RPC 响应解析失败：\(msg)" : "Invalid JSON-RPC response: \(msg)"
        case .notConnected:
            return zh ? "尚未连接到 aria2 服务器。" : "Not connected to an aria2 server."
        case .invalidInput(let msg):
            return msg
        case .secretStoreError(let msg):
            return zh ? "凭据存储错误：\(msg)" : "Credential store error: \(msg)"
        case .localDaemonNotInstalled:
            return zh
                ? "未检测到本地 aria2c 引擎。请连接远程 aria2 服务器，或先安装本地 aria2（brew install aria2）。"
                : "Local aria2c engine is not installed. Connect to a remote aria2 server, or install aria2 locally (brew install aria2)."
        case .localDaemonStartFailed(let msg):
            return zh ? "启动本地 aria2c 失败：\(msg)" : "Failed to start aria2c: \(msg)"
        case .localDaemonError(let msg):
            return zh ? "本地 aria2c 错误：\(msg)" : "Local aria2c error: \(msg)"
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

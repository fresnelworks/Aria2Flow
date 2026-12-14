import Foundation

public enum TransportPreference: String, Codable, CaseIterable, Sendable, Hashable {
    case auto
    case http
    case webSocket

    public var labelEN: String {
        switch self {
        case .auto: return "Auto (WSS → HTTPS)"
        case .http: return "HTTP / HTTPS"
        case .webSocket: return "WebSocket (WS / WSS)"
        }
    }

    public var labelZH: String {
        switch self {
        case .auto: return "自动 (WSS → HTTPS)"
        case .http: return "HTTP / HTTPS"
        case .webSocket: return "WebSocket (WS / WSS)"
        }
    }
}

public enum ProxyAuthKind: String, Codable, CaseIterable, Sendable, Hashable {
    case none
    case basic
    case bearer
    case customHeaders
}

public enum TLSPolicy: Codable, Sendable, Hashable {
    case systemTrust
    case allowSelfSigned
    case pinnedSHA256(String)

    public var kindKey: String {
        switch self {
        case .systemTrust: return "systemTrust"
        case .allowSelfSigned: return "allowSelfSigned"
        case .pinnedSHA256: return "pinnedSHA256"
        }
    }
}

public struct HTTPHeaderPair: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var value: String

    public init(id: UUID = UUID(), name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

/// Sensitive credentials stored in macOS Keychain (never serialized into profiles JSON).
public struct ServerSecrets: Codable, Sendable, Equatable {
    public var rpcSecret: String
    public var proxyPasswordOrToken: String
    public var customHeaders: [HTTPHeaderPair]

    public init(
        rpcSecret: String = "",
        proxyPasswordOrToken: String = "",
        customHeaders: [HTTPHeaderPair] = []
    ) {
        self.rpcSecret = rpcSecret
        self.proxyPasswordOrToken = proxyPasswordOrToken
        self.customHeaders = customHeaders
    }

    public var isEmpty: Bool {
        rpcSecret.isEmpty && proxyPasswordOrToken.isEmpty && customHeaders.isEmpty
    }
}

/// Non-secret server profile metadata persisted on disk.
public struct ServerProfile: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var rpcURLString: String
    public var transport: TransportPreference
    public var proxyAuthKind: ProxyAuthKind
    public var proxyUsername: String
    public var tlsPolicy: TLSPolicy
    public var defaultDownloadDir: String
    public var localMountPath: String
    public var isLocalManaged: Bool
    public var refreshIntervalSeconds: Double
    public var timeoutSeconds: Double
    public var waitingLimit: Int
    public var stoppedLimit: Int
    public var hideMetadata: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        rpcURLString: String,
        transport: TransportPreference = .auto,
        proxyAuthKind: ProxyAuthKind = .none,
        proxyUsername: String = "",
        tlsPolicy: TLSPolicy = .systemTrust,
        defaultDownloadDir: String = "",
        localMountPath: String = "",
        isLocalManaged: Bool = false,
        refreshIntervalSeconds: Double = 1.0,
        timeoutSeconds: Double = 8.0,
        waitingLimit: Int = 200,
        stoppedLimit: Int = 200,
        hideMetadata: Bool = true
    ) {
        self.id = id
        self.name = name
        self.rpcURLString = rpcURLString
        self.transport = transport
        self.proxyAuthKind = proxyAuthKind
        self.proxyUsername = proxyUsername
        self.tlsPolicy = tlsPolicy
        self.defaultDownloadDir = defaultDownloadDir
        self.localMountPath = localMountPath
        self.isLocalManaged = isLocalManaged
        self.refreshIntervalSeconds = max(0.3, refreshIntervalSeconds)
        self.timeoutSeconds = max(1.0, timeoutSeconds)
        self.waitingLimit = max(0, waitingLimit)
        self.stoppedLimit = max(0, stoppedLimit)
        self.hideMetadata = hideMetadata
    }

    public var isLoopback: Bool {
        guard let endpoints = try? RPCURLBuilder.build(from: rpcURLString),
              let host = endpoints.httpURL.host?.lowercased() else {
            return false
        }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    /// Maps a remote aria2 file path to a local macOS URL using `defaultDownloadDir` as the mount root
    /// (preserving per-task subdirectories), falling back to `taskDir` only when `defaultDownloadDir` is empty.
    public func localFileURL(forRemotePath remotePath: String, taskDir: String) -> URL? {
        let trimmedDefault = defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let remoteBaseDir = trimmedDefault.isEmpty ? taskDir : trimmedDefault
        return ByteFormatting.mapToLocalURL(
            remoteFilePath: remotePath,
            remoteBaseDir: remoteBaseDir,
            localMountPath: localMountPath,
            isLoopback: isLoopback
        )
    }

    public static func defaultLocal() -> ServerProfile {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? (NSHomeDirectory() + "/Downloads")
        return ServerProfile(
            name: "Local aria2c",
            rpcURLString: "http://127.0.0.1:6800/jsonrpc",
            transport: .auto,
            defaultDownloadDir: downloads,
            isLocalManaged: true
        )
    }

    public static func templateRemoteHTTPS() -> ServerProfile {
        ServerProfile(
            name: "Remote HTTPS Server",
            rpcURLString: "https://aria2.example.com/jsonrpc",
            transport: .auto,
            proxyAuthKind: .none,
            tlsPolicy: .systemTrust,
            defaultDownloadDir: "",
            localMountPath: "",
            isLocalManaged: false
        )
    }
}

public struct ResolvedServerConfig: Sendable {
    public let profile: ServerProfile
    public let secrets: ServerSecrets

    public init(profile: ServerProfile, secrets: ServerSecrets = ServerSecrets()) {
        self.profile = profile
        self.secrets = secrets
    }

    public func authorizationHeaders() -> [String: String] {
        var headers: [String: String] = [:]
        switch profile.proxyAuthKind {
        case .none:
            break
        case .basic:
            let raw = "\(profile.proxyUsername):\(secrets.proxyPasswordOrToken)"
            if let data = raw.data(using: .utf8) {
                headers["Authorization"] = "Basic \(data.base64EncodedString())"
            }
        case .bearer:
            let token = secrets.proxyPasswordOrToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty {
                headers["Authorization"] = "Bearer \(token)"
            }
        case .customHeaders:
            for pair in secrets.customHeaders {
                let key = pair.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    headers[key] = pair.value
                }
            }
        }
        return headers
    }
}

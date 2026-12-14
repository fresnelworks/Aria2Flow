import Foundation

public struct RPCEndpoints: Sendable, Equatable {
    public let httpURL: URL
    public let webSocketURL: URL
    public let isSecure: Bool

    public var httpTransportKind: ActiveTransportKind {
        isSecure ? .https : .http
    }

    public var webSocketTransportKind: ActiveTransportKind {
        isSecure ? .wss : .ws
    }
}

public struct SmartServerInput: Sendable, Equatable {
    public let cleanRPCURL: String
    /// Clean address with embedded credentials stripped while preserving schemeless input
    /// so `Aria2Client.autoDetect` can still probe HTTPS and HTTP candidates.
    public let cleanAddress: String
    public let suggestedName: String
    public let extractedRPCSecret: String?
    public let extractedBasicUsername: String?
    public let extractedBasicPassword: String?
    public let preferredTransport: TransportPreference
    public let hadExplicitScheme: Bool
}

public enum RPCURLBuilder {
    /// Smartly inspects any pasted server string (full URL, ws/wss/http/https, bare host[:port],
    /// or URLs containing `token:<secret>@` or `user:pass@`) and extracts clean parameters.
    public static func parseSmartInput(_ raw: String) -> SmartServerInput? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let hadExplicitScheme = trimmed.contains("://")
        let candidate = hadExplicitScheme ? trimmed : "https://" + trimmed
        guard let comps = URLComponents(string: candidate),
              let host = comps.host, !host.isEmpty else {
            return nil
        }

        let schemeLower = (comps.scheme ?? "https").lowercased()
        let preferredTransport: TransportPreference
        switch schemeLower {
        case "ws", "wss":
            preferredTransport = .auto
        case "http", "https":
            preferredTransport = .auto
        default:
            return nil
        }

        var extractedRPCSecret: String?
        var extractedBasicUser: String?
        var extractedBasicPass: String?

        if let user = comps.user, !user.isEmpty {
            if user.lowercased() == "token", let pass = comps.password, !pass.isEmpty {
                extractedRPCSecret = pass
            } else {
                extractedBasicUser = user
                extractedBasicPass = comps.password
            }
        }

        guard let endpoints = try? build(from: candidate) else { return nil }
        let cleanURL = (schemeLower == "ws" || schemeLower == "wss")
            ? endpoints.webSocketURL.absoluteString
            : endpoints.httpURL.absoluteString

        let cleanAddress: String
        if hadExplicitScheme {
            cleanAddress = cleanURL
        } else {
            let formattedHost = (host.contains(":") && !(host.hasPrefix("[") && host.hasSuffix("]"))) ? "[\(host)]" : host
            let portPart = comps.port.map { ":\($0)" } ?? ""
            let pathPart = comps.percentEncodedPath
            let queryPart = comps.percentEncodedQuery.map { "?\($0)" } ?? ""
            cleanAddress = "\(formattedHost)\(portPart)\(pathPart)\(queryPart)"
        }

        return SmartServerInput(
            cleanRPCURL: cleanURL,
            cleanAddress: cleanAddress,
            suggestedName: host,
            extractedRPCSecret: extractedRPCSecret,
            extractedBasicUsername: extractedBasicUser,
            extractedBasicPassword: extractedBasicPass,
            preferredTransport: preferredTransport,
            hadExplicitScheme: hadExplicitScheme
        )
    }

    /// Parses a user-supplied aria2 RPC URL (http/https/ws/wss or bare host:port)
    /// and returns clean HTTP(S) and WS(S) endpoints without embedding rpc-secret in URL userinfo.
    public static func build(from raw: String) throws -> RPCEndpoints {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Aria2Error.invalidURL("URL cannot be empty.")
        }

        if !trimmed.contains("://") {
            trimmed = "http://" + trimmed
        }

        guard var components = URLComponents(string: trimmed) else {
            throw Aria2Error.invalidURL("Malformed URL syntax.")
        }

        let scheme = (components.scheme ?? "").lowercased()
        let isSecure: Bool
        switch scheme {
        case "http", "ws":
            isSecure = false
        case "https", "wss":
            isSecure = true
        default:
            throw Aria2Error.invalidURL("Unsupported scheme '\(scheme)'. Use http, https, ws, or wss.")
        }

        guard let host = components.host, !host.isEmpty else {
            throw Aria2Error.invalidURL("Host is missing.")
        }

        // Normalize path: default to /jsonrpc when omitted or root-only
        var path = components.path
        if path.isEmpty || path == "/" {
            path = "/jsonrpc"
        } else {
            while path.hasPrefix("//") {
                path.removeFirst()
            }
            if !path.hasPrefix("/") {
                path = "/" + path
            }
        }
        components.path = path

        // Strip any accidental credentials from URL userinfo (secrets belong in JSON-RPC params or Authorization header)
        components.user = nil
        components.password = nil

        var httpComponents = components
        httpComponents.scheme = isSecure ? "https" : "http"

        var wsComponents = components
        wsComponents.scheme = isSecure ? "wss" : "ws"

        guard let httpURL = httpComponents.url, let wsURL = wsComponents.url else {
            throw Aria2Error.invalidURL("Could not construct valid HTTP/WebSocket URLs.")
        }

        return RPCEndpoints(httpURL: httpURL, webSocketURL: wsURL, isSecure: isSecure)
    }

    /// Validates and percent-encodes non-ASCII bytes in download URIs (supporting UTF-8 / CJK paths & magnet links).
    public static func normalizeDownloadURI(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Aria2Error.invalidInput("Download URL cannot be empty.")
        }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("magnet:?") {
            return escapeNonASCII(trimmed)
        }

        let escaped = escapeNonASCII(trimmed)
        guard let url = URL(string: escaped),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "ftp", "sftp"].contains(scheme),
              let host = url.host, !host.isEmpty else {
            throw Aria2Error.invalidInput("URL must start with http://, https://, ftp://, sftp://, or magnet:?")
        }
        return escaped
    }

    /// Escapes only spaces, control chars, and non-ASCII bytes without double-encoding existing `%XX` sequences.
    public static func escapeNonASCII(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.utf8.count)
        for scalar in input.unicodeScalars {
            if scalar.value >= 0x21 && scalar.value <= 0x7E {
                result.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 {
                    result += String(format: "%%%02X", byte)
                }
            }
        }
        return result
    }
}

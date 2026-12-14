import Foundation

public protocol Aria2Transport: Sendable {
    var kind: ActiveTransportKind { get }
    func send(method: String, params: [JSONValue]) async throws -> JSONValue
    func close() async
}

enum JSONRPCEncoder {
    struct Request: Encodable {
        let jsonrpc: String = "2.0"
        let id: String
        let method: String
        let params: [JSONValue]
    }

    struct Response: Decodable {
        let id: JSONValue?
        let result: JSONValue?
        let error: RPCErrorBody?
    }

    struct RPCErrorBody: Decodable {
        let code: Int
        let message: String
    }

    static func prepareParams(method: String, params: [JSONValue], rpcSecret: String) -> [JSONValue] {
        let secret = rpcSecret
        guard !secret.isEmpty else { return params }
        let tokenParam = JSONValue.string("token:\(secret)")

        if method == "system.multicall" {
            // Inject token into each individual call inside system.multicall's outer array
            guard let calls = params.first?.arrayValue else { return params }
            let updatedCalls: [JSONValue] = calls.map { entry in
                guard var obj = entry.objectValue else { return entry }
                var subParams = obj["params"]?.arrayValue ?? []
                subParams.insert(tokenParam, at: 0)
                obj["params"] = .array(subParams)
                return .object(obj)
            }
            return [.array(updatedCalls)]
        }

        var copy = params
        copy.insert(tokenParam, at: 0)
        return copy
    }

    static func encodeRequest(id: String, method: String, params: [JSONValue], rpcSecret: String) throws -> Data {
        let prepared = prepareParams(method: method, params: params, rpcSecret: rpcSecret)
        let dict: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": prepared.map { $0.toFoundation() }
        ]
        return try JSONSerialization.data(withJSONObject: dict, options: [])
    }

    static func decodeResponse(_ data: Data) throws -> JSONValue {
        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            let preview = String(data: data.prefix(240), encoding: .utf8) ?? "<binary>"
            throw Aria2Error.decodingError("\(error.localizedDescription) (body: \(preview))")
        }

        guard let root = rawObject as? [String: Any] else {
            let preview = String(data: data.prefix(240), encoding: .utf8) ?? "<binary>"
            throw Aria2Error.decodingError("Expected JSON-RPC object (body: \(preview))")
        }

        if let errDict = root["error"] as? [String: Any] {
            let code = (errDict["code"] as? NSNumber)?.intValue ?? -1
            let message = (errDict["message"] as? String) ?? "RPC error"
            if code == 1 && message.lowercased().contains("unauthorized") {
                throw Aria2Error.unauthorizedSecret
            }
            throw Aria2Error.rpcError(code: code, message: message)
        }

        guard let result = root["result"] else {
            return .null
        }
        return JSONValue.fromFoundation(result)
    }
}

public final class HTTPJSONRPCTransport: Aria2Transport, @unchecked Sendable {
    public let kind: ActiveTransportKind
    private let url: URL
    private let rpcSecret: String
    private let headers: [String: String]
    private let timeout: TimeInterval
    private let session: URLSession
    private let delegate: TLSSessionDelegate

    public init(
        endpoints: RPCEndpoints,
        config: ResolvedServerConfig,
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    ) {
        self.kind = endpoints.httpTransportKind
        self.url = endpoints.httpURL
        self.rpcSecret = config.secrets.rpcSecret
        self.headers = config.authorizationHeaders()
        self.timeout = config.profile.timeoutSeconds

        let cfg = (sessionConfiguration.copy() as? URLSessionConfiguration) ?? .ephemeral
        cfg.timeoutIntervalForRequest = config.profile.timeoutSeconds
        cfg.timeoutIntervalForResource = max(config.profile.timeoutSeconds * 2, 15)
        cfg.httpShouldSetCookies = false

        let tlsDelegate = TLSSessionDelegate(policy: config.profile.tlsPolicy)
        self.delegate = tlsDelegate
        self.session = URLSession(configuration: cfg, delegate: tlsDelegate, delegateQueue: nil)
    }

    public func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        let payload = try JSONRPCEncoder.encodeRequest(
            id: UUID().uuidString,
            method: method,
            params: params,
            rpcSecret: rpcSecret
        )

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            throw Aria2Error.classifyURLError(urlError)
        } catch {
            throw Aria2Error.connectionFailed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw Aria2Error.connectionFailed("Non-HTTP response received.")
        }

        // aria2 returns HTTP 400 with a JSON-RPC error payload (e.g., Unauthorized) in some versions.
        if !(200...299).contains(http.statusCode) {
            if let decoded = try? JSONDecoder().decode(JSONRPCEncoder.Response.self, from: data),
               let rpcErr = decoded.error {
                if rpcErr.code == 1 && rpcErr.message.lowercased().contains("unauthorized") {
                    throw Aria2Error.unauthorizedSecret
                }
                throw Aria2Error.rpcError(code: rpcErr.code, message: rpcErr.message)
            }
            let detail = String(data: data.prefix(200), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw Aria2Error.httpError(statusCode: http.statusCode, detail: detail?.isEmpty == true ? nil : detail)
        }

        return try JSONRPCEncoder.decodeResponse(data)
    }

    public func close() async {
        session.invalidateAndCancel()
    }
}

public actor WebSocketJSONRPCTransport: Aria2Transport {
    public nonisolated let kind: ActiveTransportKind
    private let url: URL
    private let rpcSecret: String
    private let headers: [String: String]
    private let timeout: TimeInterval
    private let session: URLSession
    private let delegate: TLSSessionDelegate

    private var task: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<Data, Error>] = [:]
    private var notificationHandler: (@Sendable (String, String) -> Void)?

    public init(
        endpoints: RPCEndpoints,
        config: ResolvedServerConfig,
        sessionConfiguration: URLSessionConfiguration = .ephemeral,
        onNotification: (@Sendable (String, String) -> Void)? = nil
    ) {
        self.kind = endpoints.webSocketTransportKind
        self.url = endpoints.webSocketURL
        self.rpcSecret = config.secrets.rpcSecret
        self.headers = config.authorizationHeaders()
        self.timeout = config.profile.timeoutSeconds
        self.notificationHandler = onNotification

        let cfg = (sessionConfiguration.copy() as? URLSessionConfiguration) ?? .ephemeral
        cfg.timeoutIntervalForRequest = config.profile.timeoutSeconds
        cfg.httpShouldSetCookies = false

        let tlsDelegate = TLSSessionDelegate(policy: config.profile.tlsPolicy)
        self.delegate = tlsDelegate
        self.session = URLSession(configuration: cfg, delegate: tlsDelegate, delegateQueue: nil)
    }

    private func ensureConnected() -> URLSessionWebSocketTask {
        if let existing = task, existing.state == .running {
            return existing
        }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let wsTask = session.webSocketTask(with: request)
        wsTask.maximumMessageSize = 16 * 1024 * 1024
        wsTask.resume()
        self.task = wsTask

        receiveLoopTask?.cancel()
        receiveLoopTask = Task { [weak self] in
            await self?.runReceiveLoop(wsTask)
        }

        return wsTask
    }

    private func runReceiveLoop(_ wsTask: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await wsTask.receive()
                let data: Data
                switch message {
                case .string(let text):
                    data = Data(text.utf8)
                case .data(let raw):
                    data = raw
                @unknown default:
                    continue
                }
                handleIncoming(data)
            } catch {
                let mapped: Aria2Error
                if let urlErr = error as? URLError {
                    let base = Aria2Error.classifyURLError(urlErr)
                    if case .tlsError = base {
                        mapped = base
                    } else {
                        mapped = .webSocketUpgradeFailed(urlErr.localizedDescription)
                    }
                } else {
                    mapped = .webSocketUpgradeFailed(error.localizedDescription)
                }
                failAllPending(with: mapped)
                if self.task === wsTask {
                    self.task = nil
                }
                return
            }
        }
    }

    private func handleIncoming(_ data: Data) {
        guard let envelope = try? JSONDecoder().decode(JSONValue.self, from: data),
              let obj = envelope.objectValue else {
            return
        }

        if let id = obj["id"]?.stringValue, let cont = pending.removeValue(forKey: id) {
            cont.resume(returning: data)
            return
        }

        // Push notification from aria2 (e.g. aria2.onDownloadComplete)
        if let method = obj["method"]?.stringValue,
           let gid = obj["params"]?.arrayValue?.first?["gid"]?.stringValue {
            notificationHandler?(method, gid)
        }
    }

    private func failAllPending(with error: Error) {
        let waiters = pending
        pending.removeAll()
        for (_, cont) in waiters {
            cont.resume(throwing: error)
        }
    }

    private func failPending(id: String, with error: Error) {
        if let cont = pending.removeValue(forKey: id) {
            cont.resume(throwing: error)
        }
    }

    public func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        let id = UUID().uuidString
        let payload = try JSONRPCEncoder.encodeRequest(
            id: id,
            method: method,
            params: params,
            rpcSecret: rpcSecret
        )
        guard let jsonString = String(data: payload, encoding: .utf8) else {
            throw Aria2Error.decodingError("Failed to encode UTF-8 JSON-RPC request.")
        }

        let wsTask = ensureConnected()

        let timeoutNanos = UInt64(max(1.0, timeout) * 1_000_000_000)
        let timeoutWatcher = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNanos)
            await self?.failPending(id: id, with: Aria2Error.timeout)
        }
        defer { timeoutWatcher.cancel() }

        let responseData: Data = try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            wsTask.send(.string(jsonString)) { [weak self] sendError in
                if let sendError {
                    let mapped: Aria2Error
                    if let urlErr = sendError as? URLError {
                        mapped = .webSocketUpgradeFailed(urlErr.localizedDescription)
                    } else {
                        mapped = .webSocketUpgradeFailed(sendError.localizedDescription)
                    }
                    Task {
                        await self?.failPending(id: id, with: mapped)
                    }
                }
            }
        }

        return try JSONRPCEncoder.decodeResponse(responseData)
    }

    public func close() async {
        receiveLoopTask?.cancel()
        receiveLoopTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failAllPending(with: Aria2Error.notConnected)
        session.invalidateAndCancel()
    }
}

/// Manages `.auto` (WS/WSS with transparent fallback to HTTP/HTTPS), `.http`, or `.webSocket`.
public actor AutoAria2Transport {
    private let preference: TransportPreference
    private let httpTransport: any Aria2Transport
    private let wsTransport: any Aria2Transport

    private var activeMode: Mode
    public private(set) var fellBackFromWebSocket: Bool = false
    public private(set) var fallbackReason: String?

    private enum Mode {
        case http
        case webSocket
    }

    public init(
        preference: TransportPreference,
        httpTransport: any Aria2Transport,
        wsTransport: any Aria2Transport
    ) {
        self.preference = preference
        self.httpTransport = httpTransport
        self.wsTransport = wsTransport
        switch preference {
        case .http:
            self.activeMode = .http
        case .webSocket, .auto:
            self.activeMode = .webSocket
        }
    }

    public var activeTransportKind: ActiveTransportKind {
        switch activeMode {
        case .http: return httpTransport.kind
        case .webSocket: return wsTransport.kind
        }
    }

    public func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        switch preference {
        case .http:
            return try await httpTransport.send(method: method, params: params)

        case .webSocket:
            return try await wsTransport.send(method: method, params: params)

        case .auto:
            if activeMode == .http {
                return try await httpTransport.send(method: method, params: params)
            }

            do {
                return try await wsTransport.send(method: method, params: params)
            } catch let err as Aria2Error {
                // Only fall back to HTTP on transport/WebSocket-upgrade issues — not on bad RPC secret or TLS error
                switch err {
                case .unauthorizedSecret, .rpcError, .tlsError:
                    throw err
                default:
                    fellBackFromWebSocket = true
                    fallbackReason = err.localizedDescription
                    activeMode = .http
                    return try await httpTransport.send(method: method, params: params)
                }
            } catch {
                fellBackFromWebSocket = true
                fallbackReason = error.localizedDescription
                activeMode = .http
                return try await httpTransport.send(method: method, params: params)
            }
        }
    }

    public func close() async {
        await wsTransport.close()
        await httpTransport.close()
    }
}

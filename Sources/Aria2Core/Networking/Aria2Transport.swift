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
    private let stateLock = NSLock()
    private var isClosed = false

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
            (data, response) = try await performDataRequest(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let ariaErr as Aria2Error {
            throw ariaErr
        } catch let urlError as URLError {
            if urlError.code == .cancelled && (isClosedLocked() || Task.isCancelled) {
                throw CancellationError()
            }
            throw Aria2Error.classifyURLError(urlError)
        } catch {
            throw Aria2Error.connectionFailed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw Aria2Error.connectionFailed("Non-HTTP response received.")
        }

        // aria2 returns HTTP 400 with a JSON-RPC error payload (e.g., Unauthorized) in some versions.
        if !(200...299).contains(http.statusCode) {
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errDict = root["error"] as? [String: Any] {
                let code = (errDict["code"] as? NSNumber)?.intValue ?? -1
                let message = (errDict["message"] as? String) ?? "RPC error"
                if code == 1 && message.lowercased().contains("unauthorized") {
                    throw Aria2Error.unauthorizedSecret
                }
                throw Aria2Error.rpcError(code: code, message: message)
            }
            let detail = String(data: data.prefix(200), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw Aria2Error.httpError(statusCode: http.statusCode, detail: detail?.isEmpty == true ? nil : detail)
        }

        return try JSONRPCEncoder.decodeResponse(data)
    }

    /// Creates and resumes the `URLSessionDataTask` under `stateLock` so `close()` can never
    /// invalidate `session` concurrently with task creation (which throws an uncaught CFNetwork exception).
    private func performDataRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        final class TaskHolder: @unchecked Sendable {
            private let lock = NSLock()
            private var task: URLSessionDataTask?
            private var taskID: Int = -1
            private var cancelled = false

            var wasCancelled: Bool {
                lock.withLock { cancelled }
            }

            var taskIdentifier: Int {
                lock.withLock { taskID }
            }

            func set(_ t: URLSessionDataTask) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                task = t
                taskID = t.taskIdentifier
                if cancelled {
                    t.cancel()
                    return false
                }
                return true
            }

            func cancel() {
                lock.lock()
                cancelled = true
                let t = task
                lock.unlock()
                t?.cancel()
            }
        }

        let holder = TaskHolder()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                stateLock.lock()
                if isClosed || Task.isCancelled || holder.wasCancelled {
                    stateLock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let dataTask = session.dataTask(with: request) { [weak self] data, response, error in
                    if let error {
                        if let urlErr = error as? URLError, urlErr.code == .cancelled {
                            if holder.wasCancelled || (self?.isClosedLocked() ?? false) {
                                continuation.resume(throwing: CancellationError())
                                return
                            }
                            let taskID = holder.taskIdentifier
                            if self?.delegate.consumePinRejection(forTaskIdentifier: taskID) == true {
                                continuation.resume(throwing: Aria2Error.tlsError("TLS certificate SHA-256 fingerprint mismatch."))
                                return
                            }
                        }
                        continuation.resume(throwing: error)
                    } else if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: Aria2Error.connectionFailed("Empty HTTP response."))
                    }
                }
                if holder.set(dataTask) {
                    dataTask.resume()
                }
                stateLock.unlock()
            }
        } onCancel: {
            holder.cancel()
        }
    }

    private func isClosedLocked() -> Bool {
        stateLock.withLock { isClosed }
    }

    public func close() async {
        closeSync()
    }

    private func closeSync() {
        stateLock.withLock {
            guard !isClosed else { return }
            isClosed = true
            session.invalidateAndCancel()
        }
    }

    deinit {
        closeSync()
    }
}

public actor WebSocketJSONRPCTransport: Aria2Transport {
    private struct PendingRequest {
        let taskID: ObjectIdentifier
        let continuation: CheckedContinuation<Data, Error>
        var timeoutTask: Task<Void, Never>?
    }

    public nonisolated let kind: ActiveTransportKind
    private let url: URL
    private let rpcSecret: String
    private let headers: [String: String]
    private let timeout: TimeInterval
    private let session: URLSession
    private let delegate: TLSSessionDelegate

    private var isClosed: Bool = false
    private var task: URLSessionWebSocketTask?
    private var detachedTasks: [ObjectIdentifier: URLSessionWebSocketTask] = [:]
    private var receiveLoopTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var pending: [String: PendingRequest] = [:]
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

    deinit {
        session.invalidateAndCancel()
    }

    private func classifyWebSocketError(_ error: Error, taskIdentifier: Int, clearRejection: Bool) -> Error {
        if let urlErr = error as? URLError {
            if urlErr.code == .cancelled {
                if isClosed {
                    if clearRejection {
                        delegate.clearPinRejection(forTaskIdentifier: taskIdentifier)
                    }
                    return CancellationError()
                }
                let wasPinRejected = clearRejection
                    ? delegate.consumePinRejection(forTaskIdentifier: taskIdentifier)
                    : delegate.hasPinRejection(forTaskIdentifier: taskIdentifier)
                if wasPinRejected {
                    return Aria2Error.tlsError("TLS certificate SHA-256 fingerprint mismatch.")
                }
            }
            let base = Aria2Error.classifyURLError(urlErr)
            if case .tlsError = base {
                return base
            }
            return Aria2Error.webSocketUpgradeFailed(urlErr.localizedDescription)
        }
        return Aria2Error.webSocketUpgradeFailed(error.localizedDescription)
    }

    private func ensureConnected() throws -> URLSessionWebSocketTask {
        guard !isClosed && !Task.isCancelled else {
            throw CancellationError()
        }
        if let existing = task, existing.state == .running {
            return existing
        }

        if let stale = task {
            let staleID = ObjectIdentifier(stale)
            self.task = nil
            receiveLoopTasks.removeValue(forKey: staleID)?.cancel()
            stale.cancel(with: .goingAway, reason: nil)
            failPending(forTaskID: staleID, with: Aria2Error.webSocketUpgradeFailed("WebSocket connection closed."))
        }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let wsTask = session.webSocketTask(with: request)
        wsTask.maximumMessageSize = 16 * 1024 * 1024
        wsTask.resume()
        self.task = wsTask

        let wsTaskID = ObjectIdentifier(wsTask)
        receiveLoopTasks[wsTaskID] = Task { [weak self] in
            await self?.runReceiveLoop(wsTask)
        }

        return wsTask
    }

    private func cleanupDetachedTaskIfIdle(_ taskID: ObjectIdentifier) {
        guard detachedTasks[taskID] != nil else { return }
        let hasRemaining = pending.values.contains { $0.taskID == taskID }
        if !hasRemaining {
            receiveLoopTasks.removeValue(forKey: taskID)?.cancel()
            detachedTasks.removeValue(forKey: taskID)?.cancel(with: .goingAway, reason: nil)
        }
    }

    private func runReceiveLoop(_ wsTask: URLSessionWebSocketTask) async {
        let wsTaskID = ObjectIdentifier(wsTask)
        defer {
            receiveLoopTasks.removeValue(forKey: wsTaskID)
            detachedTasks.removeValue(forKey: wsTaskID)
        }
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
                let mapped = classifyWebSocketError(error, taskIdentifier: wsTask.taskIdentifier, clearRejection: true)
                // Only fail pending requests associated with this specific wsTask
                failPending(forTaskID: wsTaskID, with: mapped)
                if self.task === wsTask {
                    self.task = nil
                }
                return
            }
        }
    }

    private func handleIncoming(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if let id = obj["id"] as? String, let req = pending.removeValue(forKey: id) {
            req.timeoutTask?.cancel()
            req.continuation.resume(returning: data)
            cleanupDetachedTaskIfIdle(req.taskID)
            return
        }

        // Push notification from aria2 (e.g. aria2.onDownloadComplete)
        if let method = obj["method"] as? String,
           let params = obj["params"] as? [[String: Any]],
           let gid = params.first?["gid"] as? String {
            notificationHandler?(method, gid)
        }
    }

    private func failAllPending(with error: Error) {
        let waiters = pending
        pending.removeAll()
        for (_, req) in waiters {
            req.timeoutTask?.cancel()
            req.continuation.resume(throwing: error)
        }
    }

    private func failPending(forTaskID taskID: ObjectIdentifier, with error: Error) {
        let matchingKeys = pending.compactMap { key, req in
            req.taskID == taskID ? key : nil
        }
        for key in matchingKeys {
            if let req = pending.removeValue(forKey: key) {
                req.timeoutTask?.cancel()
                req.continuation.resume(throwing: error)
            }
        }
        cleanupDetachedTaskIfIdle(taskID)
    }

    private func failPending(id: String, with error: Error) {
        if let req = pending.removeValue(forKey: id) {
            req.timeoutTask?.cancel()
            req.continuation.resume(throwing: error)
            cleanupDetachedTaskIfIdle(req.taskID)
        }
    }

    private func handleRequestTimeout(id: String, taskID: ObjectIdentifier) {
        guard let req = pending.removeValue(forKey: id) else { return }
        req.timeoutTask?.cancel()
        req.continuation.resume(throwing: Aria2Error.timeout)

        // Detach a potentially half-open socket so subsequent requests open a fresh connection,
        // while keeping its dedicated receive loop alive until sibling in-flight requests finish.
        if let current = self.task, ObjectIdentifier(current) == taskID {
            self.task = nil
            let hasOtherPendingOnTask = pending.values.contains { $0.taskID == taskID }
            if hasOtherPendingOnTask {
                detachedTasks[taskID] = current
            } else {
                receiveLoopTasks.removeValue(forKey: taskID)?.cancel()
                current.cancel(with: .goingAway, reason: nil)
            }
        } else {
            cleanupDetachedTaskIfIdle(taskID)
        }
    }

    public func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        guard !isClosed && !Task.isCancelled else {
            throw CancellationError()
        }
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

        let wsTask = try ensureConnected()
        let wsTaskID = ObjectIdentifier(wsTask)
        let timeoutNanos = UInt64(max(1.0, timeout) * 1_000_000_000)

        let responseData: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                if isClosed || Task.isCancelled {
                    cont.resume(throwing: CancellationError())
                    return
                }
                let timeoutTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: timeoutNanos)
                    guard !Task.isCancelled else { return }
                    await self?.handleRequestTimeout(id: id, taskID: wsTaskID)
                }
                pending[id] = PendingRequest(taskID: wsTaskID, continuation: cont, timeoutTask: timeoutTask)
                let wsTaskIdentifier = wsTask.taskIdentifier
                wsTask.send(.string(jsonString)) { [weak self] sendError in
                    if let sendError {
                        Task {
                            await self?.handleSendFailure(id: id, taskIdentifier: wsTaskIdentifier, error: sendError)
                        }
                    }
                }
            }
        } onCancel: {
            Task { [weak self] in
                await self?.failPending(id: id, with: CancellationError())
            }
        }

        return try JSONRPCEncoder.decodeResponse(responseData)
    }

    private func handleSendFailure(id: String, taskIdentifier: Int, error: Error) {
        // Non-consuming read so a racing receiveLoop on the same wsTask also observes the TLS pin rejection.
        let mapped = classifyWebSocketError(error, taskIdentifier: taskIdentifier, clearRejection: false)
        failPending(id: id, with: mapped)
    }

    public func close() async {
        guard !isClosed else { return }
        isClosed = true
        for loop in receiveLoopTasks.values {
            loop.cancel()
        }
        receiveLoopTasks.removeAll()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        for detached in detachedTasks.values {
            detached.cancel(with: .goingAway, reason: nil)
        }
        detachedTasks.removeAll()
        failAllPending(with: CancellationError())
        session.invalidateAndCancel()
    }
}

/// Manages `.auto` (WS/WSS with transparent fallback to HTTP/HTTPS and periodic WS recovery), `.http`, or `.webSocket`.
public actor AutoAria2Transport {
    private let preference: TransportPreference
    private let httpTransport: any Aria2Transport
    private let wsTransport: any Aria2Transport
    private let webSocketRetryInterval: TimeInterval

    private var isClosed: Bool = false
    private var activeMode: Mode
    private var hasSucceededOnWebSocket: Bool = false
    private var lastWebSocketFallbackAt: Date?
    public private(set) var fellBackFromWebSocket: Bool = false
    public private(set) var fallbackReason: String?

    private enum Mode {
        case http
        case webSocket
    }

    public init(
        preference: TransportPreference,
        httpTransport: any Aria2Transport,
        wsTransport: any Aria2Transport,
        webSocketRetryInterval: TimeInterval = 30.0
    ) {
        self.preference = preference
        self.httpTransport = httpTransport
        self.wsTransport = wsTransport
        self.webSocketRetryInterval = max(0, webSocketRetryInterval)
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

    private static let readOnlyMethods: Set<String> = [
        "aria2.getVersion",
        "aria2.getGlobalStat",
        "aria2.getGlobalOption",
        "aria2.getOption",
        "aria2.getFiles",
        "aria2.getPeers",
        "aria2.getServers",
        "aria2.getUris",
        "aria2.getSessionInfo",
        "aria2.tellStatus",
        "aria2.tellActive",
        "aria2.tellWaiting",
        "aria2.tellStopped",
        "system.listMethods",
        "system.listNotifications",
    ]

    static func isReadOnlyCall(method: String, params: [JSONValue]) -> Bool {
        if readOnlyMethods.contains(method) {
            return true
        }
        if method == "system.multicall", let calls = params.first?.arrayValue, !calls.isEmpty {
            return calls.allSatisfy { entry in
                guard let name = entry["methodName"]?.stringValue else { return false }
                return readOnlyMethods.contains(name)
            }
        }
        return false
    }

    public func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        guard !isClosed && !Task.isCancelled else {
            throw CancellationError()
        }
        switch preference {
        case .http:
            return try await httpTransport.send(method: method, params: params)

        case .webSocket:
            return try await wsTransport.send(method: method, params: params)

        case .auto:
            let isReadOnly = Self.isReadOnlyCall(method: method, params: params)

            if activeMode == .http {
                // Only use read-only RPCs to probe WebSocket recovery so a mutating call (e.g. addUri)
                // can never be executed twice if the WebSocket response is lost.
                if isReadOnly,
                   hasSucceededOnWebSocket,
                   let lastFallback = lastWebSocketFallbackAt,
                   Date().timeIntervalSince(lastFallback) >= webSocketRetryInterval {
                    do {
                        let response = try await wsTransport.send(method: method, params: params)
                        activeMode = .webSocket
                        fellBackFromWebSocket = false
                        fallbackReason = nil
                        lastWebSocketFallbackAt = nil
                        return response
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let err as Aria2Error {
                        switch err {
                        case .unauthorizedSecret, .rpcError, .tlsError:
                            throw err
                        default:
                            lastWebSocketFallbackAt = Date()
                        }
                    } catch {
                        lastWebSocketFallbackAt = Date()
                    }
                }
                return try await httpTransport.send(method: method, params: params)
            }

            do {
                let response = try await wsTransport.send(method: method, params: params)
                hasSucceededOnWebSocket = true
                fellBackFromWebSocket = false
                fallbackReason = nil
                return response
            } catch is CancellationError {
                throw CancellationError()
            } catch let err as Aria2Error {
                guard !isClosed && !Task.isCancelled else {
                    throw CancellationError()
                }
                // Never fall back to HTTP on auth, RPC, or TLS errors.
                switch err {
                case .unauthorizedSecret, .rpcError, .tlsError:
                    throw err
                default:
                    // Never automatically replay a mutating RPC over HTTP after any WebSocket error:
                    // even on the first call, the server may have accepted the mutation before the
                    // connection dropped. Read-only calls (testConnection / fetchSnapshot) drive fallback.
                    guard isReadOnly else {
                        throw err
                    }
                    // Only lock into HTTP fallback if HTTP actually succeeds; if the server is simply unreachable,
                    // stay in WebSocket mode so recovery tries WebSocket first.
                    let response = try await httpTransport.send(method: method, params: params)
                    fellBackFromWebSocket = true
                    fallbackReason = err.localizedDescription
                    activeMode = .http
                    lastWebSocketFallbackAt = Date()
                    return response
                }
            } catch {
                guard !isClosed && !Task.isCancelled else {
                    throw CancellationError()
                }
                guard isReadOnly else {
                    throw error
                }
                let response = try await httpTransport.send(method: method, params: params)
                fellBackFromWebSocket = true
                fallbackReason = error.localizedDescription
                activeMode = .http
                lastWebSocketFallbackAt = Date()
                return response
            }
        }
    }

    public func close() async {
        isClosed = true
        await wsTransport.close()
        await httpTransport.close()
    }
}

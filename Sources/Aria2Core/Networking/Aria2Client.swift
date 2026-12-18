import Foundation

public enum QueuePositionHow: String, Sendable {
    case set = "POS_SET"
    case current = "POS_CUR"
    case end = "POS_END"
}

public actor Aria2Client {
    public let config: ResolvedServerConfig
    public let endpoints: RPCEndpoints
    private let transport: AutoAria2Transport

    public init(
        config: ResolvedServerConfig,
        sessionConfiguration: URLSessionConfiguration = .ephemeral,
        onNotification: (@Sendable (String, String) -> Void)? = nil
    ) throws {
        self.config = config
        self.endpoints = try RPCURLBuilder.build(from: config.profile.rpcURLString)
        let http = HTTPJSONRPCTransport(
            endpoints: endpoints,
            config: config,
            sessionConfiguration: sessionConfiguration
        )
        let ws = WebSocketJSONRPCTransport(
            endpoints: endpoints,
            config: config,
            sessionConfiguration: sessionConfiguration,
            onNotification: onNotification
        )
        self.transport = AutoAria2Transport(
            preference: config.profile.transport,
            httpTransport: http,
            wsTransport: ws
        )
    }

    /// Dependency-injected initializer for deterministic unit testing.
    public init(
        config: ResolvedServerConfig,
        endpoints: RPCEndpoints,
        transport: AutoAria2Transport
    ) {
        self.config = config
        self.endpoints = endpoints
        self.transport = transport
    }

    public func close() async {
        await transport.close()
    }

    public func activeTransportKind() async -> ActiveTransportKind {
        await transport.activeTransportKind
    }

    // MARK: - Diagnostics & Version

    public func getVersion() async throws -> Aria2Version {
        let result = try await transport.send(method: "aria2.getVersion", params: [])
        let version = result["version"]?.stringValue ?? "unknown"
        let features = result["enabledFeatures"]?.arrayValue?.compactMap(\.stringValue) ?? []
        return Aria2Version(version: version, enabledFeatures: features)
    }

    public func testConnection() async throws -> ConnectionDiagnostics {
        let start = Date()
        let ver = try await getVersion()
        let elapsedMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        let kind = await transport.activeTransportKind
        let fellBack = await transport.fellBackFromWebSocket
        let reason = await transport.fallbackReason
        let globalOpts = try? await getGlobalOption()
        let detectedDir = globalOpts?["dir"]
        let resolvedURL = kind.isWebSocket ? endpoints.webSocketURL.absoluteString : endpoints.httpURL.absoluteString
        return ConnectionDiagnostics(
            version: ver.version,
            enabledFeatures: ver.enabledFeatures,
            transport: kind,
            latencyMs: elapsedMs,
            fellBackFromWebSocket: fellBack,
            webSocketFallbackReason: reason,
            detectedDownloadDir: detectedDir,
            resolvedRPCURL: resolvedURL
        )
    }

    /// Builds ordered probe URL candidates for `autoDetect` (internal for unit testing).
    /// When `hasCredentials` is true on a schemeless non-loopback address, plaintext `http://`
    /// is never probed automatically so credentials are not leaked without an explicit `http://` URL.
    static func autoDetectCandidates(for rawAddress: String, hasCredentials: Bool = false) -> [String] {
        let trimmed = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let parsed = RPCURLBuilder.parseSmartInput(trimmed) {
            if parsed.hadExplicitScheme {
                return [parsed.cleanRPCURL]
            }
            let effectiveHasCreds = hasCredentials
                || parsed.extractedRPCSecret != nil
                || parsed.extractedBasicUsername != nil
            let hostLower = parsed.suggestedName.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let isLoopbackHost = hostLower == "localhost" || hostLower == "127.0.0.1" || hostLower == "::1"

            // Schemeless address (e.g. `192.168.1.50/jsonrpc`, `[::1]/rpc`):
            // use URLComponents so `:6800` is placed on the port rather than appended to the path.
            guard let httpsComps = URLComponents(string: "https://" + parsed.cleanAddress) else {
                if effectiveHasCreds && !isLoopbackHost {
                    return ["https://" + parsed.cleanAddress]
                }
                return ["https://" + parsed.cleanAddress, "http://" + parsed.cleanAddress]
            }
            let httpsStr = httpsComps.url?.absoluteString ?? ("https://" + parsed.cleanAddress)
            if effectiveHasCreds && !isLoopbackHost {
                return [httpsStr]
            }
            var httpComps = httpsComps
            httpComps.scheme = "http"
            if httpComps.port == nil {
                httpComps.port = 6800
            }
            let httpStr = httpComps.url?.absoluteString ?? ("http://" + parsed.cleanAddress)
            return [httpsStr, httpStr]
        }

        if trimmed.contains("://") {
            return [trimmed]
        }
        return hasCredentials ? ["https://" + trimmed] : ["https://" + trimmed, "http://" + trimmed]
    }

    /// Probes a user-entered address automatically:
    /// - If a scheme (`https://`, `wss://`, `http://`, `ws://`) is given, probes via Auto (WSS → HTTPS / WS → HTTP).
    /// - If no scheme is given, tries HTTPS first; plaintext HTTP is only tried for unauthenticated or loopback hosts
    ///   and never after a TLS certificate error.
    public static func autoDetect(
        rawAddress: String,
        baseProfile: ServerProfile,
        secrets: ServerSecrets,
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    ) async throws -> ConnectionDiagnostics {
        let trimmed = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Aria2Error.invalidURL("Server address cannot be empty.")
        }

        // Extract embedded `token:<secret>@` or `user:pass@` if caller passed a raw tokenized URL directly
        var effectiveProfile = baseProfile
        var effectiveSecrets = secrets
        if let parsed = RPCURLBuilder.parseSmartInput(trimmed) {
            if let extractedSecret = parsed.extractedRPCSecret, effectiveSecrets.rpcSecret.isEmpty {
                effectiveSecrets.rpcSecret = extractedSecret
            } else if let user = parsed.extractedBasicUsername, effectiveProfile.proxyAuthKind == .none {
                effectiveProfile.proxyAuthKind = .basic
                effectiveProfile.proxyUsername = user
                if let pass = parsed.extractedBasicPassword {
                    effectiveSecrets.proxyPasswordOrToken = pass
                }
            }
        }

        let hasCredentials = !effectiveSecrets.isEmpty || effectiveProfile.proxyAuthKind != .none
        let candidates = autoDetectCandidates(for: trimmed, hasCredentials: hasCredentials)

        var lastError: Error = Aria2Error.invalidURL(trimmed)
        for urlCandidate in candidates {
            try Task.checkCancellation()
            var probeProfile = effectiveProfile
            probeProfile.rpcURLString = urlCandidate
            probeProfile.transport = .auto
            let client = try Aria2Client(
                config: ResolvedServerConfig(profile: probeProfile, secrets: effectiveSecrets),
                sessionConfiguration: sessionConfiguration
            )
            do {
                let diag = try await client.testConnection()
                await client.close()
                return diag
            } catch is CancellationError {
                await client.close()
                throw CancellationError()
            } catch let err as Aria2Error {
                await client.close()
                // Never downgrade to plaintext HTTP after a TLS failure or an authoritative auth rejection.
                switch err {
                case .tlsError, .unauthorizedSecret:
                    throw err
                case .httpError(let code, _) where code == 401 || code == 403:
                    throw err
                default:
                    lastError = err
                }
            } catch {
                await client.close()
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - Snapshots & Lists

    private static let activeStatusKeys: [JSONValue] = [
        "gid", "status", "totalLength", "completedLength", "uploadLength",
        "downloadSpeed", "uploadSpeed", "connections", "numSeeders", "seeder",
        "dir", "bitfield", "numPieces", "pieceLength", "errorCode", "errorMessage",
        "followedBy", "following", "belongsTo", "infoHash", "files", "bittorrent"
    ].map(JSONValue.string)

    /// Stopped/completed/failed records omit multi-KB `bitfield` and live transfer metrics,
    /// cutting remote HTTPS snapshot payload size and JSON parsing overhead significantly.
    private static let stoppedStatusKeys: [JSONValue] = [
        "gid", "status", "totalLength", "completedLength", "uploadLength",
        "dir", "errorCode", "errorMessage",
        "followedBy", "following", "belongsTo", "infoHash", "files", "bittorrent"
    ].map(JSONValue.string)

    public func fetchSnapshot() async throws -> Aria2Snapshot {
        let waitingLimit = max(0, config.profile.waitingLimit)
        let stoppedLimit = max(0, config.profile.stoppedLimit)

        var calls: [JSONValue] = [
            .object([
                "methodName": .string("aria2.tellActive"),
                "params": .array([.array(Self.activeStatusKeys)])
            ])
        ]
        if waitingLimit > 0 {
            calls.append(.object([
                "methodName": .string("aria2.tellWaiting"),
                "params": .array([.int(0), .int(Int64(waitingLimit)), .array(Self.activeStatusKeys)])
            ]))
        }
        if stoppedLimit > 0 {
            calls.append(.object([
                "methodName": .string("aria2.tellStopped"),
                "params": .array([.int(-1), .int(Int64(stoppedLimit)), .array(Self.stoppedStatusKeys)])
            ]))
        }
        calls.append(.object([
            "methodName": .string("aria2.getGlobalStat"),
            "params": .array([])
        ]))

        let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
        guard let outer = result.arrayValue else {
            throw Aria2Error.decodingError("Expected array from system.multicall.")
        }

        var idx = 0
        var allTasks: [DownloadTask] = []

        func appendTasks(from entry: JSONValue) throws {
            if let errObj = entry.objectValue, let code = errObj["code"]?.intValue {
                let msg = errObj["message"]?.stringValue ?? "RPC error"
                if code == 1 && msg.lowercased().contains("unauthorized") {
                    throw Aria2Error.unauthorizedSecret
                }
                throw Aria2Error.rpcError(code: code, message: msg)
            }
            // system.multicall wraps each return value in a 1-element array
            let list = entry.arrayValue?.first?.arrayValue ?? []
            for item in list {
                if let task = Self.parseTask(item) {
                    allTasks.append(task)
                }
            }
        }

        if idx < outer.count {
            try appendTasks(from: outer[idx])
            idx += 1
        }
        if waitingLimit > 0, idx < outer.count {
            try appendTasks(from: outer[idx])
            idx += 1
        }
        if stoppedLimit > 0, idx < outer.count {
            try appendTasks(from: outer[idx])
            idx += 1
        }

        var globalStat = GlobalStat()
        if idx < outer.count, let statObj = outer[idx].arrayValue?.first {
            globalStat = Self.parseGlobalStat(statObj)
        }

        if config.profile.hideMetadata {
            allTasks.removeAll(where: \.isMetadataOnly)
        }

        let activeTransport = await transport.activeTransportKind
        return Aria2Snapshot(
            tasks: allTasks,
            globalStat: globalStat,
            transport: activeTransport,
            fetchedAt: Date()
        )
    }

    // MARK: - Adding Downloads

    /// True when the caller explicitly specified `seed-time` or `seed-ratio` in per-task options.
    public static func hasExplicitSeedingOption(_ options: [String: String]) -> Bool {
        let hasSeedTime = !(options["seed-time"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasSeedRatio = !(options["seed-ratio"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasSeedTime || hasSeedRatio
    }

    /// Injects `seed-time=0` when `stopSeedingOnComplete` is enabled and no explicit seeding override was supplied.
    public static func effectiveAddOptions(
        _ options: [String: String],
        stopSeedingOnComplete: Bool
    ) -> [String: String] {
        guard stopSeedingOnComplete, !hasExplicitSeedingOption(options) else {
            return options
        }
        var updated = options
        updated["seed-time"] = "0"
        return updated
    }

    @discardableResult
    public func addURI(_ rawURIs: [String], options: [String: String] = [:]) async throws -> String {
        let normalized = try rawURIs.map { try RPCURLBuilder.normalizeDownloadURI($0) }
        guard !normalized.isEmpty else {
            throw Aria2Error.invalidInput("At least one download URL is required.")
        }

        var opts = options
        let defaultDir = config.profile.defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !defaultDir.isEmpty && (opts["dir"] ?? "").isEmpty {
            opts["dir"] = defaultDir
        }

        var params: [JSONValue] = [.array(normalized.map(JSONValue.string))]
        if !opts.isEmpty {
            params.append(.object(opts.mapValues(JSONValue.string)))
        }

        let result = try await transport.send(method: "aria2.addUri", params: params)
        guard let gid = result.stringValue else {
            throw Aria2Error.decodingError("Expected GID string from aria2.addUri.")
        }
        RPCActivityLogger.shared.record(method: "aria2.addUri", summary: "Added URI → \(gid.prefix(8))")
        return gid
    }

    @discardableResult
    public func addTorrent(_ torrentData: Data, uris: [String] = [], options: [String: String] = [:]) async throws -> String {
        var opts = options
        let defaultDir = config.profile.defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !defaultDir.isEmpty && (opts["dir"] ?? "").isEmpty {
            opts["dir"] = defaultDir
        }

        let b64 = torrentData.base64EncodedString()
        var params: [JSONValue] = [
            .string(b64),
            .array(uris.map(JSONValue.string))
        ]
        if !opts.isEmpty {
            params.append(.object(opts.mapValues(JSONValue.string)))
        }

        let result = try await transport.send(method: "aria2.addTorrent", params: params)
        guard let gid = result.stringValue else {
            throw Aria2Error.decodingError("Expected GID string from aria2.addTorrent.")
        }
        return gid
    }

    @discardableResult
    public func addMetalink(_ metalinkData: Data, options: [String: String] = [:]) async throws -> [String] {
        var opts = options
        let defaultDir = config.profile.defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !defaultDir.isEmpty && (opts["dir"] ?? "").isEmpty {
            opts["dir"] = defaultDir
        }

        let b64 = metalinkData.base64EncodedString()
        var params: [JSONValue] = [.string(b64)]
        if !opts.isEmpty {
            params.append(.object(opts.mapValues(JSONValue.string)))
        }

        let result = try await transport.send(method: "aria2.addMetalink", params: params)
        return result.arrayValue?.compactMap(\.stringValue) ?? []
    }

    // MARK: - Task Lifecycle Control

    private static func validateMulticallResult(_ result: JSONValue) throws {
        guard let entries = result.arrayValue else { return }
        for entry in entries {
            if let errObj = entry.objectValue, let code = errObj["code"]?.intValue {
                let msg = errObj["message"]?.stringValue ?? "RPC error"
                if code == 1 && msg.lowercased().contains("unauthorized") {
                    throw Aria2Error.unauthorizedSecret
                }
                throw Aria2Error.rpcError(code: code, message: msg)
            }
        }
    }

    public func pause(gids: [String], force: Bool = false) async throws {
        guard !gids.isEmpty else { return }
        let method = force ? "aria2.forcePause" : "aria2.pause"
        let calls: [JSONValue] = gids.map { gid in
            .object(["methodName": .string(method), "params": .array([.string(gid)])])
        }
        let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
        try Self.validateMulticallResult(result)
    }

    public func unpause(gids: [String]) async throws {
        guard !gids.isEmpty else { return }
        let calls: [JSONValue] = gids.map { gid in
            .object(["methodName": .string("aria2.unpause"), "params": .array([.string(gid)])])
        }
        let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
        try Self.validateMulticallResult(result)
    }

    public func pauseAll(force: Bool = false) async throws {
        _ = try await transport.send(method: force ? "aria2.forcePauseAll" : "aria2.pauseAll", params: [])
    }

    public func unpauseAll() async throws {
        _ = try await transport.send(method: "aria2.unpauseAll", params: [])
    }

    public func remove(tasks: [DownloadTask], force: Bool = false) async throws {
        guard !tasks.isEmpty else { return }
        let activeOrWaiting = tasks.filter { $0.status.isRunningOrQueued }
        let stopped = tasks.filter { $0.status.isStopped }

        if !activeOrWaiting.isEmpty {
            let method = force ? "aria2.forceRemove" : "aria2.remove"
            let calls: [JSONValue] = activeOrWaiting.map { task in
                .object(["methodName": .string(method), "params": .array([.string(task.gid)])])
            }
            let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
            try Self.validateMulticallResult(result)
        }

        if !stopped.isEmpty {
            let calls: [JSONValue] = stopped.map { task in
                .object(["methodName": .string("aria2.removeDownloadResult"), "params": .array([.string(task.gid)])])
            }
            let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
            try Self.validateMulticallResult(result)
        }
    }

    public func removeDownloadResult(gids: [String]) async throws {
        guard !gids.isEmpty else { return }
        // Batch into chunks of 100 so clearing hundreds of failed downloads never exceeds RPC payload limits.
        let chunkSize = 100
        var offset = 0
        while offset < gids.count {
            let end = min(offset + chunkSize, gids.count)
            let batch = gids[offset..<end]
            let calls: [JSONValue] = batch.map { gid in
                .object(["methodName": .string("aria2.removeDownloadResult"), "params": .array([.string(gid)])])
            }
            let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
            try Self.validateMulticallResult(result)
            offset = end
        }
    }

    /// Stops seeding on completed (100%) BitTorrent tasks so aria2 marks them `complete`.
    /// In aria2, calling `aria2.remove` on an active seeder cleanly stops seeding, keeps downloaded
    /// files intact, runs post-download cleanup (such as `bt-remove-unselected-file`), and transitions
    /// the task status to `complete`.
    @discardableResult
    public func finishSeeding(tasks: [DownloadTask]) async throws -> [String] {
        var seen: Set<String> = []
        var seederGIDs: [String] = []
        for task in tasks where task.isSeedingCompleted {
            if seen.insert(task.gid).inserted {
                seederGIDs.append(task.gid)
            }
        }
        guard !seederGIDs.isEmpty else { return [] }

        let calls: [JSONValue] = seederGIDs.map { gid in
            .object(["methodName": .string("aria2.remove"), "params": .array([.string(gid)])])
        }
        let result = try await transport.send(method: "system.multicall", params: [.array(calls)])
        var finishedGIDs: [String] = []
        if let entries = result.arrayValue {
            for (index, entry) in entries.enumerated() {
                if let errObj = entry.objectValue, let code = errObj["code"]?.intValue {
                    let msg = errObj["message"]?.stringValue ?? "RPC error"
                    let lower = msg.lowercased()
                    if code == 1 && lower.contains("unauthorized") {
                        throw Aria2Error.unauthorizedSecret
                    }
                    // Already completed/stopped before our RPC reached aria2; treat as benign.
                    if code == 1 && lower.contains("not found") {
                        continue
                    }
                    throw Aria2Error.rpcError(code: code, message: msg)
                }
                if index < seederGIDs.count {
                    finishedGIDs.append(seederGIDs[index])
                }
            }
        } else {
            finishedGIDs = seederGIDs
        }
        if !finishedGIDs.isEmpty {
            RPCActivityLogger.shared.record(
                method: "aria2.remove",
                summary: "Stopped seeding \(finishedGIDs.count) completed torrent(s)"
            )
        }
        return finishedGIDs
    }

    /// Removes only failed (`error` or `removed`) download results from aria2 while leaving completed items intact.
    @discardableResult
    public func clearFailedResults(from tasks: [DownloadTask]) async throws -> Int {
        let failedGIDs = tasks.filter { $0.status.isFailed }.map(\.gid)
        guard !failedGIDs.isEmpty else { return 0 }
        try await removeDownloadResult(gids: failedGIDs)
        return failedGIDs.count
    }

    public func purgeDownloadResult() async throws {
        _ = try await transport.send(method: "aria2.purgeDownloadResult", params: [])
        RPCActivityLogger.shared.record(method: "aria2.purgeDownloadResult", summary: "Purged stopped download records")
    }

    @discardableResult
    public func changePosition(gid: String, pos: Int, how: QueuePositionHow) async throws -> Int {
        let result = try await transport.send(
            method: "aria2.changePosition",
            params: [.string(gid), .int(Int64(pos)), .string(how.rawValue)]
        )
        let newPos = result.intValue ?? pos
        RPCActivityLogger.shared.record(
            method: "aria2.changePosition",
            summary: "Moved \(gid.prefix(8)) (\(how.rawValue) \(pos)) → #\(newPos)"
        )
        return newPos
    }

    @discardableResult
    public func changeURI(
        gid: String,
        fileIndex: Int,
        delURIs: [String] = [],
        addURIs: [String] = []
    ) async throws -> (deleted: Int, added: Int) {
        let normalizedAdd = try addURIs.map { try RPCURLBuilder.normalizeDownloadURI($0) }
        let params: [JSONValue] = [
            .string(gid),
            .int(Int64(fileIndex)),
            .array(delURIs.map(JSONValue.string)),
            .array(normalizedAdd.map(JSONValue.string))
        ]
        let result = try await transport.send(method: "aria2.changeUri", params: params)
        let counts = result.arrayValue?.compactMap(\.intValue) ?? []
        let deleted = counts.first ?? 0
        let added = counts.count > 1 ? counts[1] : 0
        RPCActivityLogger.shared.record(
            method: "aria2.changeUri",
            summary: "Updated URIs for \(gid.prefix(8)) file #\(fileIndex) (-\(deleted) / +\(added))"
        )
        return (deleted, added)
    }

    @discardableResult
    public func retry(
        task: DownloadTask,
        removeOriginal: Bool = true,
        options: [String: String] = [:]
    ) async throws -> String {
        guard let uri = task.primaryURI else {
            throw Aria2Error.invalidInput("Cannot retry '\(task.displayName)': no source URI recorded.")
        }
        var opts = options
        if !task.dir.isEmpty && (opts["dir"] ?? "").isEmpty {
            opts["dir"] = task.dir
        }
        let newGID = try await addURI([uri], options: opts)
        if removeOriginal && task.status.isStopped {
            try? await removeDownloadResult(gids: [task.gid])
        }
        return newGID
    }

    @discardableResult
    public func changePosition(gid: String, pos: Int, how: String = "POS_CUR") async throws -> Int {
        let howEnum = QueuePositionHow(rawValue: how) ?? .current
        return try await changePosition(gid: gid, pos: pos, how: howEnum)
    }

    // MARK: - Task Inspection & Options

    public func getFiles(gid: String) async throws -> [DownloadFile] {
        let result = try await transport.send(method: "aria2.getFiles", params: [.string(gid)])
        return (result.arrayValue ?? []).compactMap(Self.parseFile)
    }

    public func getPeers(gid: String) async throws -> [PeerInfo] {
        let result = try await transport.send(method: "aria2.getPeers", params: [.string(gid)])
        return (result.arrayValue ?? []).compactMap(Self.parsePeer)
    }

    public func getOption(gid: String) async throws -> [String: String] {
        let result = try await transport.send(method: "aria2.getOption", params: [.string(gid)])
        return Self.parseStringDict(result)
    }

    public func changeOption(gid: String, options: [String: String]) async throws {
        guard !options.isEmpty else { return }
        _ = try await transport.send(
            method: "aria2.changeOption",
            params: [.string(gid), .object(options.mapValues(JSONValue.string))]
        )
    }

    public func getGlobalOption() async throws -> [String: String] {
        let result = try await transport.send(method: "aria2.getGlobalOption", params: [])
        return Self.parseStringDict(result)
    }

    public func changeGlobalOption(_ options: [String: String]) async throws {
        guard !options.isEmpty else { return }
        _ = try await transport.send(
            method: "aria2.changeGlobalOption",
            params: [.object(options.mapValues(JSONValue.string))]
        )
    }

    public func saveSession() async throws {
        _ = try await transport.send(method: "aria2.saveSession", params: [])
    }

    public func shutdown(force: Bool = false) async throws {
        _ = try await transport.send(method: force ? "aria2.forceShutdown" : "aria2.shutdown", params: [])
    }

    // MARK: - JSON Parsing Helpers

    private static func parseStringDict(_ value: JSONValue) -> [String: String] {
        guard let obj = value.objectValue else { return [:] }
        var dict: [String: String] = [:]
        for (k, v) in obj {
            if let s = v.stringValue {
                dict[k] = s
            } else if let i = v.int64Value {
                dict[k] = String(i)
            } else if let b = v.boolValue {
                dict[k] = b ? "true" : "false"
            }
        }
        return dict
    }

    private static func parseGlobalStat(_ value: JSONValue) -> GlobalStat {
        GlobalStat(
            downloadSpeed: value["downloadSpeed"]?.int64Value ?? 0,
            uploadSpeed: value["uploadSpeed"]?.int64Value ?? 0,
            numActive: value["numActive"]?.intValue ?? 0,
            numWaiting: value["numWaiting"]?.intValue ?? 0,
            numStopped: value["numStopped"]?.intValue ?? 0,
            numStoppedTotal: value["numStoppedTotal"]?.intValue ?? 0
        )
    }

    private static func parseFile(_ value: JSONValue) -> DownloadFile? {
        guard let index = value["index"]?.intValue else { return nil }
        let uris: [DownloadURI] = (value["uris"]?.arrayValue ?? []).compactMap { u in
            guard let uri = u["uri"]?.stringValue else { return nil }
            return DownloadURI(uri: uri, status: u["status"]?.stringValue ?? "")
        }
        return DownloadFile(
            index: index,
            path: value["path"]?.stringValue ?? "",
            length: value["length"]?.int64Value ?? 0,
            completedLength: value["completedLength"]?.int64Value ?? 0,
            selected: value["selected"]?.boolValue ?? true,
            uris: uris
        )
    }

    private static func parsePeer(_ value: JSONValue) -> PeerInfo? {
        guard let ip = value["ip"]?.stringValue else { return nil }
        return PeerInfo(
            peerId: value["peerId"]?.stringValue ?? "",
            ip: ip,
            port: value["port"]?.intValue ?? 0,
            bitfield: value["bitfield"]?.stringValue ?? "",
            amChoking: value["amChoking"]?.boolValue ?? false,
            peerChoking: value["peerChoking"]?.boolValue ?? false,
            downloadSpeed: value["downloadSpeed"]?.int64Value ?? 0,
            uploadSpeed: value["uploadSpeed"]?.int64Value ?? 0,
            seeder: value["seeder"]?.boolValue ?? false
        )
    }

    private static func parseBitTorrent(_ value: JSONValue?) -> BitTorrentInfo? {
        guard let bt = value?.objectValue, !bt.isEmpty else { return nil }
        let name = bt["info"]?["name"]?.stringValue
        let comment = bt["comment"]?.stringValue
        let creationDate = bt["creationDate"]?.int64Value.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let mode = bt["mode"]?.stringValue
        let announceList: [[String]] = (bt["announceList"]?.arrayValue ?? []).map { tier in
            tier.arrayValue?.compactMap(\.stringValue) ?? []
        }
        return BitTorrentInfo(
            name: name,
            comment: comment,
            creationDate: creationDate,
            mode: mode,
            announceList: announceList
        )
    }

    private static func parseTask(_ value: JSONValue) -> DownloadTask? {
        guard let gid = value["gid"]?.stringValue else { return nil }
        let statusRaw = value["status"]?.stringValue ?? "waiting"
        let status = DownloadStatus(rawValue: statusRaw) ?? .waiting
        let files = (value["files"]?.arrayValue ?? []).compactMap(parseFile)
        let followedBy = (value["followedBy"]?.arrayValue ?? []).compactMap(\.stringValue)
        let errorCode = value["errorCode"]?.stringValue
        let errorMessage = value["errorMessage"]?.stringValue

        return DownloadTask(
            gid: gid,
            status: status,
            totalLength: value["totalLength"]?.int64Value ?? 0,
            completedLength: value["completedLength"]?.int64Value ?? 0,
            uploadLength: value["uploadLength"]?.int64Value ?? 0,
            downloadSpeed: value["downloadSpeed"]?.int64Value ?? 0,
            uploadSpeed: value["uploadSpeed"]?.int64Value ?? 0,
            connections: value["connections"]?.intValue ?? 0,
            numSeeders: value["numSeeders"]?.intValue ?? 0,
            isSeeder: value["seeder"]?.boolValue ?? false,
            dir: value["dir"]?.stringValue ?? "",
            bitfield: value["bitfield"]?.stringValue ?? "",
            numPieces: value["numPieces"]?.intValue ?? 0,
            pieceLength: value["pieceLength"]?.int64Value ?? 0,
            errorCode: (errorCode?.isEmpty == true || errorCode == "0") ? nil : errorCode,
            errorMessage: errorMessage?.isEmpty == true ? nil : errorMessage,
            followedBy: followedBy,
            following: value["following"]?.stringValue,
            belongsTo: value["belongsTo"]?.stringValue,
            infoHash: value["infoHash"]?.stringValue,
            files: files,
            bittorrent: parseBitTorrent(value["bittorrent"])
        )
    }
}

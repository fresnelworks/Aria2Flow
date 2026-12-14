import Foundation
import Testing
@testable import Aria2Core

private actor ScriptedTransport: Aria2Transport {
    nonisolated let kind: ActiveTransportKind
    private var handler: @Sendable (String, [JSONValue]) async throws -> JSONValue
    private var recordedMethods: [String] = []

    init(
        kind: ActiveTransportKind,
        handler: @escaping @Sendable (String, [JSONValue]) async throws -> JSONValue
    ) {
        self.kind = kind
        self.handler = handler
    }

    func setHandler(_ newHandler: @escaping @Sendable (String, [JSONValue]) async throws -> JSONValue) {
        self.handler = newHandler
    }

    func methods() -> [String] {
        recordedMethods
    }

    func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        recordedMethods.append(method)
        return try await handler(method, params)
    }

    func close() async {}
}

private final class SynchronizedHangingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var onStartLoading: (@Sendable () -> Void)?

    static func installStartSignal(_ signal: @escaping @Sendable () -> Void) {
        lock.withLock { onStartLoading = signal }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let cb = Self.lock.withLock {
            let current = Self.onStartLoading
            Self.onStartLoading = nil
            return current
        }
        cb?()
    }

    override func stopLoading() {}
}

private final class TLSRejectingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var observedSchemes: [String] = []

    static func reset() {
        lock.withLock { observedSchemes.removeAll() }
    }

    static func schemes() -> [String] {
        lock.withLock { observedSchemes }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let scheme = request.url?.scheme?.lowercased() {
            Self.lock.withLock { Self.observedSchemes.append(scheme) }
        }
        client?.urlProtocol(self, didFailWithError: URLError(.serverCertificateUntrusted))
    }

    override func stopLoading() {}
}

private final class FailingLoadSecretStore: SecretStore, Sendable {
    let lock = NSLock()
    nonisolated(unsafe) var saveCalled = false
    func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        lock.withLock { saveCalled = true }
    }
    func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        throw Aria2Error.secretStoreError("Read failed")
    }
    func deleteSecrets(for serverID: UUID) throws {}
}

private final class RedirectingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var observedHosts: [String] = []

    static func reset() { lock.withLock { observedHosts.removeAll() } }
    static func hosts() -> [String] { lock.withLock { observedHosts } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.lock.withLock { Self.observedHosts.append(host) }
        let redirect = HTTPURLResponse(
            url: request.url!,
            statusCode: 307,
            httpVersion: nil,
            headerFields: ["Location": "http://evil.example.com/jsonrpc"]
        )!
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: "http://evil.example.com/jsonrpc")!), redirectResponse: redirect)
        client?.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class FailingSecretStore: SecretStore, Sendable {
    func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        throw Aria2Error.secretStoreError("Simulated keychain denial")
    }
    func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        ServerSecrets(rpcSecret: "old-secret")
    }
    func deleteSecrets(for serverID: UUID) throws {
        throw Aria2Error.secretStoreError("Simulated keychain denial")
    }
}

@Suite("Bug Fix Regression Tests", .serialized)
struct BugFixRegressionTests {
    @Test("Aria2Client multicall actions propagate per-call Unauthorized and RPC errors")
    func multicallErrorPropagation() async throws {
        let profile = ServerProfile(name: "Test", rpcURLString: "https://aria2.example.com/jsonrpc", transport: .http)
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)

        let unauthTransport = ScriptedTransport(kind: .https) { _, _ in
            .array([.object(["code": .int(1), "message": .string("Unauthorized")])])
        }
        let unauthClient = Aria2Client(
            config: ResolvedServerConfig(profile: profile),
            endpoints: endpoints,
            transport: AutoAria2Transport(preference: .http, httpTransport: unauthTransport, wsTransport: unauthTransport)
        )

        await #expect(throws: Aria2Error.unauthorizedSecret) {
            try await unauthClient.pause(gids: ["gid-1"])
        }
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            try await unauthClient.unpause(gids: ["gid-1"])
        }
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            try await unauthClient.remove(tasks: [DownloadTask(gid: "gid-1", status: .active)])
        }
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            try await unauthClient.removeDownloadResult(gids: ["gid-1"])
        }

        let rpcErrTransport = ScriptedTransport(kind: .https) { _, _ in
            .array([.object(["code": .int(1), "message": .string("GID#abc is not found")])])
        }
        let rpcErrClient = Aria2Client(
            config: ResolvedServerConfig(profile: profile),
            endpoints: endpoints,
            transport: AutoAria2Transport(preference: .http, httpTransport: rpcErrTransport, wsTransport: rpcErrTransport)
        )
        await #expect(throws: Aria2Error.rpcError(code: 1, message: "GID#abc is not found")) {
            try await rpcErrClient.remove(tasks: [DownloadTask(gid: "abc", status: .complete)])
        }
    }

    @Test("autoDetect places port 6800 on host, never leaks remote credentials over plaintext HTTP, and stops on TLS error")
    func autoDetectCandidatesAndTLSSafety() async throws {
        // Unauthenticated schemeless host with path still probes HTTPS then HTTP:6800
        let withPath = Aria2Client.autoDetectCandidates(for: "192.168.1.50/jsonrpc", hasCredentials: false)
        #expect(withPath == [
            "https://192.168.1.50/jsonrpc",
            "http://192.168.1.50:6800/jsonrpc",
        ])

        // Credential-bearing remote schemeless host must ONLY probe HTTPS (no silent plaintext leak)
        let remoteWithToken = Aria2Client.autoDetectCandidates(for: "token:mysecret@192.168.1.50:6800")
        #expect(remoteWithToken == ["https://192.168.1.50:6800"])

        // Loopback with token may still probe HTTPS then HTTP
        let loopbackWithToken = Aria2Client.autoDetectCandidates(for: "token:mysecret@127.0.0.1:6800")
        #expect(loopbackWithToken == [
            "https://127.0.0.1:6800",
            "http://127.0.0.1:6800",
        ])

        let ipv6WithPath = Aria2Client.autoDetectCandidates(for: "[::1]/jsonrpc", hasCredentials: false)
        #expect(ipv6WithPath == [
            "https://[::1]/jsonrpc",
            "http://[::1]:6800/jsonrpc",
        ])

        // End-to-end autoDetect: TLS failure on HTTPS must NEVER proceed to plaintext HTTP,
        // even for unauthenticated schemeless hosts (where HTTP would otherwise be a candidate).
        TLSRejectingURLProtocol.reset()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TLSRejectingURLProtocol.self]
        let baseProfile = ServerProfile(name: "Remote", rpcURLString: "", transport: .auto)
        for testSecrets in [ServerSecrets(), ServerSecrets(rpcSecret: "top-secret")] {
            TLSRejectingURLProtocol.reset()
            do {
                _ = try await Aria2Client.autoDetect(
                    rawAddress: "aria2.example.com",
                    baseProfile: baseProfile,
                    secrets: testSecrets,
                    sessionConfiguration: cfg
                )
                Issue.record("Expected TLS error from autoDetect")
            } catch let err as Aria2Error {
                if case .tlsError = err {
                    // Expected
                } else {
                    Issue.record("Expected .tlsError, got \(err)")
                }
            }
            #expect(!TLSRejectingURLProtocol.schemes().contains("http"))
            #expect(!TLSRejectingURLProtocol.schemes().contains("ws"))
        }

        // HTTP transport must refuse 307 cross-origin/HTTP downgrade redirects
        RedirectingURLProtocol.reset()
        let redirCfg = URLSessionConfiguration.ephemeral
        redirCfg.protocolClasses = [RedirectingURLProtocol.self]
        let redirProfile = ServerProfile(name: "Redir", rpcURLString: "https://aria2.example.com/jsonrpc", transport: .http)
        let redirClient = try Aria2Client(
            config: ResolvedServerConfig(profile: redirProfile, secrets: ServerSecrets(rpcSecret: "secret")),
            sessionConfiguration: redirCfg
        )
        await #expect(throws: Aria2Error.httpError(statusCode: 307, detail: nil)) {
            _ = try await redirClient.getVersion()
        }
        #expect(RedirectingURLProtocol.hosts() == ["aria2.example.com"])
        await redirClient.close()

        // Non-ASCII escaping must never double-encode existing %20 sequences
        let escaped = RPCURLBuilder.escapeNonASCII("https://example.com/My%20File/测试.iso")
        #expect(escaped.contains("My%20File"))
        #expect(!escaped.contains("%2520"))
    }

    @Test("Cancelling a genuinely in-flight HTTPJSONRPCTransport request throws CancellationError")
    func httpCancellationThrowsCancellationError() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [SynchronizedHangingURLProtocol.self]

        let profile = ServerProfile(name: "Hang", rpcURLString: "https://example.com/jsonrpc", transport: .http, timeoutSeconds: 10)
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let http = HTTPJSONRPCTransport(
            endpoints: endpoints,
            config: ResolvedServerConfig(profile: profile),
            sessionConfiguration: cfg
        )

        let (startedStream, startedCont) = AsyncStream<Void>.makeStream()
        SynchronizedHangingURLProtocol.installStartSignal {
            startedCont.yield(())
            startedCont.finish()
        }

        let requestTask = Task {
            try await http.send(method: "aria2.getVersion", params: [])
        }
        var iterator = startedStream.makeAsyncIterator()
        _ = await iterator.next()
        requestTask.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await requestTask.value
        }
        await http.close()
    }

    @Test("AutoAria2Transport never replays mutating RPCs after ambiguous send/timeout and only probes recovery with read-only calls")
    func autoTransportMutationSafetyAndRecovery() async throws {
        // 0. Even on the very first call (before any WS success), a mutating addUri failing on WS
        // must NEVER be automatically replayed over HTTP.
        let freshWS = ScriptedTransport(kind: .wss) { _, _ in
            throw Aria2Error.webSocketUpgradeFailed("dropped after send")
        }
        let freshHTTP = ScriptedTransport(kind: .https) { _, _ in .string("should-not-run") }
        let freshAuto = AutoAria2Transport(preference: .auto, httpTransport: freshHTTP, wsTransport: freshWS)
        await #expect(throws: Aria2Error.webSocketUpgradeFailed("dropped after send")) {
            _ = try await freshAuto.send(method: "aria2.addUri", params: [.array([.string("https://example.com/first.iso")])])
        }
        #expect(await freshHTTP.methods().isEmpty)

        // 1. Both WS and HTTP unreachable: must NOT lock into HTTP fallback
        let ws = ScriptedTransport(kind: .wss) { _, _ in
            throw Aria2Error.webSocketUpgradeFailed("offline")
        }
        let http = ScriptedTransport(kind: .https) { _, _ in
            throw Aria2Error.connectionFailed("offline")
        }
        let auto = AutoAria2Transport(preference: .auto, httpTransport: http, wsTransport: ws, webSocketRetryInterval: 0.03)

        await #expect(throws: Aria2Error.connectionFailed("offline")) {
            _ = try await auto.send(method: "aria2.getVersion", params: [])
        }
        #expect(await auto.activeTransportKind == .wss)
        #expect(await auto.fellBackFromWebSocket == false)

        // 2. Server comes online on WS
        await ws.setHandler { _, _ in .string("ws-ok") }
        let r1 = try await auto.send(method: "aria2.getVersion", params: [])
        #expect(r1 == .string("ws-ok"))

        // 3. Mutating addUri times out on established WS -> must NOT replay on HTTP
        await ws.setHandler { _, _ in throw Aria2Error.timeout }
        await http.setHandler { _, _ in .string("duplicate-gid") }
        await #expect(throws: Aria2Error.timeout) {
            _ = try await auto.send(method: "aria2.addUri", params: [.array([.string("https://example.com/a.iso")])])
        }
        #expect(await http.methods().contains("aria2.addUri") == false)

        // 4. Read-only poll falls back cleanly to HTTP while WS is down
        let r2 = try await auto.send(method: "aria2.getGlobalStat", params: [])
        #expect(r2 == .string("duplicate-gid"))
        #expect(await auto.activeTransportKind == .https)
        #expect(await auto.fellBackFromWebSocket == true)

        // 5. After retry cooldown, a mutating addUri MUST stay on HTTP (never use mutation to probe WS)
        try await Task.sleep(nanoseconds: 50_000_000)
        await ws.setHandler { _, _ in throw Aria2Error.timeout }
        let wsBeforeMutate = await ws.methods().count
        let rMutate = try await auto.send(method: "aria2.addUri", params: [.array([.string("https://example.com/b.iso")])])
        #expect(rMutate == .string("duplicate-gid"))
        #expect(await ws.methods().count == wsBeforeMutate)

        // 6. A read-only call after cooldown recovers WS cleanly
        await ws.setHandler { _, _ in .string("ws-recovered") }
        let r3 = try await auto.send(method: "aria2.getVersion", params: [])
        #expect(r3 == .string("ws-recovered"))
        #expect(await auto.activeTransportKind == .wss)
        #expect(await auto.fellBackFromWebSocket == false)
    }

    @Test("NAS mount mapping supports remote root '/', preserves subdirs, blocks symlinks escaping mount, and refuses to delete directories")
    func nasSubdirSymlinkDirectoryAndRootSafety() throws {
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let mountDir = sandbox.appendingPathComponent("mount", isDirectory: true)
        let outsideDir = sandbox.appendingPathComponent("outside", isDirectory: true)
        let subDir = mountDir.appendingPathComponent("Movies", isDirectory: true)
        let fakeFileDir = mountDir.appendingPathComponent("actually-a-directory", isDirectory: true)
        let fakeControlDir = mountDir.appendingPathComponent("partial.iso.aria2", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeFileDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeControlDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let subFile = subDir.appendingPathComponent("failed.mkv")
        let rootSameName = mountDir.appendingPathComponent("failed.mkv")
        let outsideSecret = outsideDir.appendingPathComponent("victim.txt")
        let insideFakeDir = fakeFileDir.appendingPathComponent("important.txt")
        let insideFakeControlDir = fakeControlDir.appendingPathComponent("keep.txt")
        let rootReport = mountDir.appendingPathComponent("report.pdf")
        try Data("sub".utf8).write(to: subFile)
        try Data("root".utf8).write(to: rootSameName)
        try Data("victim".utf8).write(to: outsideSecret)
        try Data("keep-dir".utf8).write(to: insideFakeDir)
        try Data("keep-ctrl-dir".utf8).write(to: insideFakeControlDir)
        try Data("pdf".utf8).write(to: rootReport)

        // Intermediate symlink inside mount pointing outside the mount
        let escapeSymlink = mountDir.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: escapeSymlink, withDestinationURL: outsideDir)

        // Explicit remote root "/" must map /report.pdf -> mount/report.pdf
        let rootMapped = ByteFormatting.mapToLocalURL(
            remoteFilePath: "/report.pdf",
            remoteBaseDir: "/",
            localMountPath: mountDir.path,
            isLoopback: false
        )
        #expect(rootMapped?.path == rootReport.standardizedFileURL.path)

        let nasProfile = ServerProfile(
            name: "NAS",
            rpcURLString: "https://nas.example.com/jsonrpc",
            defaultDownloadDir: "/mnt/pool1/aria2",
            localMountPath: mountDir.path
        )

        // Subdir file should be deleted without touching same-named file in mount root
        let subTask = DownloadTask(
            gid: "sub-1",
            status: .error,
            dir: "/mnt/pool1/aria2/Movies",
            files: [DownloadFile(index: 1, path: "/mnt/pool1/aria2/Movies/failed.mkv", length: 10, completedLength: 2, selected: true)]
        )
        // Intermediate symlink escaping mount must be blocked; outsideSecret must survive
        let symlinkEscapeTask = DownloadTask(
            gid: "sym-1",
            status: .error,
            dir: "/mnt/pool1/aria2/escape",
            files: [DownloadFile(index: 1, path: "/mnt/pool1/aria2/escape/victim.txt", length: 10, completedLength: 2, selected: true)]
        )
        // Directory occupying reported file path & directory occupying .aria2 path must NOT be deleted
        let directoryTask = DownloadTask(
            gid: "dir-1",
            status: .error,
            dir: "/mnt/pool1/aria2",
            files: [
                DownloadFile(index: 1, path: "/mnt/pool1/aria2/actually-a-directory", length: 10, completedLength: 2, selected: true),
                DownloadFile(index: 2, path: "/mnt/pool1/aria2/partial.iso", length: 10, completedLength: 2, selected: true),
            ]
        )
        // Lexical traversal and metadata pseudo-path must be blocked
        #expect(nasProfile.localFileURL(forRemotePath: "/mnt/pool1/aria2/../../etc/passwd", taskDir: "/mnt/pool1/aria2") == nil)
        #expect(nasProfile.localFileURL(forRemotePath: "[METADATA]Ubuntu", taskDir: "/mnt/pool1/aria2") == nil)

        let report = LocalFileCleaner.deleteFiles(
            for: [subTask, symlinkEscapeTask, directoryTask],
            profile: nasProfile,
            preferTrash: false
        )
        #expect(report.deletedFileCount == 1)
        #expect(report.deletedControlFileCount == 0)
        #expect(!FileManager.default.fileExists(atPath: subFile.path))
        #expect(FileManager.default.fileExists(atPath: rootSameName.path))
        #expect(FileManager.default.fileExists(atPath: outsideSecret.path))
        #expect(FileManager.default.fileExists(atPath: insideFakeDir.path))
        #expect(FileManager.default.fileExists(atPath: insideFakeControlDir.path))
    }

    @Test("FileSecretStore refuses to wipe other credentials on corruption and ProfileRepository keeps servers.json intact on secret-save failure")
    func secretStoreAndRepositoryAtomicity() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let credsURL = tempDir.appendingPathComponent("credentials.json")
        let store = FileSecretStore(fileURL: credsURL)

        let id1 = UUID()
        let id2 = UUID()
        try store.saveSecrets(ServerSecrets(rpcSecret: "secret-1"), for: id1)

        // Corrupt the file on disk
        try Data("{corrupted json".utf8).write(to: credsURL)

        #expect(throws: Aria2Error.self) {
            try store.saveSecrets(ServerSecrets(rpcSecret: "secret-2"), for: id2)
        }
        let raw = try String(contentsOf: credsURL, encoding: .utf8)
        #expect(raw == "{corrupted json")

        // ProfileRepository must not update servers.json when secretStore.saveSecrets fails
        let profilesURL = tempDir.appendingPathComponent("servers.json")
        let initial = ServerProfile(id: id1, name: "Original", rpcURLString: "https://old.example.com/jsonrpc")
        let repo = ProfileRepository(profilesFileURL: profilesURL, secretStore: FailingSecretStore())
        try repo.saveProfiles([initial])

        var edited = initial
        edited.rpcURLString = "https://new.example.com/jsonrpc"
        #expect(throws: Aria2Error.self) {
            _ = try repo.save(edited, secrets: ServerSecrets(), in: [initial])
        }
        let persisted = repo.loadProfiles()
        #expect(persisted.first?.rpcURLString == "https://old.example.com/jsonrpc")

        // If reading existing secrets fails, ProfileRepository must abort before mutating secrets or profiles
        let loadFailStore = FailingLoadSecretStore()
        let loadFailRepo = ProfileRepository(profilesFileURL: profilesURL, secretStore: loadFailStore)
        #expect(throws: Aria2Error.self) {
            _ = try loadFailRepo.save(edited, secrets: ServerSecrets(rpcSecret: "new"), in: [initial])
        }
        #expect(loadFailStore.saveCalled == false)

        // If saveProfiles fails AFTER saveSecrets succeeds, secrets must be rolled back to previous value
        let memStore = InMemorySecretStore()
        try memStore.saveSecrets(ServerSecrets(rpcSecret: "old-secret"), for: id1)
        let dirAsFileURL = tempDir.appendingPathComponent("not-a-file-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: dirAsFileURL, withIntermediateDirectories: true)
        let failingWriteRepo = ProfileRepository(profilesFileURL: dirAsFileURL, secretStore: memStore)
        #expect(throws: Error.self) {
            _ = try failingWriteRepo.save(edited, secrets: ServerSecrets(rpcSecret: "new-secret"), in: [initial])
        }
        #expect(try memStore.loadSecrets(for: id1).rpcSecret == "old-secret")

        // resolveStrict must propagate credential-store read errors instead of substituting empty secrets
        #expect(throws: Aria2Error.self) {
            _ = try loadFailRepo.resolveStrict(initial)
        }
    }

    @Test("TLSSessionDelegate tracks task-level and session-level pin rejections without tainting subsequent tasks")
    func tlsPinRejectionAccounting() {
        let delegate = TLSSessionDelegate(policy: .pinnedSHA256("deadbeef"))

        // Task-level rejection only affects its own taskID and allows concurrent read via hasPinRejection
        delegate.recordPinRejectionForTesting(taskID: 101)
        #expect(delegate.hasPinRejection(forTaskIdentifier: 101) == true)
        #expect(delegate.hasPinRejection(forTaskIdentifier: 102) == false)
        #expect(delegate.consumePinRejection(forTaskIdentifier: 102) == false)
        #expect(delegate.consumePinRejection(forTaskIdentifier: 101) == true)
        #expect(delegate.consumePinRejection(forTaskIdentifier: 101) == false)

        // Session-level untagged rejection is retained for one consuming failure and does not permanently taint later tasks
        delegate.recordPinRejectionForTesting(taskID: nil)
        #expect(delegate.hasPinRejection(forTaskIdentifier: 201) == true)
        #expect(delegate.consumePinRejection(forTaskIdentifier: 201) == true)
        #expect(delegate.consumePinRejection(forTaskIdentifier: 202) == false)
    }

    @Test("LocalFileCleaner supports preferTrash on mounted paths and rejects symlinked mount root")
    func mountTrashAndSymlinkRootSafety() throws {
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let realDir = sandbox.appendingPathComponent("real", isDirectory: true)
        let symlinkMount = sandbox.appendingPathComponent("sym-mount")
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symlinkMount, withDestinationURL: realDir)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let targetFile = realDir.appendingPathComponent("part.bin")
        try Data("data".utf8).write(to: targetFile)

        // Symlinked mount root must be rejected by O_NOFOLLOW; targetFile must survive
        let symProfile = ServerProfile(
            name: "SymNAS",
            rpcURLString: "https://nas.example.com/jsonrpc",
            defaultDownloadDir: "/downloads",
            localMountPath: symlinkMount.path
        )
        let task = DownloadTask(
            gid: "sym-root-1",
            status: .error,
            dir: "/downloads",
            files: [DownloadFile(index: 1, path: "/downloads/part.bin", length: 4, completedLength: 1, selected: true)]
        )
        let symReport = LocalFileCleaner.deleteFiles(for: [task], profile: symProfile, preferTrash: true)
        #expect(symReport.deletedFileCount == 0)
        #expect(FileManager.default.fileExists(atPath: targetFile.path))

        // Real mount root with preferTrash: true removes the regular file cleanly (via Trash or unlinkat fallback)
        let realProfile = ServerProfile(
            name: "RealNAS",
            rpcURLString: "https://nas.example.com/jsonrpc",
            defaultDownloadDir: "/downloads",
            localMountPath: realDir.path
        )
        let realReport = LocalFileCleaner.deleteFiles(for: [task], profile: realProfile, preferTrash: true)
        #expect(realReport.deletedFileCount == 1)
        #expect(!FileManager.default.fileExists(atPath: targetFile.path))
    }

    @Test("LocalAria2Manager.readRecentLog stays valid when maxBytes splits a multi-byte UTF-8 character")
    func localDaemonLogUTF8BoundarySafe() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = LocalAria2Manager(supportDir: tempDir)
        let logURL = await manager.logFileURL
        let repeated = String(repeating: "测试下载日志\n", count: 50)
        try Data(repeated.utf8).write(to: logURL)

        for cutSize in [10, 11, 12, 13, 14] {
            let tail = await manager.readRecentLog(maxBytes: cutSize)
            #expect(!tail.isEmpty)
            #expect(!tail.contains("\u{FFFD}"))
        }
    }
}

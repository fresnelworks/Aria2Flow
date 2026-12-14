import Foundation
import Testing
@testable import Aria2Core

private final class StubTransport: Aria2Transport, @unchecked Sendable {
    let kind: ActiveTransportKind
    let handler: @Sendable (String, [JSONValue]) async throws -> JSONValue

    init(kind: ActiveTransportKind, handler: @escaping @Sendable (String, [JSONValue]) async throws -> JSONValue) {
        self.kind = kind
        self.handler = handler
    }

    func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        try await handler(method, params)
    }

    func close() async {}
}

@Suite("AutoTransport Fallback Tests")
struct AutoTransportFallbackTests {
    @Test("Auto transport transparently falls back from WSS to HTTPS when proxy blocks WebSocket upgrade")
    func fallsBackFromWSSToHTTPS() async throws {
        let failingWS = StubTransport(kind: .wss) { _, _ in
            throw Aria2Error.webSocketUpgradeFailed("HTTP 400 Bad Request")
        }
        let workingHTTPS = StubTransport(kind: .https) { method, _ in
            #expect(method == "aria2.getVersion" || method == "aria2.getGlobalOption")
            if method == "aria2.getGlobalOption" {
                return .object(["dir": .string("/downloads")])
            }
            return .object(["version": .string("1.37.0"), "enabledFeatures": .array([.string("HTTPS")])])
        }

        let auto = AutoAria2Transport(preference: .auto, httpTransport: workingHTTPS, wsTransport: failingWS)
        let profile = ServerProfile(name: "NAS", rpcURLString: "https://nas.example.com/jsonrpc", transport: .auto)
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let client = Aria2Client(config: ResolvedServerConfig(profile: profile), endpoints: endpoints, transport: auto)

        let diag = try await client.testConnection()
        #expect(diag.version == "1.37.0")
        #expect(diag.transport == .https)
        #expect(diag.fellBackFromWebSocket == true)
        #expect(diag.webSocketFallbackReason != nil)
    }

    @Test("Auto transport does NOT mask bad rpc-secret or TLS errors as fallback")
    func doesNotSwallowAuthOrTLSErrors() async throws {
        let badSecretWS = StubTransport(kind: .wss) { _, _ in
            throw Aria2Error.unauthorizedSecret
        }
        let unusedHTTPS = StubTransport(kind: .https) { _, _ in
            Issue.record("Should not fall back to HTTP when aria2 already rejected the RPC secret")
            return .null
        }

        let auto = AutoAria2Transport(preference: .auto, httpTransport: unusedHTTPS, wsTransport: badSecretWS)
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            _ = try await auto.send(method: "aria2.getVersion", params: [])
        }
    }

    @Test("Concurrent send() racing with close() never crashes invalidated URLSession")
    func sendRacingWithCloseNeverCrashes() async throws {
        let profile = ServerProfile(name: "Race", rpcURLString: "http://127.0.0.1:1/jsonrpc", transport: .auto)
        let config = ResolvedServerConfig(profile: profile, secrets: ServerSecrets())
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)

        for _ in 0..<25 {
            let http = HTTPJSONRPCTransport(endpoints: endpoints, config: config)
            let ws = WebSocketJSONRPCTransport(endpoints: endpoints, config: config)
            let auto = AutoAria2Transport(preference: .auto, httpTransport: http, wsTransport: ws)

            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    _ = try? await auto.send(method: "aria2.getVersion", params: [])
                }
                group.addTask {
                    _ = try? await http.send(method: "aria2.getVersion", params: [])
                }
                group.addTask {
                    await auto.close()
                }
            }

            // Sending after close() must cleanly throw CancellationError, never SIGABRT
            await #expect(throws: CancellationError.self) {
                _ = try await http.send(method: "aria2.getVersion", params: [])
            }
            await #expect(throws: CancellationError.self) {
                _ = try await auto.send(method: "aria2.getVersion", params: [])
            }
        }
    }
}

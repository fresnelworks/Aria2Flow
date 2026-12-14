import Foundation
import Testing
@testable import Aria2Core

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func readBody(_ request: URLRequest) -> Data {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count > 0 {
            data.append(buffer, count: count)
        } else {
            break
        }
    }
    return data
}

@Suite("HTTP Transport & Auth Tests", .serialized)
struct HTTPTransportTests {
    private func makeSessionConfig() -> URLSessionConfiguration {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        return cfg
    }

    @Test("Sends special-character rpc-secret in JSON-RPC params and custom proxy headers over HTTPS")
    func httpsWithPassphraseAndProxyHeaders() async throws {
        let specialSecret = "p@ss/w:o?r#d%123!&+ 中文"
        let profile = ServerProfile(
            name: "Remote NAS",
            rpcURLString: "https://aria2.my-nas.com/jsonrpc",
            transport: .http,
            proxyAuthKind: .customHeaders
        )
        let secrets = ServerSecrets(
            rpcSecret: specialSecret,
            customHeaders: [
                HTTPHeaderPair(name: "CF-Access-Client-Id", value: "id-123"),
                HTTPHeaderPair(name: "CF-Access-Client-Secret", value: "sec-456")
            ]
        )

        MockURLProtocol.handler = { request in
            #expect(request.url?.absoluteString == "https://aria2.my-nas.com/jsonrpc")
            #expect(request.url?.user == nil)
            #expect(request.value(forHTTPHeaderField: "CF-Access-Client-Id") == "id-123")
            #expect(request.value(forHTTPHeaderField: "CF-Access-Client-Secret") == "sec-456")

            let body = try JSONDecoder().decode(JSONValue.self, from: readBody(request))
            let method = body["method"]?.stringValue ?? ""
            #expect(method == "aria2.getVersion" || method == "aria2.getGlobalOption")
            #expect(body["params"]?.arrayValue?.first?.stringValue == "token:\(specialSecret)")

            let respJSON: String
            if method == "aria2.getGlobalOption" {
                respJSON = #"{"id":"2","jsonrpc":"2.0","result":{"dir":"/mnt/pool1/media/aria2"}}"#
            } else {
                respJSON = #"{"id":"1","jsonrpc":"2.0","result":{"version":"1.37.0","enabledFeatures":["BitTorrent","HTTPS"]}}"#
            }
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(respJSON.utf8))
        }

        let client = try Aria2Client(
            config: ResolvedServerConfig(profile: profile, secrets: secrets),
            sessionConfiguration: makeSessionConfig()
        )
        let diag = try await client.testConnection()
        #expect(diag.version == "1.37.0")
        #expect(diag.transport == .https)
        #expect(diag.enabledFeatures.contains("HTTPS"))
        #expect(diag.detectedDownloadDir == "/mnt/pool1/media/aria2")
        await client.close()
    }

    @Test("Injects token into every system.multicall sub-call and decodes snapshot")
    func multicallSnapshotWithSecret() async throws {
        let profile = ServerProfile(
            name: "NAS",
            rpcURLString: "https://nas.example.com/jsonrpc",
            transport: .http,
            proxyAuthKind: .basic,
            proxyUsername: "admin"
        )
        let secrets = ServerSecrets(rpcSecret: "top/secret@99", proxyPasswordOrToken: "proxyPass!")

        MockURLProtocol.handler = { request in
            let authHeader = request.value(forHTTPHeaderField: "Authorization") ?? ""
            let expectedBasic = "Basic " + Data("admin:proxyPass!".utf8).base64EncodedString()
            #expect(authHeader == expectedBasic)

            let body = try JSONDecoder().decode(JSONValue.self, from: readBody(request))
            #expect(body["method"]?.stringValue == "system.multicall")
            let calls = body["params"]?.arrayValue?.first?.arrayValue ?? []
            #expect(calls.count == 4)
            for call in calls {
                #expect(call["params"]?.arrayValue?.first?.stringValue == "token:top/secret@99")
            }

            let respJSON = """
            {
              "id": "1",
              "jsonrpc": "2.0",
              "result": [
                [[
                  {
                    "gid": "a1b2c3d4e5f60001",
                    "status": "active",
                    "totalLength": "104857600",
                    "completedLength": "52428800",
                    "downloadSpeed": "10485760",
                    "uploadSpeed": "0",
                    "connections": "8",
                    "dir": "/mnt/pool1/media/aria2",
                    "bitfield": "ff00",
                    "numPieces": "16",
                    "files": [{"index":"1","path":"/mnt/pool1/media/aria2/ubuntu.iso","length":"104857600","completedLength":"52428800","selected":"true","uris":[{"uri":"https://releases.ubuntu.com/ubuntu.iso","status":"used"}]}]
                  }
                ]],
                [[]],
                [[]],
                [{"downloadSpeed":"10485760","uploadSpeed":"0","numActive":"1","numWaiting":"0","numStopped":"0","numStoppedTotal":"0"}]
              ]
            }
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(respJSON.utf8))
        }

        let client = try Aria2Client(
            config: ResolvedServerConfig(profile: profile, secrets: secrets),
            sessionConfiguration: makeSessionConfig()
        )
        let snap = try await client.fetchSnapshot()
        #expect(snap.tasks.count == 1)
        #expect(snap.tasks[0].displayName == "ubuntu.iso")
        #expect(snap.tasks[0].progress == 0.5)
        #expect(snap.globalStat.downloadSpeed == 10_485_760)
        await client.close()
    }

    @Test("Classifies aria2 Unauthorized and proxy HTTP 401 distinctly")
    func errorClassification() async throws {
        let profile = ServerProfile(name: "NAS", rpcURLString: "https://nas.example.com/jsonrpc", transport: .http)

        MockURLProtocol.handler = { request in
            let respJSON = #"{"id":"1","jsonrpc":"2.0","error":{"code":1,"message":"Unauthorized"}}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
            return (resp, Data(respJSON.utf8))
        }

        let client = try Aria2Client(
            config: ResolvedServerConfig(profile: profile, secrets: ServerSecrets(rpcSecret: "wrong")),
            sessionConfiguration: makeSessionConfig()
        )
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            _ = try await client.getVersion()
        }

        MockURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (resp, Data("Authorization Required".utf8))
        }

        await #expect(throws: Aria2Error.httpError(statusCode: 401, detail: "Authorization Required")) {
            _ = try await client.getVersion()
        }
        await client.close()
    }
}

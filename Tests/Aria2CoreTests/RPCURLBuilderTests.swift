import Foundation
import Testing
@testable import Aria2Core

@Suite("RPCURLBuilder Tests")
struct RPCURLBuilderTests {
    @Test("Supports portless HTTPS URLs and derives WSS counterpart")
    func portlessHTTPS() throws {
        let ep = try RPCURLBuilder.build(from: "https://aria2.my-nas.com/jsonrpc")
        #expect(ep.httpURL.absoluteString == "https://aria2.my-nas.com/jsonrpc")
        #expect(ep.webSocketURL.absoluteString == "wss://aria2.my-nas.com/jsonrpc")
        #expect(ep.isSecure == true)
        #expect(ep.httpTransportKind == .https)
        #expect(ep.webSocketTransportKind == .wss)
    }

    @Test("Defaults missing path to /jsonrpc and normalizes duplicate slashes")
    func defaultsPath() throws {
        let ep1 = try RPCURLBuilder.build(from: "https://aria2.example.com")
        #expect(ep1.httpURL.absoluteString == "https://aria2.example.com/jsonrpc")

        let ep2 = try RPCURLBuilder.build(from: "wss://nas.local:6800//custom/rpc")
        #expect(ep2.httpURL.absoluteString == "https://nas.local:6800/custom/rpc")
        #expect(ep2.webSocketURL.absoluteString == "wss://nas.local:6800/custom/rpc")
    }

    @Test("Accepts bare host:port and strips accidental embedded userinfo")
    func bareHostAndStripsUserinfo() throws {
        let ep1 = try RPCURLBuilder.build(from: "192.168.1.50:6800")
        #expect(ep1.httpURL.absoluteString == "http://192.168.1.50:6800/jsonrpc")
        #expect(ep1.isSecure == false)

        let ep2 = try RPCURLBuilder.build(from: "https://token:secret@aria2.example.com/jsonrpc")
        #expect(ep2.httpURL.absoluteString == "https://aria2.example.com/jsonrpc")
        #expect(ep2.httpURL.user == nil)
        #expect(ep2.webSocketURL.user == nil)
    }

    @Test("Rejects empty or unsupported schemes")
    func rejectsInvalidURLs() {
        #expect(throws: Aria2Error.self) {
            _ = try RPCURLBuilder.build(from: "")
        }
        #expect(throws: Aria2Error.self) {
            _ = try RPCURLBuilder.build(from: "ftp://aria2.example.com/jsonrpc")
        }
    }

    @Test("Normalizes CJK HTTP URIs and magnet links")
    func normalizeDownloadURIs() throws {
        let chinese = try RPCURLBuilder.normalizeDownloadURI("https://example.com/电影/测试 1080p.mkv")
        #expect(chinese.hasPrefix("https://example.com/"))
        #expect(!chinese.contains(" "))
        #expect(URL(string: chinese) != nil)

        let magnet = try RPCURLBuilder.normalizeDownloadURI("magnet:?xt=urn:btih:0123456789abcdef&dn=测试文件")
        #expect(magnet.hasPrefix("magnet:?xt=urn:btih:0123456789abcdef"))
    }
}

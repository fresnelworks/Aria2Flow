import Foundation
import Testing
@testable import Aria2Core

private actor ParityRecordingTransport: Aria2Transport {
    var calls: [(method: String, params: [JSONValue])] = []
    var nextResult: JSONValue = .int(0)

    nonisolated var kind: ActiveTransportKind { .https }

    func setNextResult(_ value: JSONValue) {
        nextResult = value
    }

    func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        calls.append((method, params))
        return nextResult
    }

    func close() async {}

    func recordedCalls() -> [(method: String, params: [JSONValue])] {
        calls
    }
}

@Suite("Aria2D Parity Features Tests")
struct ParityFeaturesTests {
    @Test("FileTreeBuilder groups nested torrent paths folders-first and aggregates leaf indices")
    func fileTreeGrouping() {
        let files = [
            DownloadFile(index: 1, path: "/downloads/Album/Bonus/cover.jpg", length: 500, completedLength: 500, selected: true, uris: []),
            DownloadFile(index: 2, path: "/downloads/Album/01-intro.flac", length: 20_000, completedLength: 10_000, selected: true, uris: []),
            DownloadFile(index: 3, path: "/downloads/Album/Bonus/notes.txt", length: 200, completedLength: 100, selected: false, uris: []),
            DownloadFile(index: 4, path: "/downloads/Album/02-main.flac", length: 30_000, completedLength: 0, selected: true, uris: []),
        ]

        let tree = FileTreeBuilder.build(files: files, baseDir: "/downloads")
        #expect(FileTreeBuilder.hasNestedFolders(tree))
        #expect(tree.count == 1)

        let album = tree[0]
        #expect(album.name == "Album")
        #expect(album.isFolder)
        #expect(album.totalLength == 50_700)
        #expect(album.completedLength == 10_600)
        #expect(Set(album.leafFileIndices) == Set([1, 2, 3, 4]))

        // Folders sorted before files inside Album
        #expect(album.children.count == 3)
        #expect(album.children[0].name == "Bonus")
        #expect(album.children[0].isFolder)
        #expect(Set(album.children[0].leafFileIndices) == Set([1, 3]))
        #expect(album.children[1].name == "01-intro.flac")
        #expect(album.children[2].name == "02-main.flac")
    }

    @Test("RPCActivityLogger scrubs token secrets and auth headers and respects max ring size")
    func rpcLoggerScrubbing() {
        let logger = RPCActivityLogger(maxEntries: 10)
        logger.record(
            method: "aria2.addUri",
            summary: "URL https://token:SuperSecret123!@example.com with Bearer eyJhbGciOi and Basic dXNlcjpwYXNz"
        )
        let entry = logger.entries().first
        #expect(entry != nil)
        #expect(entry?.summary.contains("SuperSecret123!") == false)
        #expect(entry?.summary.contains("eyJhbGciOi") == false)
        #expect(entry?.summary.contains("dXNlcjpwYXNz") == false)
        #expect(entry?.summary.contains("token:•••") == true)

        for i in 0..<15 {
            logger.record(method: "test.\(i)", summary: "entry \(i)")
        }
        #expect(logger.entries().count == 10)
    }

    @Test("TrackerListFetcher.parse filters by allowed schemes and deduplicates")
    func trackerProtocolFiltering() {
        let raw = """
        udp://tracker.opentrackr.org:1337/announce

        https://tracker.tamersunion.org:443/announce
        http://tracker.example.com:80/announce
        ws://tracker.ws.example.com/announce
        udp://tracker.opentrackr.org:1337/announce
        """

        let udpAndHttps = TrackerListFetcher.parse(raw, allowedSchemes: ["udp", "https"])
        #expect(udpAndHttps == [
            "udp://tracker.opentrackr.org:1337/announce",
            "https://tracker.tamersunion.org:443/announce",
        ])
    }

    @Test("Aria2OptionCatalog.parseCustomOptions parses key=value lines preserving '=' in values")
    func customOptionParsing() {
        let input = """
        # comment line
        referer = https://example.com/page?a=1&b=2
        header=Cookie: session=xyz; theme=dark
        bt-stop-timeout=300
        malformed-line-without-equals
        """
        let parsed = Aria2OptionCatalog.parseCustomOptions(input)
        #expect(parsed["referer"] == "https://example.com/page?a=1&b=2")
        #expect(parsed["header"] == "Cookie: session=xyz; theme=dark")
        #expect(parsed["bt-stop-timeout"] == "300")
        #expect(parsed.count == 3)
    }

    @Test("Aria2Client.changePosition and changeURI send exact aria2 RPC payloads")
    func queueAndURIRPCs() async throws {
        let profile = ServerProfile(name: "Test", rpcURLString: "https://aria2.example.com/jsonrpc")
        let config = ResolvedServerConfig(profile: profile, secrets: ServerSecrets())
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let recorder = ParityRecordingTransport()
        let auto = AutoAria2Transport(preference: .http, httpTransport: recorder, wsTransport: recorder)
        let client = Aria2Client(config: config, endpoints: endpoints, transport: auto)

        await recorder.setNextResult(.int(0))
        let newPos = try await client.changePosition(gid: "gid-1", pos: 0, how: .set)
        #expect(newPos == 0)

        await recorder.setNextResult(.array([.int(1), .int(1)]))
        let counts = try await client.changeURI(
            gid: "gid-1",
            fileIndex: 1,
            delURIs: ["https://old.example.com/file.iso"],
            addURIs: ["https://mirror.example.com/file.iso"]
        )
        #expect(counts.deleted == 1)
        #expect(counts.added == 1)

        let calls = await recorder.recordedCalls()
        #expect(calls.count == 2)
        #expect(calls[0].method == "aria2.changePosition")
        #expect(calls[0].params == [.string("gid-1"), .int(0), .string("POS_SET")])
        #expect(calls[1].method == "aria2.changeUri")
        #expect(calls[1].params == [
            .string("gid-1"),
            .int(1),
            .array([.string("https://old.example.com/file.iso")]),
            .array([.string("https://mirror.example.com/file.iso")]),
        ])
    }

    @Test("TaskTimestampTracker preserves first-seen order and persists across instances")
    func timestampTrackerPersistence() {
        let suiteName = "aria2flow.test.timestamps.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = Date(timeIntervalSince1970: 1_700_000_060)

        let tracker1 = TaskTimestampTracker(persistenceKey: "ts", defaults: defaults, maxEntries: 50)
        tracker1.recordSeen(gids: ["older-gid"], now: t0)
        tracker1.recordSeen(gids: ["newer-gid", "older-gid"], now: t1)

        #expect(tracker1.timestamp(for: "newer-gid") > tracker1.timestamp(for: "older-gid"))

        // Re-instantiate against same UserDefaults and confirm persisted timestamps survive restart
        let tracker2 = TaskTimestampTracker(persistenceKey: "ts", defaults: defaults, maxEntries: 50)
        #expect(tracker2.timestamp(for: "newer-gid") > tracker2.timestamp(for: "older-gid"))
        #expect(tracker2.timestamp(for: "older-gid") == t0.timeIntervalSince1970)
    }
}

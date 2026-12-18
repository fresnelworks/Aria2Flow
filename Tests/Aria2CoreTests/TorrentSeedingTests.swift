import Foundation
import Testing
@testable import Aria2Core

private actor SeedingRecordingTransport: Aria2Transport {
    var calls: [(method: String, params: [JSONValue])] = []
    var nextResults: [JSONValue] = []

    nonisolated var kind: ActiveTransportKind { .https }

    func enqueueResult(_ value: JSONValue) {
        nextResults.append(value)
    }

    func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        calls.append((method, params))
        if !nextResults.isEmpty {
            return nextResults.removeFirst()
        }
        return .string("ok")
    }

    func close() async {}

    func recordedCalls() -> [(method: String, params: [JSONValue])] {
        calls
    }
}

@Suite("BitTorrent Seeding Completion Tests")
struct TorrentSeedingTests {
    @Test("DownloadTask.isSeedingCompleted matches only 100% active BitTorrent seeders")
    func seedingCompletedDetection() {
        let btInfo = BitTorrentInfo(name: "Ubuntu ISO")

        let completedSeeder = DownloadTask(
            gid: "bt-seeding",
            status: .active,
            totalLength: 1_000_000,
            completedLength: 1_000_000,
            isSeeder: true,
            infoHash: "abcdef123456",
            bittorrent: btInfo
        )
        #expect(completedSeeder.isSeedingCompleted == true)

        let stillDownloading = DownloadTask(
            gid: "bt-dl",
            status: .active,
            totalLength: 1_000_000,
            completedLength: 500_000,
            isSeeder: false,
            infoHash: "abcdef123456",
            bittorrent: btInfo
        )
        #expect(stillDownloading.isSeedingCompleted == false)

        let seederButIncomplete = DownloadTask(
            gid: "bt-partial",
            status: .active,
            totalLength: 1_000_000,
            completedLength: 999_999,
            isSeeder: true,
            infoHash: "abcdef123456",
            bittorrent: btInfo
        )
        #expect(seederButIncomplete.isSeedingCompleted == false)

        let metadataStub = DownloadTask(
            gid: "bt-meta",
            status: .active,
            totalLength: 100,
            completedLength: 100,
            isSeeder: true,
            infoHash: "abcdef123456",
            files: [DownloadFile(index: 1, path: "[METADATA]Ubuntu", length: 100, completedLength: 100, selected: true)]
        )
        #expect(metadataStub.isSeedingCompleted == false)

        let httpTask = DownloadTask(
            gid: "http-1",
            status: .active,
            totalLength: 1_000_000,
            completedLength: 1_000_000,
            isSeeder: true
        )
        #expect(httpTask.isSeedingCompleted == false)

        let alreadyComplete = DownloadTask(
            gid: "bt-done",
            status: .complete,
            totalLength: 1_000_000,
            completedLength: 1_000_000,
            isSeeder: true,
            infoHash: "abcdef123456",
            bittorrent: btInfo
        )
        #expect(alreadyComplete.isSeedingCompleted == false)

        let zeroLength = DownloadTask(
            gid: "bt-zero",
            status: .active,
            totalLength: 0,
            completedLength: 0,
            isSeeder: true,
            infoHash: "abcdef123456",
            bittorrent: btInfo
        )
        #expect(zeroLength.isSeedingCompleted == false)
    }

    @Test("Aria2Client.effectiveAddOptions injects seed-time=0 by default and respects overrides and opt-out")
    func effectiveAddOptionsBehavior() {
        let defaultApplied = Aria2Client.effectiveAddOptions(["dir": "/downloads"], stopSeedingOnComplete: true)
        #expect(defaultApplied["dir"] == "/downloads")
        #expect(defaultApplied["seed-time"] == "0")

        let explicitSeedTime = Aria2Client.effectiveAddOptions(["seed-time": "60"], stopSeedingOnComplete: true)
        #expect(explicitSeedTime["seed-time"] == "60")
        #expect(Aria2Client.hasExplicitSeedingOption(explicitSeedTime) == true)

        let explicitSeedRatio = Aria2Client.effectiveAddOptions(["seed-ratio": "2.0"], stopSeedingOnComplete: true)
        #expect(explicitSeedRatio["seed-ratio"] == "2.0")
        #expect(explicitSeedRatio["seed-time"] == nil)
        #expect(Aria2Client.hasExplicitSeedingOption(explicitSeedRatio) == true)

        let whitespaceSeedTime = Aria2Client.effectiveAddOptions(["seed-time": "   "], stopSeedingOnComplete: true)
        #expect(whitespaceSeedTime["seed-time"] == "0")

        let seedingEnabled = Aria2Client.effectiveAddOptions(["dir": "/downloads"], stopSeedingOnComplete: false)
        #expect(seedingEnabled["dir"] == "/downloads")
        #expect(seedingEnabled["seed-time"] == nil)
    }

    @Test("Aria2Client.finishSeeding stops only completed BT seeders and tolerates already-completed races")
    func finishSeedingMulticallAndRaceHandling() async throws {
        let profile = ServerProfile(name: "Test", rpcURLString: "https://aria2.example.com/jsonrpc")
        let config = ResolvedServerConfig(profile: profile, secrets: ServerSecrets())
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let recorder = SeedingRecordingTransport()
        let auto = AutoAria2Transport(preference: .http, httpTransport: recorder, wsTransport: recorder)
        let client = Aria2Client(config: config, endpoints: endpoints, transport: auto)

        let seeder1 = DownloadTask(
            gid: "seeder-1",
            status: .active,
            totalLength: 5000,
            completedLength: 5000,
            isSeeder: true,
            infoHash: "hash1"
        )
        let seeder2 = DownloadTask(
            gid: "seeder-2",
            status: .active,
            totalLength: 8000,
            completedLength: 8000,
            isSeeder: true,
            infoHash: "hash2"
        )
        let downloadingBT = DownloadTask(
            gid: "bt-active",
            status: .active,
            totalLength: 8000,
            completedLength: 4000,
            isSeeder: false,
            infoHash: "hash3"
        )
        let httpActive = DownloadTask(
            gid: "http-active",
            status: .active,
            totalLength: 8000,
            completedLength: 8000,
            isSeeder: false
        )

        // Simulate seeder-1 already completed by aria2 (not found) while seeder-2 is stopped cleanly.
        await recorder.enqueueResult(.array([
            .object(["code": .int(1), "message": .string("Active Download not found for GID#seeder-1")]),
            .array([.string("seeder-2")]),
        ]))

        let stopped = try await client.finishSeeding(tasks: [seeder1, seeder2, seeder1, downloadingBT, httpActive])
        #expect(stopped == ["seeder-2"])

        let calls = await recorder.recordedCalls()
        #expect(calls.count == 1)
        #expect(calls[0].method == "system.multicall")
        let subcalls = calls[0].params.first?.arrayValue ?? []
        #expect(subcalls.count == 2)
        #expect(subcalls[0]["methodName"]?.stringValue == "aria2.remove")
        #expect(subcalls[0]["params"]?.arrayValue == [.string("seeder-1")])
        #expect(subcalls[1]["methodName"]?.stringValue == "aria2.remove")
        #expect(subcalls[1]["params"]?.arrayValue == [.string("seeder-2")])

        // Unauthorized error must still propagate.
        await recorder.enqueueResult(.array([
            .object(["code": .int(1), "message": .string("Unauthorized")]),
        ]))
        await #expect(throws: Aria2Error.unauthorizedSecret) {
            _ = try await client.finishSeeding(tasks: [seeder2])
        }
    }

    @Test("Aria2Client.retry forwards stop-seeding options to aria2.addUri")
    func retryForwardsOptions() async throws {
        let profile = ServerProfile(name: "Test", rpcURLString: "https://aria2.example.com/jsonrpc")
        let config = ResolvedServerConfig(profile: profile, secrets: ServerSecrets())
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let recorder = SeedingRecordingTransport()
        let auto = AutoAria2Transport(preference: .http, httpTransport: recorder, wsTransport: recorder)
        let client = Aria2Client(config: config, endpoints: endpoints, transport: auto)

        let failedMagnet = DownloadTask(
            gid: "old-gid",
            status: .error,
            dir: "/downloads",
            files: [
                DownloadFile(
                    index: 1,
                    path: "",
                    length: 0,
                    completedLength: 0,
                    selected: true,
                    uris: [DownloadURI(uri: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567")]
                )
            ]
        )

        await recorder.enqueueResult(.string("new-gid"))
        await recorder.enqueueResult(.array([.string("OK")]))

        let opts = Aria2Client.effectiveAddOptions([:], stopSeedingOnComplete: true)
        let newGID = try await client.retry(task: failedMagnet, removeOriginal: true, options: opts)
        #expect(newGID == "new-gid")

        let calls = await recorder.recordedCalls()
        #expect(calls.count == 2)
        #expect(calls[0].method == "aria2.addUri")
        let sentOptions = calls[0].params.last?.objectValue
        #expect(sentOptions?["seed-time"]?.stringValue == "0")
        #expect(sentOptions?["dir"]?.stringValue == "/downloads")
    }
}

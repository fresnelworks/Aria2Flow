import Foundation
import Testing
@testable import Aria2Core

private actor RecordingTransport: Aria2Transport {
    nonisolated let kind: ActiveTransportKind = .https
    private var calls: [(method: String, params: [JSONValue])] = []

    func recordedCalls() -> [(method: String, params: [JSONValue])] {
        calls
    }

    func send(method: String, params: [JSONValue]) async throws -> JSONValue {
        calls.append((method, params))
        return .array([])
    }

    func close() async {}
}

@Suite("Failed Cleanup & Local File Deletion Tests")
struct FailedCleanupTests {
    @Test("clearFailedResults removes only error/removed GIDs in batches and preserves completed/active")
    func clearsOnlyFailedInChunks() async throws {
        let transport = RecordingTransport()
        let auto = AutoAria2Transport(preference: .http, httpTransport: transport, wsTransport: transport)
        let profile = ServerProfile(name: "NAS", rpcURLString: "https://nas.example.com/jsonrpc", transport: .http)
        let endpoints = try RPCURLBuilder.build(from: profile.rpcURLString)
        let client = Aria2Client(config: ResolvedServerConfig(profile: profile), endpoints: endpoints, transport: auto)

        var tasks: [DownloadTask] = [
            DownloadTask(gid: "active-1", status: .active),
            DownloadTask(gid: "done-1", status: .complete),
        ]
        // Create 125 failed tasks to verify >100 chunking into 2 multicalls
        for i in 0..<125 {
            tasks.append(DownloadTask(gid: "fail-\(i)", status: i % 2 == 0 ? .error : .removed))
        }

        let cleared = try await client.clearFailedResults(from: tasks)
        #expect(cleared == 125)

        let recorded = await transport.recordedCalls()
        #expect(recorded.count == 2)
        let firstBatch = recorded[0].params.first?.arrayValue ?? []
        let secondBatch = recorded[1].params.first?.arrayValue ?? []
        #expect(firstBatch.count == 100)
        #expect(secondBatch.count == 25)

        let allRemovedGIDs = (firstBatch + secondBatch).compactMap { $0["params"]?.arrayValue?.first?.stringValue }
        #expect(!allRemovedGIDs.contains("active-1"))
        #expect(!allRemovedGIDs.contains("done-1"))
        #expect(allRemovedGIDs.count == 125)
    }

    @Test("LocalFileCleaner deletes partial files and .aria2 control files safely and reports unmapped remote tasks")
    func deletesPartialAndControlFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let partialFile = tempDir.appendingPathComponent("broken.iso")
        let controlFile = tempDir.appendingPathComponent("broken.iso.aria2")
        let keepFile = tempDir.appendingPathComponent("keep.iso")
        try Data("partial".utf8).write(to: partialFile)
        try Data("ctrl".utf8).write(to: controlFile)
        try Data("keep".utf8).write(to: keepFile)

        let localProfile = ServerProfile(
            name: "Local",
            rpcURLString: "http://127.0.0.1:6800/jsonrpc",
            defaultDownloadDir: tempDir.path
        )
        let failedTask = DownloadTask(
            gid: "fail-1",
            status: .error,
            dir: tempDir.path,
            files: [DownloadFile(index: 1, path: partialFile.path, length: 100, completedLength: 10, selected: true)]
        )

        let report = LocalFileCleaner.deleteFiles(for: [failedTask], profile: localProfile, preferTrash: false)
        #expect(report.deletedFileCount == 1)
        #expect(report.deletedControlFileCount == 1)
        #expect(report.unmappedTaskCount == 0)
        #expect(report.errors.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: partialFile.path))
        #expect(!FileManager.default.fileExists(atPath: controlFile.path))
        #expect(FileManager.default.fileExists(atPath: keepFile.path))

        // Unmapped remote server should safely skip without error
        let remoteProfile = ServerProfile(
            name: "Remote",
            rpcURLString: "https://nas.example.com/jsonrpc",
            localMountPath: ""
        )
        let remoteReport = LocalFileCleaner.deleteFiles(for: [failedTask], profile: remoteProfile, preferTrash: false)
        #expect(remoteReport.deletedFileCount == 0)
        #expect(remoteReport.unmappedTaskCount == 1)
    }
}

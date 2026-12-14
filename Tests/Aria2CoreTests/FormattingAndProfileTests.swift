import Foundation
import Testing
@testable import Aria2Core

@Suite("Formatting, Bitfield, Path Mapping & Persistence Tests")
struct FormattingAndProfileTests {
    @Test("Decodes aria2 hex piece bitfield and downsamples buckets")
    func bitfieldDecoding() {
        let bits = ByteFormatting.decodeBitfield("f0a", totalPieces: 10)
        // f = 1111, 0 = 0000, a = 1010 -> first 10 bits: 1,1,1,1,0,0,0,0,1,0
        #expect(bits == [true, true, true, true, false, false, false, false, true, false])

        let buckets = ByteFormatting.bitfieldBuckets("ff00", totalPieces: 16, bucketCount: 2)
        #expect(buckets == [1.0, 0.0])
    }

    @Test("Maps remote NAS download path to local mounted SMB volume")
    func remoteToLocalPathMapping() {
        let mapped = ByteFormatting.mapToLocalURL(
            remoteFilePath: "/mnt/pool1/media/aria2/Movies/Sample.mkv",
            remoteBaseDir: "/mnt/pool1/media/aria2",
            localMountPath: "/Volumes/Media/aria2",
            isLoopback: false
        )
        #expect(mapped?.path == "/Volumes/Media/aria2/Movies/Sample.mkv")

        let unmappedRemote = ByteFormatting.mapToLocalURL(
            remoteFilePath: "/mnt/pool1/media/aria2/Movies/Sample.mkv",
            remoteBaseDir: "/mnt/pool1/media/aria2",
            localMountPath: "",
            isLoopback: false
        )
        #expect(unmappedRemote == nil)
    }

    @Test("Extracts readable CJK and magnet display names")
    func displayNames() {
        let magnetTask = DownloadTask(
            gid: "1234",
            status: .active,
            files: [
                DownloadFile(
                    index: 1,
                    path: "",
                    length: 0,
                    completedLength: 0,
                    selected: true,
                    uris: [DownloadURI(uri: "magnet:?xt=urn:btih:abc&dn=Ubuntu+24.04+LTS")]
                )
            ]
        )
        #expect(magnetTask.displayName == "Ubuntu 24.04 LTS")
    }

    @Test("ProfileRepository never writes secrets to servers.json on disk")
    func profilePersistenceSeparatesSecrets() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("servers.json")
        let secretStore = InMemorySecretStore()
        let repo = ProfileRepository(profilesFileURL: fileURL, secretStore: secretStore)

        let profile = ServerProfile(name: "Secure NAS", rpcURLString: "https://nas.example.com/jsonrpc")
        let secrets = ServerSecrets(rpcSecret: "super-secret-passphrase-!@#", proxyPasswordOrToken: "proxy-pw-xyz")

        let saved = try repo.save(profile, secrets: secrets, in: [])
        #expect(saved.count == 1)

        let diskJSON = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(!diskJSON.contains("super-secret-passphrase"))
        #expect(!diskJSON.contains("proxy-pw-xyz"))

        let resolved = repo.resolve(profile)
        #expect(resolved.secrets == secrets)
    }

    @Test("FileSecretStore enforces 0600 permissions and HybridSecretStore selects private file for ad-hoc builds")
    func fileAndHybridSecretStore() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let credsURL = tempDir.appendingPathComponent("credentials.json")
        let hybrid = HybridSecretStore(hasStableSigningIdentity: false, credentialsFileURL: credsURL)
        #expect(hybrid.activeKind == .privateFile)

        let id = UUID()
        let secrets = ServerSecrets(rpcSecret: "p@ss/123!", proxyPasswordOrToken: "tok-xyz")
        try hybrid.saveSecrets(secrets, for: id)

        let attrs = try FileManager.default.attributesOfItem(atPath: credsURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o600)

        let loaded = try hybrid.loadSecrets(for: id)
        #expect(loaded == secrets)

        try hybrid.deleteSecrets(for: id)
        let afterDelete = try hybrid.loadSecrets(for: id)
        #expect(afterDelete.isEmpty)
    }

    @Test("Active and failed magnet metadata tasks are never hidden; only completed stubs are hidden")
    func magnetMetadataVisibility() {
        let metaFile = DownloadFile(index: 1, path: "[METADATA]Ubuntu.iso", length: 0, completedLength: 0, selected: true)

        let activeMeta = DownloadTask(gid: "m1", status: .active, files: [metaFile])
        #expect(activeMeta.isFetchingMetadata == true)
        #expect(activeMeta.isMetadataOnly == false)

        let failedMeta = DownloadTask(gid: "m2", status: .error, errorCode: "12", errorMessage: "InfoHash already registered", files: [metaFile])
        #expect(failedMeta.isFetchingMetadata == false)
        #expect(failedMeta.isMetadataOnly == false)

        let completedStub = DownloadTask(gid: "m3", status: .complete, followedBy: ["t1"], files: [metaFile])
        #expect(completedStub.isFetchingMetadata == false)
        #expect(completedStub.isMetadataOnly == true)
    }
}

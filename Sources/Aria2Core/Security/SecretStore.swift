import Darwin
import Foundation
import Security

public enum SecretStorageKind: String, Sendable, Equatable {
    case keychain
    case privateFile
}

public protocol SecretStore: Sendable {
    func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws
    func loadSecrets(for serverID: UUID) throws -> ServerSecrets
    func deleteSecrets(for serverID: UUID) throws
}

/// Inspects the running binary's macOS code signature to distinguish certificate-signed builds
/// (Apple Developer ID / local cert) from ad-hoc (`codesign --sign -`) or unsigned builds.
public enum CodeSigningInspector {
    public static func hasStableSigningIdentity() -> Bool {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let selfCode = code else {
            return false
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let sCode = staticCode else {
            return false
        }
        var infoRef: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(sCode, flags, &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any] else {
            return false
        }
        if let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String, !teamID.isEmpty {
            return true
        }
        if let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate], !certs.isEmpty {
            return true
        }
        return false
    }
}

/// macOS Keychain-backed secret store used automatically when the app has a stable signing identity.
public final class KeychainSecretStore: SecretStore, Sendable {
    public let service: String

    public init(service: String = "io.github.aria2flow.secrets") {
        self.service = service
    }

    public func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        if secrets.isEmpty {
            try deleteSecrets(for: serverID)
            return
        }

        let data = try JSONEncoder().encode(secrets)
        let account = serverID.uuidString

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let updateAttrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: "Aria2Flow Server Credentials",
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrLabel as String] = "Aria2Flow Server Credentials"
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw Aria2Error.secretStoreError(Self.describe(addStatus))
            }
            return
        }

        throw Aria2Error.secretStoreError(Self.describe(updateStatus))
    }

    public func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return ServerSecrets()
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw Aria2Error.secretStoreError(Self.describe(status))
        }
        return try JSONDecoder().decode(ServerSecrets.self, from: data)
    }

    public func deleteSecrets(for serverID: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Aria2Error.secretStoreError(Self.describe(status))
        }
    }

    private static func describe(_ status: OSStatus) -> String {
        if let msg = SecCopyErrorMessageString(status, nil) as String? {
            return "\(msg) (\(status))"
        }
        return "OSStatus \(status)"
    }
}

/// Owner-only (`0600`) private file secret store used for ad-hoc / `$0` open-source builds
/// so macOS never interrupts users with legacy Keychain dialogs after updates.
public final class FileSecretStore: SecretStore, @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        var all = try readAllLocked()
        if secrets.isEmpty {
            if all.removeValue(forKey: serverID.uuidString) != nil {
                try writeAllLocked(all)
            }
            return
        }
        all[serverID.uuidString] = secrets
        try writeAllLocked(all)
    }

    public func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        lock.lock()
        defer { lock.unlock() }
        return try readAllLocked()[serverID.uuidString] ?? ServerSecrets()
    }

    public func deleteSecrets(for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        var all = try readAllLocked()
        if all.removeValue(forKey: serverID.uuidString) != nil {
            try writeAllLocked(all)
        }
    }

    private func readAllLocked() throws -> [String: ServerSecrets] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return [:]
        }
        do {
            let data = try Data(contentsOf: fileURL)
            if data.isEmpty {
                return [:]
            }
            return try JSONDecoder().decode([String: ServerSecrets].self, from: data)
        } catch {
            throw Aria2Error.secretStoreError("Failed to read credentials file: \(error.localizedDescription)")
        }
    }

    private func writeAllLocked(_ map: [String: ServerSecrets]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(map)

        // Create temporary sibling with 0600 permissions atomically before writing any credential bytes,
        // then rename over the target path so secrets are never world-readable even briefly.
        let tmpURL = dir.appendingPathComponent(".credentials.\(UUID().uuidString).tmp")
        let fd = Darwin.open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw Aria2Error.secretStoreError("Failed to create secure credentials file (errno \(errno)).")
        }

        var closed = false
        defer {
            if !closed {
                _ = Darwin.close(fd)
            }
        }

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuffer.count {
                let written = Darwin.write(fd, base.advanced(by: totalWritten), rawBuffer.count - totalWritten)
                if written < 0 {
                    if errno == EINTR { continue }
                    let err = errno
                    _ = Darwin.close(fd)
                    closed = true
                    _ = Darwin.unlink(tmpURL.path)
                    throw Aria2Error.secretStoreError("Failed to write credentials file (errno \(err)).")
                }
                totalWritten += written
            }
        }

        _ = Darwin.fsync(fd)
        let closeResult = Darwin.close(fd)
        closed = true
        guard closeResult == 0 else {
            let err = errno
            _ = Darwin.unlink(tmpURL.path)
            throw Aria2Error.secretStoreError("Failed to close credentials file (errno \(err)).")
        }

        guard Darwin.rename(tmpURL.path, fileURL.path) == 0 else {
            let err = errno
            _ = Darwin.unlink(tmpURL.path)
            throw Aria2Error.secretStoreError("Failed to commit credentials file (errno \(err)).")
        }
    }
}

/// Automatically uses macOS Keychain for certificate-signed builds (Apple Developer ID / local cert)
/// and an owner-only `0600` credentials file for ad-hoc / unsigned builds (zero Keychain prompts).
public final class HybridSecretStore: SecretStore, Sendable {
    public let activeKind: SecretStorageKind
    private let backend: any SecretStore

    public init(
        hasStableSigningIdentity: Bool = CodeSigningInspector.hasStableSigningIdentity(),
        keychainService: String = "io.github.aria2flow.secrets",
        credentialsFileURL: URL = ProfileRepository.defaultSupportDirectory().appendingPathComponent("credentials.json")
    ) {
        if hasStableSigningIdentity {
            self.activeKind = .keychain
            self.backend = KeychainSecretStore(service: keychainService)
        } else {
            self.activeKind = .privateFile
            self.backend = FileSecretStore(fileURL: credentialsFileURL)
        }
    }

    public static let activeStorageKind: SecretStorageKind =
        CodeSigningInspector.hasStableSigningIdentity() ? .keychain : .privateFile

    public func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        try backend.saveSecrets(secrets, for: serverID)
    }

    public func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        try backend.loadSecrets(for: serverID)
    }

    public func deleteSecrets(for serverID: UUID) throws {
        try backend.deleteSecrets(for: serverID)
    }
}

/// Thread-safe in-memory secret store for unit tests and previews.
public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UUID: ServerSecrets] = [:]

    public init() {}

    public func saveSecrets(_ secrets: ServerSecrets, for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        if secrets.isEmpty {
            storage.removeValue(forKey: serverID)
        } else {
            storage[serverID] = secrets
        }
    }

    public func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        lock.lock()
        defer { lock.unlock() }
        return storage[serverID] ?? ServerSecrets()
    }

    public func deleteSecrets(for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: serverID)
    }
}

/// Persists non-secret ServerProfiles to JSON on disk and keeps all credentials strictly in SecretStore.
public final class ProfileRepository: Sendable {
    public let profilesFileURL: URL
    public let secretStore: any SecretStore

    public init(profilesFileURL: URL, secretStore: any SecretStore = HybridSecretStore()) {
        self.profilesFileURL = profilesFileURL
        self.secretStore = secretStore
    }

    public static func defaultSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Aria2Flow", isDirectory: true)
    }

    public static func defaultRepository() -> ProfileRepository {
        let dir = defaultSupportDirectory()
        let profilesURL = dir.appendingPathComponent("servers.json")
        let credentialsURL = dir.appendingPathComponent("credentials.json")
        return ProfileRepository(
            profilesFileURL: profilesURL,
            secretStore: HybridSecretStore(credentialsFileURL: credentialsURL)
        )
    }

    public func loadProfiles() -> [ServerProfile] {
        guard let data = try? Data(contentsOf: profilesFileURL),
              let profiles = try? JSONDecoder().decode([ServerProfile].self, from: data),
              !profiles.isEmpty else {
            return [ServerProfile.defaultLocal()]
        }
        return profiles
    }

    public func saveProfiles(_ profiles: [ServerProfile]) throws {
        let dir = profilesFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profiles)
        try data.write(to: profilesFileURL, options: .atomic)
    }

    public func resolve(_ profile: ServerProfile) -> ResolvedServerConfig {
        let secrets = (try? secretStore.loadSecrets(for: profile.id)) ?? ServerSecrets()
        return ResolvedServerConfig(profile: profile, secrets: secrets)
    }

    /// Loads profile secrets strictly, propagating credential-store errors instead of substituting empty secrets.
    public func resolveStrict(_ profile: ServerProfile) throws -> ResolvedServerConfig {
        let secrets = try secretStore.loadSecrets(for: profile.id)
        return ResolvedServerConfig(profile: profile, secrets: secrets)
    }

    public func save(_ profile: ServerProfile, secrets: ServerSecrets, in existing: [ServerProfile]) throws -> [ServerProfile] {
        var updated = existing
        if let idx = updated.firstIndex(where: { $0.id == profile.id }) {
            updated[idx] = profile
        } else {
            updated.append(profile)
        }
        // Snapshot existing credentials strictly before mutating so a failed servers.json write
        // can reliably roll back and never leave new credentials paired with an old endpoint.
        let previousSecrets = try secretStore.loadSecrets(for: profile.id)
        try secretStore.saveSecrets(secrets, for: profile.id)
        do {
            try saveProfiles(updated)
        } catch let profileError {
            do {
                try secretStore.saveSecrets(previousSecrets, for: profile.id)
            } catch let rollbackError {
                throw Aria2Error.secretStoreError(
                    "Failed to save profiles (\(profileError.localizedDescription)) and failed to roll back credentials (\(rollbackError.localizedDescription))."
                )
            }
            throw profileError
        }
        return updated
    }

    public func delete(id: UUID, from existing: [ServerProfile]) throws -> [ServerProfile] {
        var updated = existing.filter { $0.id != id }
        if updated.isEmpty {
            updated = [ServerProfile.defaultLocal()]
        }
        try saveProfiles(updated)
        try? secretStore.deleteSecrets(for: id)
        return updated
    }
}

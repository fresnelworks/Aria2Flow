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
            try? deleteSecrets(for: serverID)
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

        var all = readAllLocked()
        if secrets.isEmpty {
            all.removeValue(forKey: serverID.uuidString)
        } else {
            all[serverID.uuidString] = secrets
        }
        try writeAllLocked(all)
    }

    public func loadSecrets(for serverID: UUID) throws -> ServerSecrets {
        lock.lock()
        defer { lock.unlock() }
        return readAllLocked()[serverID.uuidString] ?? ServerSecrets()
    }

    public func deleteSecrets(for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        var all = readAllLocked()
        if all.removeValue(forKey: serverID.uuidString) != nil {
            try writeAllLocked(all)
        }
    }

    private func readAllLocked() -> [String: ServerSecrets] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: ServerSecrets].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func writeAllLocked(_ map: [String: ServerSecrets]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(map)
        try data.write(to: fileURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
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

    public func save(_ profile: ServerProfile, secrets: ServerSecrets, in existing: [ServerProfile]) throws -> [ServerProfile] {
        var updated = existing
        if let idx = updated.firstIndex(where: { $0.id == profile.id }) {
            updated[idx] = profile
        } else {
            updated.append(profile)
        }
        try saveProfiles(updated)
        try secretStore.saveSecrets(secrets, for: profile.id)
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

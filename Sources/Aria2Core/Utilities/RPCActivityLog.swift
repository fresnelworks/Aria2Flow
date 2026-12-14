import Foundation

public struct RPCLogEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let method: String
    public let summary: String
    public let isError: Bool
    public let durationMs: Int?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        method: String,
        summary: String,
        isError: Bool = false,
        durationMs: Int? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.summary = summary
        self.isError = isError
        self.durationMs = durationMs
    }
}

/// Thread-safe ring buffer recording user-triggered RPC activity and transport errors
/// with automatic secret scrubbing so RPC tokens never appear in logs.
public final class RPCActivityLogger: @unchecked Sendable {
    public static let shared = RPCActivityLogger()

    private let lock = NSLock()
    private var storage: [RPCLogEntry] = []
    private let maxEntries: Int

    public init(maxEntries: Int = 250) {
        self.maxEntries = max(10, maxEntries)
    }

    public func record(
        method: String,
        summary: String,
        isError: Bool = false,
        durationMs: Int? = nil
    ) {
        let entry = RPCLogEntry(
            method: method,
            summary: Self.scrubSecrets(summary),
            isError: isError,
            durationMs: durationMs
        )
        lock.lock()
        defer { lock.unlock() }
        storage.append(entry)
        if storage.count > maxEntries {
            storage.removeFirst(storage.count - maxEntries)
        }
    }

    public func entries() -> [RPCLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }

    /// Redacts `token:<secret>` patterns and `Authorization` bearer/basic credentials.
    public static func scrubSecrets(_ text: String) -> String {
        var result = text
        let patterns = [
            #"token:[^\s"'@,&\]]+"#,
            #"Bearer\s+[A-Za-z0-9\-._~+/=]+"#,
            #"Basic\s+[A-Za-z0-9+/=]+"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                let replacement = pattern.hasPrefix("token:") ? "token:•••" : "•••"
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: replacement)
            }
        }
        return result
    }
}

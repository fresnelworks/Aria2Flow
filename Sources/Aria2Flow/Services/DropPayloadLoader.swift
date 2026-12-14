import Aria2Core
import Foundation
import UniformTypeIdentifiers

/// Collects all dropped file URLs, web URLs, and multi-line text links from a batch of
/// `NSItemProvider`s before invoking the completion handler once on `@MainActor`.
enum DropPayloadLoader {
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []

        func append(_ url: URL) {
            lock.lock()
            urls.append(url)
            lock.unlock()
        }

        func append(contentsOf list: [URL]) {
            lock.lock()
            urls.append(contentsOf: list)
            lock.unlock()
        }

        func snapshot() -> [URL] {
            lock.lock()
            defer { lock.unlock() }
            var seen = Set<String>()
            return urls.filter { seen.insert($0.absoluteString).inserted }
        }
    }

    @discardableResult
    static func load(providers: [NSItemProvider], onComplete: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let group = DispatchGroup()
        let collector = Collector()
        var matched = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matched = true
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        collector.append(url)
                    } else if let url = item as? URL {
                        collector.append(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                matched = true
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        collector.append(url)
                    } else if let url = item as? URL {
                        collector.append(url)
                    } else if let str = item as? String, let url = Self.parseDroppedURL(str) {
                        collector.append(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                matched = true
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    let text: String?
                    if let str = item as? String {
                        text = str
                    } else if let data = item as? Data {
                        text = String(data: data, encoding: .utf8)
                    } else {
                        text = nil
                    }
                    guard let text else { return }
                    let parsed = text
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .compactMap(Self.parseDroppedURL)
                    collector.append(contentsOf: parsed)
                }
            }
        }

        if matched {
            group.notify(queue: .main) {
                let all = collector.snapshot()
                guard !all.isEmpty else { return }
                Task { @MainActor in
                    onComplete(all)
                }
            }
        }
        return matched
    }

    private static func parseDroppedURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = URL(string: trimmed), direct.scheme != nil {
            return direct
        }
        // Escape only non-ASCII / spaces without double-encoding existing `%XX` escapes
        let escaped = RPCURLBuilder.escapeNonASCII(trimmed)
        if let url = URL(string: escaped), url.scheme != nil {
            return url
        }
        return nil
    }
}

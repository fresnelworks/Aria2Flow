import Foundation

public enum TrackerListSource: String, CaseIterable, Identifiable, Sendable {
    case domains = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt"
    case allDomains = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all.txt"
    case allIP = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all_ip.txt"

    public var id: String { rawValue }

    public var key: String {
        switch self {
        case .domains: return "best"
        case .allDomains: return "all"
        case .allIP: return "all_ip"
        }
    }

    public static func fromKey(_ key: String) -> TrackerListSource {
        switch key {
        case "all": return .allDomains
        case "all_ip": return .allIP
        default: return .domains
        }
    }

    public func title(zh: Bool) -> String {
        switch self {
        case .domains: return zh ? "精选 (Best)" : "Best (Recommended)"
        case .allDomains: return zh ? "完整域名 (All)" : "All Domains"
        case .allIP: return zh ? "完整含 IP (All IP)" : "All (IP)"
        }
    }
}

public enum TrackerProtocol: String, CaseIterable, Identifiable, Sendable {
    case udp
    case https
    case http
    case ws

    public var id: String { rawValue }
    public var label: String { rawValue.uppercased() }
}

public enum TrackerListFetcher {
    public static func fetch(
        source: TrackerListSource = .domains,
        allowedSchemes: Set<String> = ["udp", "https", "http", "ws"]
    ) async throws -> [String] {
        guard let url = URL(string: source.rawValue) else {
            throw Aria2Error.invalidURL(source.rawValue)
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw Aria2Error.connectionFailed("Failed to download tracker list.")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw Aria2Error.decodingError("Invalid UTF-8 tracker list.")
        }
        return parse(text, allowedSchemes: allowedSchemes)
    }

    public static func parse(
        _ text: String,
        allowedSchemes: Set<String> = ["udp", "https", "http", "ws"]
    ) -> [String] {
        let normalizedSchemes = Set(allowedSchemes.map { $0.lowercased() })
        var seen = Set<String>()
        var result: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            guard normalizedSchemes.contains(where: { lower.hasPrefix($0 + "://") }) else { continue }
            if seen.insert(line).inserted {
                result.append(line)
            }
        }
        return result
    }
}

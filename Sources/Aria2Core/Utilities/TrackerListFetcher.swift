import Foundation

public enum TrackerListSource: String, CaseIterable, Sendable {
    case domains = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt"
    case allDomains = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all.txt"
    case allIP = "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all_ip.txt"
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
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                guard !line.isEmpty else { return false }
                return allowedSchemes.contains { line.lowercased().hasPrefix($0 + "://") }
            }
    }
}

import AppKit
import Foundation
import FresnelKit
import Observation

@MainActor
@Observable
final class UpdaterService {
    private static let appcastJSONURL = URL(string: "https://fresnelworks.com/aria2flow/appcast.json")!
    private static let releasesURL = URL(string: "https://github.com/fresnelworks/Aria2Flow/releases")!

    private let core: FresnelSparkleUpdater

    private(set) var isCheckingFallback: Bool = false
    private(set) var fallbackStatusMessage: String?
    private var preferredIsZH: Bool?

    var isAvailable: Bool {
        core.isSparkleActive
    }

    var automaticallyChecksForUpdates: Bool {
        get { core.automaticallyChecksForUpdates }
        set { core.automaticallyChecksForUpdates = newValue }
    }

    var canCheckForUpdates: Bool {
        core.isSparkleActive ? core.canCheckForUpdates : !isCheckingFallback
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    init() {
        self.core = FresnelSparkleUpdater(policy: .automatic)
        self.core.fallbackCheckHandler = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.checkViaAppcastJSON()
            }
        }
    }

    func checkForUpdates(isZH: Bool? = nil) {
        preferredIsZH = isZH
        fallbackStatusMessage = nil
        core.checkForUpdates()
    }

    private struct AppcastManifest: Decodable {
        let version: String
        let url: String?
        let notes_url: String?
    }

    private func checkViaAppcastJSON() async {
        guard !isCheckingFallback else { return }
        isCheckingFallback = true
        defer { isCheckingFallback = false }

        let isZH = preferredIsZH ?? (Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true)
        do {
            var req = URLRequest(url: Self.appcastJSONURL)
            req.timeoutInterval = 10
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                fallbackStatusMessage = isZH ? "暂时无法获取更新清单，请稍后重试。" : "Unable to reach update feed right now."
                return
            }
            let manifest = try JSONDecoder().decode(AppcastManifest.self, from: data)
            if Self.isVersion(manifest.version, newerThan: currentVersion) {
                fallbackStatusMessage = isZH
                    ? "发现新版本 v\(manifest.version)，正在打开发布页…"
                    : "New version v\(manifest.version) available — opening releases…"
                if let targetStr = manifest.notes_url ?? manifest.url, let url = URL(string: targetStr) {
                    NSWorkspace.shared.open(url)
                } else {
                    NSWorkspace.shared.open(Self.releasesURL)
                }
            } else {
                fallbackStatusMessage = isZH
                    ? "当前已是最新版本（v\(currentVersion)）。"
                    : "You’re up to date (v\(currentVersion))."
            }
        } catch {
            fallbackStatusMessage = isZH
                ? "无法连接更新服务器，请检查网络或使用 Homebrew 更新。"
                : "Could not connect to update server. Check network or update via Homebrew."
        }
    }

    private static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
        let b = current.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}

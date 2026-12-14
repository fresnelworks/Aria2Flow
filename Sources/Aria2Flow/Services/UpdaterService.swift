import Foundation
import Observation
import Sparkle

@MainActor
@Observable
final class UpdaterService {
    let isAvailable: Bool
    var automaticallyChecksForUpdates: Bool = false {
        didSet {
            guard let updater = updaterController?.updater,
                  updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    var canCheckForUpdates: Bool = false

    private var updaterController: SPUStandardUpdaterController?
    private var canCheckObservation: NSKeyValueObservation?
    private var autoCheckObservation: NSKeyValueObservation?

    init() {
        let isAppBundle = Bundle.main.bundleURL.pathExtension == "app"
        let feedURL = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String) ?? ""
        let edKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String) ?? ""
        let isConfigured = !feedURL.isEmpty && !edKey.isEmpty && !edKey.hasPrefix("__")

        if isAppBundle && isConfigured {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
            self.updaterController = controller
            self.isAvailable = true
            self.canCheckForUpdates = controller.updater.canCheckForUpdates
            self.automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
            self.canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
                let value = change.newValue
                Task { @MainActor [weak self] in
                    if let value {
                        self?.canCheckForUpdates = value
                    }
                }
            }
            self.autoCheckObservation = controller.updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { [weak self] _, change in
                let value = change.newValue
                Task { @MainActor [weak self] in
                    if let value, let self, self.automaticallyChecksForUpdates != value {
                        self.automaticallyChecksForUpdates = value
                    }
                }
            }
        } else {
            self.updaterController = nil
            self.isAvailable = false
            self.canCheckForUpdates = false
            self.automaticallyChecksForUpdates = false
        }
    }

    func checkForUpdates() {
        updaterController?.checkForUpdates(nil)
    }
}

import Foundation
import FresnelKit
import Observation

@MainActor
@Observable
final class UpdaterService {
    private let core: FresnelSparkleUpdater

    var isAvailable: Bool {
        core.isSparkleActive
    }

    var automaticallyChecksForUpdates: Bool {
        get { core.automaticallyChecksForUpdates }
        set { core.automaticallyChecksForUpdates = newValue }
    }

    var canCheckForUpdates: Bool {
        core.isSparkleActive && core.canCheckForUpdates
    }

    init() {
        self.core = FresnelSparkleUpdater(policy: .automatic)
    }

    func checkForUpdates() {
        core.checkForUpdates()
    }
}

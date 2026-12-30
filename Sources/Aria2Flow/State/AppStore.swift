import AppKit
import Aria2Core
import Foundation
import Observation
import ServiceManagement

enum DownloadFilter: String, CaseIterable, Identifiable, Hashable {
    case all
    case downloading
    case waiting
    case completed
    case failed

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .all: return tr(zh, "All Downloads", "全部下载")
        case .downloading: return tr(zh, "Downloading", "下载中")
        case .waiting: return tr(zh, "Waiting & Paused", "等待与暂停")
        case .completed: return tr(zh, "Completed", "已完成")
        case .failed: return tr(zh, "Failed & Removed", "失败与已移除")
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "tray.full"
        case .downloading: return "arrow.down.circle.fill"
        case .waiting: return "pause.circle"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }
}

enum DownloadSortOrder: String, CaseIterable, Identifiable {
    case defaultOrder
    case dateAdded
    case name
    case progress
    case speed
    case size

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .defaultOrder: return tr(zh, "Default", "默认")
        case .dateAdded: return tr(zh, "Date Added", "添加时间")
        case .name: return tr(zh, "Name", "名称")
        case .progress: return tr(zh, "Progress", "进度")
        case .speed: return tr(zh, "Speed", "速度")
        case .size: return tr(zh, "Size", "大小")
        }
    }
}

enum ListDensity: String, CaseIterable, Identifiable {
    case comfortable
    case compact

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .comfortable: return tr(zh, "Comfortable", "舒适")
        case .compact: return tr(zh, "Compact", "紧凑")
        }
    }
}

enum AppViewMode: String, CaseIterable, Identifiable {
    case minimal
    case full

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .minimal: return tr(zh, "Minimal", "极简")
        case .full: return tr(zh, "Full", "完整")
        }
    }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected(transport: ActiveTransportKind, version: String)
    case error(String)
}

struct SpeedSample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let downloadBytesPerSec: Int64
    let uploadBytesPerSec: Int64
}

struct ServerEditorContext: Identifiable {
    let id = UUID()
    let profile: ServerProfile
    let secrets: ServerSecrets
    let isNew: Bool
}

struct AddDownloadsResult {
    let addedCount: Int
    let remainingURIs: [String]
    let remainingFiles: [URL]

    var succeededAll: Bool {
        addedCount > 0 && remainingURIs.isEmpty && remainingFiles.isEmpty
    }
}

private struct ServerSessionState {
    var connectionState: ConnectionState = .disconnected
    var tasks: [DownloadTask] = []
    var filterCounts: [DownloadFilter: Int] = [:]
    var globalStat: GlobalStat = GlobalStat()
    var globalSpeedHistory: [SpeedSample] = []
    var taskSpeedHistory: [String: [SpeedSample]] = [:]
    var hasCompletedInitialSnapshot: Bool = false
    var knownTaskGIDs: Set<String> = []
    var knownActiveGIDs: Set<String> = []
    var knownWaitingGIDs: Set<String> = []
    var knownNonStoppedGIDs: Set<String> = []
    var knownCompletedGIDs: Set<String> = []
    var recentlyAddedGIDs: Set<String> = []
    var seedingOverrideGIDs: Set<String> = []
    var autoFinishSeedingInFlightGIDs: Set<String> = []
    var autoFinishSeedingAttempts: [String: Int] = [:]
}

@MainActor
@Observable
final class AppStore {
    // MARK: - Persisted Preferences
    var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "aria2flow.language") }
    }
    var density: ListDensity {
        didSet { UserDefaults.standard.set(density.rawValue, forKey: "aria2flow.density") }
    }
    var viewMode: AppViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "aria2flow.viewMode") }
    }
    var enableNotifications: Bool {
        didSet { UserDefaults.standard.set(enableNotifications, forKey: "aria2flow.notifications") }
    }
    var notifyOnDownloadStart: Bool {
        didSet { UserDefaults.standard.set(notifyOnDownloadStart, forKey: "aria2flow.notifyOnDownloadStart") }
    }
    var startHiddenInMenuBar: Bool {
        didSet { UserDefaults.standard.set(startHiddenInMenuBar, forKey: "aria2flow.startHiddenInMenuBar") }
    }
    var autoStartLocalDaemon: Bool {
        didSet { UserDefaults.standard.set(autoStartLocalDaemon, forKey: "aria2flow.autoStartLocal") }
    }
    var autoStopLocalDaemonOnQuit: Bool {
        didSet { UserDefaults.standard.set(autoStopLocalDaemonOnQuit, forKey: "aria2flow.autoStopLocalOnQuit") }
    }
    var customAria2cPath: String {
        didSet { UserDefaults.standard.set(customAria2cPath, forKey: "aria2flow.customAria2cPath") }
    }
    var deleteFilesWhenClearingFailed: Bool {
        didSet { UserDefaults.standard.set(deleteFilesWhenClearingFailed, forKey: "aria2flow.deleteFilesOnClearFailed") }
    }
    var keepRunningInMenuBar: Bool {
        didSet { UserDefaults.standard.set(keepRunningInMenuBar, forKey: "aria2flow.keepRunningInMenuBar") }
    }
    var showDockIconSpeed: Bool {
        didSet {
            UserDefaults.standard.set(showDockIconSpeed, forKey: "aria2flow.showDockIconSpeed")
            updateDockBadge()
        }
    }
    var trackerSourceKey: String {
        didSet { UserDefaults.standard.set(trackerSourceKey, forKey: "aria2flow.trackerSource") }
    }
    var trackerProtocols: Set<String> {
        didSet { UserDefaults.standard.set(Array(trackerProtocols).sorted(), forKey: "aria2flow.trackerProtocols") }
    }
    var stopSeedingOnComplete: Bool {
        didSet {
            UserDefaults.standard.set(stopSeedingOnComplete, forKey: "aria2flow.stopSeedingOnComplete")
            if stopSeedingOnComplete && !oldValue {
                finishCompletedSeedersAcrossAllServers()
            }
        }
    }

    var isZH: Bool { language.isChinese }

    // MARK: - Servers & Connection
    var profiles: [ServerProfile] = []
    var selectedServerID: UUID
    var connectionState: ConnectionState = .disconnected
    var serverConnectionStates: [UUID: ConnectionState] = [:]
    var serverStats: [UUID: GlobalStat] = [:]
    var localDaemonStatus: LocalDaemonStatus?

    // MARK: - Live Download State
    var tasks: [DownloadTask] = []
    private(set) var filteredTasks: [DownloadTask] = []
    var filterCounts: [DownloadFilter: Int] = [:]
    var isClearingFailed: Bool = false
    var globalStat: GlobalStat = GlobalStat()
    var globalSpeedHistory: [SpeedSample] = []
    var taskSpeedHistory: [String: [SpeedSample]] = [:]

    // MARK: - UI Navigation & Selection
    var selectedFilter: DownloadFilter = .all {
        didSet { if oldValue != selectedFilter { recomputeDisplayedTasks() } }
    }
    var searchQuery: String = "" {
        didSet { if oldValue != searchQuery { recomputeDisplayedTasks() } }
    }
    var sortOrder: DownloadSortOrder = .defaultOrder {
        didSet { if oldValue != sortOrder { recomputeDisplayedTasks() } }
    }
    var sortAscending: Bool = false {
        didSet { if oldValue != sortAscending { recomputeDisplayedTasks() } }
    }
    var selectedTaskIDs: Set<String> = []
    var showInspector: Bool = false
    var showAddDownloadSheet: Bool = false
    var pendingDroppedURIs: [String] = []
    var pendingDroppedFiles: [URL] = []
    var serverEditorContext: ServerEditorContext?
    var showActivityLogSheet: Bool = false
    var bannerMessage: String?
    var bannerIsError: Bool = false

    // MARK: - Inspector Live Details
    var inspectedTaskGID: String?
    var inspectedFiles: [DownloadFile] = []
    var inspectedPeers: [PeerInfo] = []
    var inspectedOptions: [String: String] = [:]
    var isLoadingInspector: Bool = false

    // MARK: - Global Options
    var globalOptions: [String: String] = [:]
    var isLoadingGlobalOptions: Bool = false

    // MARK: - Services
    let repository: ProfileRepository
    let localDaemon: LocalAria2Manager
    let updater: UpdaterService
    let timestampTracker: TaskTimestampTracker

    private var clients: [UUID: Aria2Client] = [:]
    private var sessions: [UUID: ServerSessionState] = [:]
    private var connectTasks: [UUID: Task<Void, Never>] = [:]
    private var serverGenerations: [UUID: Int] = [:]
    private var pollTasks: [UUID: Task<Void, Never>] = [:]
    private var refreshingServerIDs: Set<UUID> = []
    private var inspectorLoadGeneration: Int = 0
    private var globalOptionsLoadGeneration: Int = 0
    private var lastDockBadgeLabel: String?
    private var hasBootstrapped: Bool = false
    private var bannerDismissTask: Task<Void, Never>?

    private var client: Aria2Client? {
        clients[selectedServerID]
    }

    var aggregateDownloadSpeed: Int64 {
        var total: Int64 = 0
        for (id, stat) in serverStats {
            if case .connected = serverConnectionStates[id] {
                total += stat.downloadSpeed
            }
        }
        return total
    }

    var aggregateActiveCount: Int {
        var total = 0
        for (id, stat) in serverStats {
            if case .connected = serverConnectionStates[id] {
                total += stat.numActive
            }
        }
        return total
    }

    func connectionState(for serverID: UUID) -> ConnectionState {
        serverConnectionStates[serverID] ?? .disconnected
    }

    func globalStat(for serverID: UUID) -> GlobalStat {
        serverStats[serverID] ?? GlobalStat()
    }

    init(
        repository: ProfileRepository = .defaultRepository(),
        localDaemon: LocalAria2Manager = LocalAria2Manager(),
        updater: UpdaterService = UpdaterService(),
        timestampTracker: TaskTimestampTracker = TaskTimestampTracker()
    ) {
        self.repository = repository
        self.localDaemon = localDaemon
        self.updater = updater
        self.timestampTracker = timestampTracker

        let savedLang = UserDefaults.standard.string(forKey: "aria2flow.language") ?? "system"
        self.language = AppLanguage(rawValue: savedLang) ?? .system

        let savedDensity = UserDefaults.standard.string(forKey: "aria2flow.density") ?? "comfortable"
        self.density = ListDensity(rawValue: savedDensity) ?? .comfortable

        let savedViewMode = UserDefaults.standard.string(forKey: "aria2flow.viewMode") ?? "minimal"
        self.viewMode = AppViewMode(rawValue: savedViewMode) ?? .minimal

        if UserDefaults.standard.object(forKey: "aria2flow.notifications") == nil {
            self.enableNotifications = true
        } else {
            self.enableNotifications = UserDefaults.standard.bool(forKey: "aria2flow.notifications")
        }
        if UserDefaults.standard.object(forKey: "aria2flow.notifyOnDownloadStart") == nil {
            self.notifyOnDownloadStart = true
        } else {
            self.notifyOnDownloadStart = UserDefaults.standard.bool(forKey: "aria2flow.notifyOnDownloadStart")
        }
        self.startHiddenInMenuBar = UserDefaults.standard.bool(forKey: "aria2flow.startHiddenInMenuBar")

        self.autoStartLocalDaemon = UserDefaults.standard.bool(forKey: "aria2flow.autoStartLocal")
        self.autoStopLocalDaemonOnQuit = UserDefaults.standard.bool(forKey: "aria2flow.autoStopLocalOnQuit")
        self.customAria2cPath = UserDefaults.standard.string(forKey: "aria2flow.customAria2cPath") ?? ""
        self.deleteFilesWhenClearingFailed = UserDefaults.standard.bool(forKey: "aria2flow.deleteFilesOnClearFailed")
        if UserDefaults.standard.object(forKey: "aria2flow.keepRunningInMenuBar") == nil {
            self.keepRunningInMenuBar = true
        } else {
            self.keepRunningInMenuBar = UserDefaults.standard.bool(forKey: "aria2flow.keepRunningInMenuBar")
        }
        if UserDefaults.standard.object(forKey: "aria2flow.showDockIconSpeed") == nil {
            self.showDockIconSpeed = true
        } else {
            self.showDockIconSpeed = UserDefaults.standard.bool(forKey: "aria2flow.showDockIconSpeed")
        }
        self.trackerSourceKey = UserDefaults.standard.string(forKey: "aria2flow.trackerSource") ?? "best"
        if let savedProtocols = UserDefaults.standard.stringArray(forKey: "aria2flow.trackerProtocols"), !savedProtocols.isEmpty {
            self.trackerProtocols = Set(savedProtocols)
        } else {
            self.trackerProtocols = ["udp", "https", "http", "ws"]
        }
        if UserDefaults.standard.object(forKey: "aria2flow.stopSeedingOnComplete") == nil {
            self.stopSeedingOnComplete = true
        } else {
            self.stopSeedingOnComplete = UserDefaults.standard.bool(forKey: "aria2flow.stopSeedingOnComplete")
        }

        let loaded = repository.loadProfiles()
        self.profiles = loaded
        if let savedServerRaw = UserDefaults.standard.string(forKey: "aria2flow.selectedServerID"),
           let savedUUID = UUID(uuidString: savedServerRaw),
           loaded.contains(where: { $0.id == savedUUID }) {
            self.selectedServerID = savedUUID
        } else {
            self.selectedServerID = loaded[0].id
        }
    }

    var selectedProfile: ServerProfile {
        profiles.first(where: { $0.id == selectedServerID }) ?? profiles[0]
    }

    var selectedTasks: [DownloadTask] {
        filteredTasks.filter { selectedTaskIDs.contains($0.gid) }
    }

    var canPauseSelected: Bool {
        selectedTasks.contains { $0.status == .active || $0.status == .waiting }
    }

    var canResumeSelected: Bool {
        selectedTasks.contains { $0.status == .paused }
    }

    var canTogglePauseSelected: Bool {
        canPauseSelected || canResumeSelected
    }

    var primarySelectedTask: DownloadTask? {
        let visibleSelected = selectedTasks
        return visibleSelected.count == 1 ? visibleSelected.first : nil
    }

    private func recomputeDisplayedTasks() {
        let byFilter: [DownloadTask]
        if selectedFilter == .all {
            byFilter = tasks
        } else {
            byFilter = tasks.filter { task in
                switch selectedFilter {
                case .all: return true
                case .downloading: return task.status == .active
                case .waiting: return task.status == .waiting || task.status == .paused
                case .completed: return task.status == .complete
                case .failed: return task.status == .error || task.status == .removed
                }
            }
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let bySearch: [DownloadTask]
        if query.isEmpty {
            bySearch = byFilter
        } else {
            bySearch = byFilter.filter { task in
                task.displayName.lowercased().contains(query)
                    || task.gid.lowercased().contains(query)
                    || (task.primaryURI?.lowercased().contains(query) ?? false)
                    || (task.errorMessage?.lowercased().contains(query) ?? false)
            }
        }

        let sorted: [DownloadTask]
        switch sortOrder {
        case .defaultOrder:
            sorted = sortAscending ? Array(bySearch.reversed()) : bySearch
        case .dateAdded:
            sorted = bySearch.sorted {
                let lhs = timestampTracker.timestamp(for: $0.gid)
                let rhs = timestampTracker.timestamp(for: $1.gid)
                if lhs == rhs {
                    return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                }
                return sortAscending ? (lhs < rhs) : (lhs > rhs)
            }
        case .name:
            sorted = bySearch.sorted {
                let cmp = $0.displayName.localizedStandardCompare($1.displayName)
                return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        case .progress:
            sorted = bySearch.sorted { sortAscending ? ($0.progress < $1.progress) : ($0.progress > $1.progress) }
        case .speed:
            sorted = bySearch.sorted { sortAscending ? ($0.downloadSpeed < $1.downloadSpeed) : ($0.downloadSpeed > $1.downloadSpeed) }
        case .size:
            sorted = bySearch.sorted { sortAscending ? ($0.totalLength < $1.totalLength) : ($0.totalLength > $1.totalLength) }
        }

        if filteredTasks != sorted {
            filteredTasks = sorted
        }
        if !selectedTaskIDs.isEmpty {
            let visibleGIDs = Set(sorted.map(\.gid))
            let pruned = selectedTaskIDs.intersection(visibleGIDs)
            if pruned != selectedTaskIDs {
                selectedTaskIDs = pruned
            }
        }
    }

    func canRevealTask(_ task: DownloadTask) -> Bool {
        guard task.primaryPath != nil else { return false }
        return selectedProfile.isLoopback || !selectedProfile.localMountPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canDeleteLocalFilesOnSelectedServer: Bool {
        selectedProfile.isLoopback || !selectedProfile.localMountPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var failedTasks: [DownloadTask] {
        tasks.filter { $0.status.isFailed }
    }

    func count(for filter: DownloadFilter) -> Int {
        filterCounts[filter] ?? 0
    }

    private static func computeFilterCounts(for taskList: [DownloadTask]) -> [DownloadFilter: Int] {
        var downloading = 0
        var waiting = 0
        var completed = 0
        var failed = 0
        for task in taskList {
            switch task.status {
            case .active: downloading += 1
            case .waiting, .paused: waiting += 1
            case .complete: completed += 1
            case .error, .removed: failed += 1
            }
        }
        return [
            .all: taskList.count,
            .downloading: downloading,
            .waiting: waiting,
            .completed: completed,
            .failed: failed,
        ]
    }

    // MARK: - Lifecycle

    func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        NotificationService.shared.requestAuthorizationIfNeeded()
        Task {
            await refreshLocalDaemonStatus()
            if autoStartLocalDaemon && profiles.contains(where: \.isLocalManaged) {
                let started = await startLocalDaemon(silentIfMissing: true, reconnect: false)
                if started {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            // Connect to all configured servers concurrently for seamless 0ms switching
            for profile in profiles {
                connectInBackground(to: profile.id)
            }
        }
    }

    func shutdownOnQuit() {
        for task in pollTasks.values { task.cancel() }
        pollTasks.removeAll()
        for task in connectTasks.values { task.cancel() }
        connectTasks.removeAll()
        let activeClients = Array(clients.values)
        clients.removeAll()
        Task {
            for c in activeClients {
                await c.close()
            }
        }
    }

    /// Seamless 0ms switch: projects the target server's live cached session immediately
    /// without tearing down any other server's connection.
    func selectServer(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        if id == selectedServerID {
            if clients[id] == nil {
                connectInBackground(to: id)
            } else {
                Task { await refreshServer(id) }
            }
            return
        }

        selectedServerID = id
        UserDefaults.standard.set(id.uuidString, forKey: "aria2flow.selectedServerID")
        clearServerScopedUIState(clearSelection: true)

        projectSessionToSelectedView(id)

        if clients[id] == nil {
            connectInBackground(to: id)
        } else {
            // Kick off an immediate refresh & switch this server to foreground polling cadence
            Task { await refreshServer(id) }
        }
    }

    private func clearServerScopedUIState(clearSelection: Bool) {
        if clearSelection {
            selectedTaskIDs.removeAll()
        }
        inspectorLoadGeneration += 1
        inspectedTaskGID = nil
        inspectedFiles.removeAll()
        inspectedPeers.removeAll()
        inspectedOptions.removeAll()
        isLoadingInspector = false
        globalOptionsLoadGeneration += 1
        globalOptions.removeAll()
        isLoadingGlobalOptions = false
    }

    private func projectSessionToSelectedView(_ id: UUID) {
        let state = sessions[id] ?? ServerSessionState()
        if connectionState != state.connectionState {
            connectionState = state.connectionState
        }
        if tasks != state.tasks {
            tasks = state.tasks
            filterCounts = state.filterCounts
            recomputeDisplayedTasks()
        } else if filterCounts != state.filterCounts {
            filterCounts = state.filterCounts
        }
        if globalStat != state.globalStat {
            globalStat = state.globalStat
        }
        globalSpeedHistory = state.globalSpeedHistory
        taskSpeedHistory = state.taskSpeedHistory
    }

    private func connectInBackground(to serverID: UUID) {
        connectTasks[serverID]?.cancel()
        connectTasks[serverID] = Task { [weak self] in
            await self?.connect(to: serverID)
        }
    }

    private func disconnectServer(_ serverID: UUID) {
        serverGenerations[serverID] = (serverGenerations[serverID] ?? 0) + 1
        connectTasks.removeValue(forKey: serverID)?.cancel()
        pollTasks.removeValue(forKey: serverID)?.cancel()
        refreshingServerIDs.remove(serverID)
        sessions.removeValue(forKey: serverID)
        serverConnectionStates.removeValue(forKey: serverID)
        serverStats.removeValue(forKey: serverID)
        if let oldClient = clients.removeValue(forKey: serverID) {
            Task { await oldClient.close() }
        }
        updateDockBadge()
    }

    func connect(to serverID: UUID) async {
        let gen = (serverGenerations[serverID] ?? 0) + 1
        serverGenerations[serverID] = gen

        pollTasks.removeValue(forKey: serverID)?.cancel()
        if let previousClient = clients.removeValue(forKey: serverID) {
            await previousClient.close()
        }

        guard serverGenerations[serverID] == gen, !Task.isCancelled else { return }
        guard let profile = profiles.first(where: { $0.id == serverID }) else { return }

        var session = sessions[serverID] ?? ServerSessionState()
        session.connectionState = .connecting
        sessions[serverID] = session
        serverConnectionStates[serverID] = .connecting
        if serverID == selectedServerID {
            connectionState = .connecting
        }

        let resolved = repository.resolve(profile)
        var createdClient: Aria2Client?
        do {
            let newClient = try Aria2Client(config: resolved) { [weak self] method, _ in
                if method.hasPrefix("aria2.on") {
                    Task { @MainActor [weak self] in
                        await self?.refreshServer(serverID)
                    }
                }
            }
            createdClient = newClient
            clients[serverID] = newClient
            let diag = try await newClient.testConnection()
            guard serverGenerations[serverID] == gen, !Task.isCancelled else {
                await newClient.close()
                return
            }
            let connectedState: ConnectionState = .connected(transport: diag.transport, version: diag.version)
            setConnectionState(connectedState, for: serverID)
            await refreshServer(serverID)
            guard serverGenerations[serverID] == gen, !Task.isCancelled else { return }
            startPolling(for: serverID, intervalSeconds: profile.refreshIntervalSeconds)
        } catch is CancellationError {
            if let createdClient, serverGenerations[serverID] != gen {
                await createdClient.close()
            }
        } catch {
            guard serverGenerations[serverID] == gen, !Task.isCancelled else {
                if let createdClient {
                    await createdClient.close()
                }
                return
            }
            setConnectionState(.error(localizedErrorText(error, zh: isZH)), for: serverID)
            if clients[serverID] != nil {
                startPolling(for: serverID, intervalSeconds: max(3.0, profile.refreshIntervalSeconds))
            }
        }
    }

    private func setConnectionState(_ newState: ConnectionState, for serverID: UUID) {
        var session = sessions[serverID] ?? ServerSessionState()
        if session.connectionState != newState {
            session.connectionState = newState
            sessions[serverID] = session
        }
        if serverConnectionStates[serverID] != newState {
            serverConnectionStates[serverID] = newState
        }
        if serverID == selectedServerID && connectionState != newState {
            connectionState = newState
        }
    }

    private func startPolling(for serverID: UUID, intervalSeconds: Double) {
        pollTasks[serverID]?.cancel()
        let baseInterval = max(0.5, intervalSeconds)
        pollTasks[serverID] = Task { [weak self] in
            while !Task.isCancelled {
                let sleepSeconds = self?.effectivePollInterval(for: serverID, baseInterval: baseInterval) ?? baseInterval
                try? await Task.sleep(nanoseconds: UInt64(sleepSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await self?.refreshServer(serverID)
            }
        }
    }

    private func effectivePollInterval(for serverID: UUID, baseInterval: Double) -> Double {
        let state = serverConnectionStates[serverID] ?? .disconnected
        let isSelected = (serverID == selectedServerID)
        if case .error = state {
            return isSelected ? max(4.0, baseInterval * 4.0) : max(15.0, baseInterval * 15.0)
        }
        let session = sessions[serverID]
        let stat = session?.globalStat ?? GlobalStat()
        let hasActiveTraffic = stat.downloadSpeed > 0
            || stat.uploadSpeed > 0
            || (session?.tasks.contains(where: \.isFetchingMetadata) ?? false)
        let windowVisible = Aria2FlowAppDelegate.shared?.hasVisibleMainWindow ?? true

        if isSelected {
            switch (hasActiveTraffic, windowVisible) {
            case (true, true): return baseInterval
            case (true, false): return max(2.0, baseInterval * 2.0)
            case (false, true): return max(3.0, baseInterval * 3.0)
            case (false, false): return max(5.0, baseInterval * 5.0)
            }
        } else {
            // Gentle background polling for non-selected servers (WS push events still wake immediately)
            switch (hasActiveTraffic, windowVisible) {
            case (true, true): return max(3.0, baseInterval * 3.0)
            case (true, false): return max(5.0, baseInterval * 5.0)
            case (false, true): return max(8.0, baseInterval * 8.0)
            case (false, false): return max(12.0, baseInterval * 12.0)
            }
        }
    }

    func refreshNow() async {
        await refreshServer(selectedServerID)
    }

    func refreshServer(_ serverID: UUID) async {
        guard let serverClient = clients[serverID],
              !refreshingServerIDs.contains(serverID) else { return }
        let gen = serverGenerations[serverID] ?? 0
        refreshingServerIDs.insert(serverID)
        defer { refreshingServerIDs.remove(serverID) }

        do {
            let snapshot = try await serverClient.fetchSnapshot()
            guard (serverGenerations[serverID] ?? 0) == gen, !Task.isCancelled else { return }
            applySnapshot(snapshot, for: serverID)

            let currentState = serverConnectionStates[serverID] ?? .disconnected
            switch currentState {
            case .connected(let prevTransport, let prevVersion):
                if prevTransport != snapshot.transport {
                    setConnectionState(.connected(transport: snapshot.transport, version: prevVersion), for: serverID)
                }
            case .error:
                if let ver = try? await serverClient.getVersion() {
                    guard (serverGenerations[serverID] ?? 0) == gen else { return }
                    setConnectionState(.connected(transport: snapshot.transport, version: ver.version), for: serverID)
                } else {
                    setConnectionState(.connected(transport: snapshot.transport, version: ""), for: serverID)
                }
            case .connecting, .disconnected:
                setConnectionState(.connected(transport: snapshot.transport, version: ""), for: serverID)
            }

            if serverID == selectedServerID, showInspector, let selected = primarySelectedTask {
                await refreshInspectorIfNeeded(for: selected, force: false)
            }
        } catch is CancellationError {
            return
        } catch {
            guard (serverGenerations[serverID] ?? 0) == gen, !Task.isCancelled else { return }
            setConnectionState(.error(localizedErrorText(error, zh: isZH)), for: serverID)
        }
    }

    private func applySnapshot(_ snapshot: Aria2Snapshot, for serverID: UUID) {
        let gids = snapshot.tasks.map(\.gid)
        timestampTracker.recordSeen(gids: gids, now: snapshot.fetchedAt)

        var session = sessions[serverID] ?? ServerSessionState()

        // Detect newly started & newly completed downloads across ALL connected servers
        if session.hasCompletedInitialSnapshot {
            if notifyOnDownloadStart {
                for task in snapshot.tasks
                where task.status == .active
                    && !task.isFetchingMetadata
                    && !session.knownActiveGIDs.contains(task.gid)
                    && (!session.knownTaskGIDs.contains(task.gid) || session.knownWaitingGIDs.contains(task.gid))
                {
                    NotificationService.shared.notifyDownloadStarted(
                        name: task.displayName,
                        zh: isZH
                    )
                }
            }
            if enableNotifications {
                for task in snapshot.tasks
                where task.status == .complete
                    && !task.isMetadataOnly
                    && !session.knownCompletedGIDs.contains(task.gid)
                    && (session.knownNonStoppedGIDs.contains(task.gid) || session.recentlyAddedGIDs.contains(task.gid))
                {
                    NotificationService.shared.notifyDownloadCompleted(
                        name: task.displayName,
                        sizeText: ByteFormatting.bytes(task.totalLength),
                        zh: isZH
                    )
                }
            }
        }
        session.hasCompletedInitialSnapshot = true
        session.knownTaskGIDs = Set(gids)
        session.knownActiveGIDs = Set(snapshot.tasks.filter { $0.status == .active }.map(\.gid))
        session.knownWaitingGIDs = Set(snapshot.tasks.filter { $0.status == .waiting }.map(\.gid))
        session.knownNonStoppedGIDs = Set(snapshot.tasks.filter { $0.status.isRunningOrQueued }.map(\.gid))
        let completedNow = Set(snapshot.tasks.filter { $0.status == .complete }.map(\.gid))
        session.knownCompletedGIDs = completedNow
        session.recentlyAddedGIDs.subtract(completedNow)
        session.seedingOverrideGIDs.formIntersection(session.knownNonStoppedGIDs)

        let activeCompletedSeederGIDs = Set(snapshot.tasks.filter(\.isSeedingCompleted).map(\.gid))
        if !session.autoFinishSeedingAttempts.isEmpty {
            session.autoFinishSeedingAttempts = session.autoFinishSeedingAttempts.filter {
                activeCompletedSeederGIDs.contains($0.key)
            }
        }
        var completedSeedersToFinish: [DownloadTask] = []
        if stopSeedingOnComplete {
            for task in snapshot.tasks
            where task.isSeedingCompleted
                && !session.seedingOverrideGIDs.contains(task.gid)
                && !session.autoFinishSeedingInFlightGIDs.contains(task.gid)
                && (session.autoFinishSeedingAttempts[task.gid] ?? 0) < 2
            {
                completedSeedersToFinish.append(task)
                session.autoFinishSeedingInFlightGIDs.insert(task.gid)
                session.autoFinishSeedingAttempts[task.gid, default: 0] += 1
            }
        }

        let tasksChanged = (session.tasks != snapshot.tasks)
        if tasksChanged {
            session.tasks = snapshot.tasks
            session.filterCounts = Self.computeFilterCounts(for: snapshot.tasks)
        }
        let statChanged = (session.globalStat != snapshot.globalStat)
        if statChanged {
            session.globalStat = snapshot.globalStat
        }

        // Maintain a strictly monotonic, recent (<= 90 s) sliding speed window.
        // Reset across sleep/idle gaps (> 15 s) or backward clock jumps so Charts never
        // interpolates across multi-hour/multi-day gaps or draws stale spikes beside 0 B/s.
        let now = snapshot.fetchedAt
        let hasTraffic = snapshot.globalStat.downloadSpeed > 0 || snapshot.globalStat.uploadSpeed > 0
        let lastHadTraffic = (session.globalSpeedHistory.last?.downloadBytesPerSec ?? 0) > 0
            || (session.globalSpeedHistory.last?.uploadBytesPerSec ?? 0) > 0
        var speedHistoryChanged = false

        if let lastTs = session.globalSpeedHistory.last?.timestamp {
            let delta = now.timeIntervalSince(lastTs)
            if delta < 0 || delta > 15 {
                session.globalSpeedHistory.removeAll(keepingCapacity: true)
                speedHistoryChanged = true
            }
        }
        let cutoff = now.addingTimeInterval(-90)
        if let firstTs = session.globalSpeedHistory.first?.timestamp, firstTs < cutoff {
            session.globalSpeedHistory.removeAll { $0.timestamp < cutoff }
            speedHistoryChanged = true
        }
        if hasTraffic || lastHadTraffic {
            session.globalSpeedHistory.append(SpeedSample(
                timestamp: now,
                downloadBytesPerSec: snapshot.globalStat.downloadSpeed,
                uploadBytesPerSec: snapshot.globalStat.uploadSpeed
            ))
            if session.globalSpeedHistory.count > 60 {
                session.globalSpeedHistory.removeFirst(session.globalSpeedHistory.count - 60)
            }
            speedHistoryChanged = true
        } else if !session.globalSpeedHistory.isEmpty && !session.globalSpeedHistory.contains(where: { $0.downloadBytesPerSec > 0 || $0.uploadBytesPerSec > 0 }) {
            session.globalSpeedHistory.removeAll(keepingCapacity: true)
            speedHistoryChanged = true
        }

        var taskHistoryChanged = false
        for task in snapshot.tasks where task.status == .active || task.downloadSpeed > 0 || task.uploadSpeed > 0 {
            var list = session.taskSpeedHistory[task.gid] ?? []
            if let lastTs = list.last?.timestamp {
                let delta = now.timeIntervalSince(lastTs)
                if delta < 0 || delta > 15 {
                    list.removeAll(keepingCapacity: true)
                }
            }
            list.removeAll { $0.timestamp < cutoff }
            list.append(SpeedSample(
                timestamp: now,
                downloadBytesPerSec: task.downloadSpeed,
                uploadBytesPerSec: task.uploadSpeed
            ))
            if list.count > 60 {
                list.removeFirst(list.count - 60)
            }
            session.taskSpeedHistory[task.gid] = list
            taskHistoryChanged = true
        }
        if session.taskSpeedHistory.keys.contains(where: { !session.knownTaskGIDs.contains($0) }) {
            session.taskSpeedHistory = session.taskSpeedHistory.filter { session.knownTaskGIDs.contains($0.key) }
            taskHistoryChanged = true
        }

        sessions[serverID] = session

        if serverStats[serverID] != snapshot.globalStat {
            serverStats[serverID] = snapshot.globalStat
        }
        updateDockBadge()

        // Project onto selected view properties only if this snapshot belongs to the active server
        if serverID == selectedServerID {
            if tasksChanged {
                self.tasks = session.tasks
                self.filterCounts = session.filterCounts
                self.recomputeDisplayedTasks()
            }
            if statChanged {
                self.globalStat = session.globalStat
            }
            if speedHistoryChanged {
                self.globalSpeedHistory = session.globalSpeedHistory
            }
            if taskHistoryChanged {
                self.taskSpeedHistory = session.taskSpeedHistory
            }
        }

        if !completedSeedersToFinish.isEmpty {
            Task { [weak self] in
                await self?.autoFinishSeeding(completedSeedersToFinish, on: serverID)
            }
        }
    }

    private func autoFinishSeeding(_ targets: [DownloadTask], on serverID: UUID) async {
        let gen = serverGenerations[serverID] ?? 0
        let targetGIDs = Set(targets.map(\.gid))
        defer {
            if serverGenerations[serverID] == gen, var session = sessions[serverID] {
                session.autoFinishSeedingInFlightGIDs.subtract(targetGIDs)
                sessions[serverID] = session
            }
        }
        guard let serverClient = clients[serverID], !targets.isEmpty else { return }

        do {
            _ = try await serverClient.finishSeeding(tasks: targets)
            guard serverGenerations[serverID] == gen, !Task.isCancelled else { return }
            await refreshServer(serverID)
        } catch {
            // Silently back off after capped attempts; manual actions still surface errors.
            RPCActivityLogger.shared.record(
                method: "aria2.remove",
                summary: "Auto stop-seeding failed: \(error.localizedDescription)",
                isError: true
            )
        }
    }

    private func finishCompletedSeedersAcrossAllServers() {
        for (serverID, var session) in sessions {
            session.autoFinishSeedingAttempts.removeAll()
            guard clients[serverID] != nil else {
                sessions[serverID] = session
                continue
            }
            let targets = session.tasks.filter {
                $0.isSeedingCompleted
                    && !session.seedingOverrideGIDs.contains($0.gid)
                    && !session.autoFinishSeedingInFlightGIDs.contains($0.gid)
            }
            for task in targets {
                session.autoFinishSeedingInFlightGIDs.insert(task.gid)
                session.autoFinishSeedingAttempts[task.gid] = 1
            }
            sessions[serverID] = session
            if !targets.isEmpty {
                Task { [weak self] in
                    await self?.autoFinishSeeding(targets, on: serverID)
                }
            }
        }
    }

    // MARK: - Server CRUD & Diagnostics

    func openNewServerEditor() {
        serverEditorContext = ServerEditorContext(
            profile: ServerProfile(name: "", rpcURLString: "", transport: .auto),
            secrets: ServerSecrets(),
            isNew: true
        )
    }

    func openEditServerEditor(_ profile: ServerProfile) {
        do {
            let resolved = try repository.resolveStrict(profile)
            serverEditorContext = ServerEditorContext(
                profile: resolved.profile,
                secrets: resolved.secrets,
                isNew: false
            )
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    @discardableResult
    func saveServer(_ profile: ServerProfile, secrets: ServerSecrets) -> Bool {
        do {
            let switchedServer = (selectedServerID != profile.id)
            profiles = try repository.save(profile, secrets: secrets, in: profiles)
            selectedServerID = profile.id
            UserDefaults.standard.set(profile.id.uuidString, forKey: "aria2flow.selectedServerID")
            serverEditorContext = nil
            clearServerScopedUIState(clearSelection: switchedServer)
            projectSessionToSelectedView(profile.id)
            showBanner(tr(isZH, "Saved server '\(profile.name)'", "已保存服务器「\(profile.name)」"))
            connectInBackground(to: profile.id)
            return true
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    func deleteServer(_ profile: ServerProfile) {
        do {
            profiles = try repository.delete(id: profile.id, from: profiles)
            disconnectServer(profile.id)
            if selectedServerID == profile.id {
                selectServer(profiles[0].id)
            }
            showBanner(tr(isZH, "Removed server '\(profile.name)'", "已删除服务器「\(profile.name)」"))
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func testServerConnection(profile: ServerProfile, secrets: ServerSecrets) async throws -> ConnectionDiagnostics {
        let testClient = try Aria2Client(config: ResolvedServerConfig(profile: profile, secrets: secrets))
        defer {
            Task { await testClient.close() }
        }
        return try await testClient.testConnection()
    }

    func autoDetectServerConnection(rawAddress: String, profile: ServerProfile, secrets: ServerSecrets) async throws -> ConnectionDiagnostics {
        try await Aria2Client.autoDetect(rawAddress: rawAddress, baseProfile: profile, secrets: secrets)
    }

    // MARK: - Download Actions

    @discardableResult
    func addDownloads(uris: [String], torrentFiles: [URL], options: [String: String]) async -> AddDownloadsResult {
        let cleanedURIs = uris
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let client else {
            showBanner(tr(isZH, "Not connected to aria2 server.", "未连接到 aria2 服务器。"), isError: true)
            return AddDownloadsResult(addedCount: 0, remainingURIs: cleanedURIs, remainingFiles: torrentFiles)
        }

        let hasExplicitSeedingOverride = Aria2Client.hasExplicitSeedingOption(options)
        let effectiveURIOptions = Aria2Client.effectiveAddOptions(
            options,
            stopSeedingOnComplete: stopSeedingOnComplete
        )

        // `out` applies only to single-URI HTTP/FTP downloads, not multi-file torrents/metalinks.
        var fileOptions = effectiveURIOptions
        fileOptions.removeValue(forKey: "out")
        let targetServerID = selectedServerID

        var addedCount = 0
        var addedGIDs: [String] = []
        var remainingURIs = cleanedURIs
        var remainingFiles = torrentFiles
        do {
            for (index, raw) in cleanedURIs.enumerated() {
                let gid = try await client.addURI([raw], options: effectiveURIOptions)
                addedGIDs.append(gid)
                addedCount += 1
                remainingURIs = Array(cleanedURIs.dropFirst(index + 1))
            }

            for (index, fileURL) in torrentFiles.enumerated() {
                let data = try Data(contentsOf: fileURL)
                let ext = fileURL.pathExtension.lowercased()
                if ext == "metalink" || ext == "meta4" {
                    let gids = try await client.addMetalink(data, options: fileOptions)
                    addedGIDs.append(contentsOf: gids)
                    addedCount += max(1, gids.count)
                } else {
                    let gid = try await client.addTorrent(data, options: fileOptions)
                    addedGIDs.append(gid)
                    addedCount += 1
                }
                remainingFiles = Array(torrentFiles.dropFirst(index + 1))
            }

            if !addedGIDs.isEmpty {
                var session = sessions[targetServerID] ?? ServerSessionState()
                session.recentlyAddedGIDs.formUnion(addedGIDs)
                if hasExplicitSeedingOverride {
                    session.seedingOverrideGIDs.formUnion(addedGIDs)
                }
                sessions[targetServerID] = session
            }

            if addedCount > 0 {
                showBanner(tr(isZH, "Added \(addedCount) download(s)", "已添加 \(addedCount) 个下载任务"))
                await refreshServer(targetServerID)
            }
            return AddDownloadsResult(addedCount: addedCount, remainingURIs: remainingURIs, remainingFiles: remainingFiles)
        } catch {
            if !addedGIDs.isEmpty {
                var session = sessions[targetServerID] ?? ServerSessionState()
                session.recentlyAddedGIDs.formUnion(addedGIDs)
                if hasExplicitSeedingOverride {
                    session.seedingOverrideGIDs.formUnion(addedGIDs)
                }
                sessions[targetServerID] = session
            }
            if addedCount > 0 {
                await refreshServer(targetServerID)
                showBanner(
                    tr(
                        isZH,
                        "Added \(addedCount), then failed: \(localizedErrorText(error, zh: false))",
                        "已添加 \(addedCount) 项，其余失败：\(localizedErrorText(error, zh: true))"
                    ),
                    isError: true
                )
            } else {
                showBanner(localizedErrorText(error, zh: isZH), isError: true)
            }
            return AddDownloadsResult(addedCount: addedCount, remainingURIs: remainingURIs, remainingFiles: remainingFiles)
        }
    }

    @discardableResult
    func quickAddURL(_ raw: String) async -> AddDownloadsResult {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else {
            return AddDownloadsResult(addedCount: 0, remainingURIs: [], remainingFiles: [])
        }
        return await addDownloads(uris: lines, torrentFiles: [], options: [:])
    }

    func pauseTasks(_ target: [DownloadTask], force: Bool = false) async {
        guard let client else { return }
        let gids = target.filter { $0.status == .active || $0.status == .waiting }.map(\.gid)
        guard !gids.isEmpty else { return }
        do {
            try await client.pause(gids: gids, force: force)
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func resumeTasks(_ target: [DownloadTask]) async {
        guard let client else { return }
        let gids = target.filter { $0.status == .paused }.map(\.gid)
        guard !gids.isEmpty else { return }
        do {
            try await client.unpause(gids: gids)
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func togglePauseSelected() async {
        let sel = selectedTasks
        guard !sel.isEmpty else { return }
        if sel.contains(where: { $0.status == .active || $0.status == .waiting }) {
            await pauseTasks(sel)
        } else if sel.contains(where: { $0.status == .paused }) {
            await resumeTasks(sel)
        }
    }

    func removeTasks(_ target: [DownloadTask], force: Bool = false) async {
        guard let client, !target.isEmpty else { return }
        do {
            try await client.remove(tasks: target, force: force)
            for t in target {
                selectedTaskIDs.remove(t.gid)
            }
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func finishSeedingTasks(_ target: [DownloadTask]) async {
        guard let client else { return }
        let seeders = target.filter(\.isSeedingCompleted)
        guard !seeders.isEmpty else { return }
        do {
            let finished = try await client.finishSeeding(tasks: seeders)
            if !finished.isEmpty {
                showBanner(tr(isZH, "Stopped seeding \(finished.count) torrent(s)", "已停止 \(finished.count) 个种子的做种并标记为已完成"))
            }
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func retryTask(_ task: DownloadTask) async {
        guard let client else { return }
        let targetServerID = selectedServerID
        do {
            let retryOptions = Aria2Client.effectiveAddOptions(
                [:],
                stopSeedingOnComplete: stopSeedingOnComplete
            )
            let newGID = try await client.retry(task: task, removeOriginal: true, options: retryOptions)
            var session = sessions[targetServerID] ?? ServerSessionState()
            session.recentlyAddedGIDs.insert(newGID)
            sessions[targetServerID] = session
            showBanner(tr(isZH, "Retrying '\(task.displayName)'", "正在重试「\(task.displayName)」"))
            await refreshServer(targetServerID)
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func pauseAll() async {
        guard let client else { return }
        do {
            try await client.pauseAll()
            showBanner(tr(isZH, "Paused all downloads", "已暂停全部下载"))
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func resumeAll() async {
        guard let client else { return }
        do {
            try await client.unpauseAll()
            showBanner(tr(isZH, "Resumed all downloads", "已恢复全部下载"))
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func purgeStopped() async {
        guard let client else { return }
        do {
            try await client.purgeDownloadResult()
            showBanner(tr(isZH, "Cleared completed/stopped records", "已清理已完成与已停止记录"))
            await refreshNow()
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func clearAllFailed(deleteFiles: Bool) async {
        guard let client, !isClearingFailed else { return }
        let targetServerID = selectedServerID
        let targetProfile = selectedProfile
        let targets = failedTasks
        guard !targets.isEmpty else { return }

        isClearingFailed = true
        defer { isClearingFailed = false }

        do {
            let clearedCount = try await client.clearFailedResults(from: targets)
            let clearedGIDs = Set(targets.map(\.gid))
            if var targetSession = sessions[targetServerID] {
                targetSession.tasks.removeAll { clearedGIDs.contains($0.gid) }
                targetSession.filterCounts = Self.computeFilterCounts(for: targetSession.tasks)
                sessions[targetServerID] = targetSession
            }
            if selectedServerID == targetServerID {
                selectedTaskIDs.subtract(clearedGIDs)
                tasks.removeAll { clearedGIDs.contains($0.gid) }
                filterCounts = Self.computeFilterCounts(for: tasks)
                recomputeDisplayedTasks()
            }

            if deleteFiles {
                let report = await Task.detached(priority: .userInitiated) {
                    LocalFileCleaner.deleteFiles(for: targets, profile: targetProfile, preferTrash: true)
                }.value

                let totalDeleted = report.deletedFileCount + report.deletedControlFileCount
                if !report.errors.isEmpty {
                    showBanner(
                        tr(
                            isZH,
                            "Cleared \(clearedCount) failed · deleted \(totalDeleted) file(s) (\(report.errors.count) failed)",
                            "已清空 \(clearedCount) 个失败任务 · 删除 \(totalDeleted) 个文件（\(report.errors.count) 个删除失败）"
                        ),
                        isError: true
                    )
                } else if report.unmappedTaskCount > 0 && totalDeleted == 0 {
                    showBanner(
                        tr(
                            isZH,
                            "Cleared \(clearedCount) failed · set Local Mount Path in Server Settings to delete remote files",
                            "已清空 \(clearedCount) 个失败任务 · 如需删除远程文件请在服务器设置中配置本地挂载路径"
                        )
                    )
                } else {
                    showBanner(
                        tr(
                            isZH,
                            "Cleared \(clearedCount) failed · deleted \(totalDeleted) file(s)",
                            "已清空 \(clearedCount) 个失败任务 · 已删除 \(totalDeleted) 个文件"
                        )
                    )
                }
            } else {
                showBanner(tr(isZH, "Cleared \(clearedCount) failed download(s)", "已清空 \(clearedCount) 个失败任务"))
            }

            await refreshServer(targetServerID)
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    // MARK: - Inspector & Options

    func refreshInspectorIfNeeded(for task: DownloadTask, force: Bool) async {
        guard let client else { return }
        let targetServerID = selectedServerID
        let targetGID = task.gid

        if !force && inspectedTaskGID == targetGID && !inspectedFiles.isEmpty {
            // Keep per-file progress synchronized with live snapshot updates
            if !task.files.isEmpty && inspectedFiles != task.files {
                inspectedFiles = task.files
            }
            // Still refresh live peers for active torrents
            if task.isBitTorrent && task.status == .active {
                if let peers = try? await client.getPeers(gid: targetGID),
                   selectedServerID == targetServerID,
                   inspectedTaskGID == targetGID {
                    inspectedPeers = peers
                }
            }
            return
        }

        inspectorLoadGeneration += 1
        let gen = inspectorLoadGeneration
        if inspectedTaskGID != targetGID {
            inspectedTaskGID = targetGID
            inspectedFiles = task.files
            inspectedOptions = [:]
            inspectedPeers = []
        }
        isLoadingInspector = true
        defer {
            if inspectorLoadGeneration == gen {
                isLoadingInspector = false
            }
        }

        async let filesReq = try? client.getFiles(gid: targetGID)
        async let optsReq = try? client.getOption(gid: targetGID)
        async let peersReq: [PeerInfo]? = task.isBitTorrent ? (try? await client.getPeers(gid: targetGID)) : []

        let fetchedFiles = await filesReq
        let fetchedOpts = await optsReq
        let fetchedPeers = await peersReq

        guard inspectorLoadGeneration == gen,
              selectedServerID == targetServerID,
              inspectedTaskGID == targetGID else {
            return
        }

        inspectedFiles = fetchedFiles ?? task.files
        inspectedOptions = fetchedOpts ?? [:]
        inspectedPeers = fetchedPeers ?? []
    }

    @discardableResult
    func applyFileSelection(gid: String, selectedIndices: [Int]) async -> Bool {
        guard let client, !selectedIndices.isEmpty else { return false }
        let targetServerID = selectedServerID
        let csv = selectedIndices.sorted().map(String.init).joined(separator: ",")
        do {
            try await client.changeOption(gid: gid, options: ["select-file": csv])
            showBanner(tr(isZH, "Updated selected files", "已更新选中文件"))
            if selectedServerID == targetServerID,
               inspectedTaskGID == gid,
               let task = primarySelectedTask,
               task.gid == gid {
                await refreshInspectorIfNeeded(for: task, force: true)
            }
            return true
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    func updateDockBadge() {
        let totalSpeed = aggregateDownloadSpeed
        let newBadge: String? = (showDockIconSpeed && totalSpeed > 0)
            ? ByteFormatting.compactSpeed(totalSpeed)
            : nil
        if lastDockBadgeLabel != newBadge {
            lastDockBadgeLabel = newBadge
            NSApp.dockTile.badgeLabel = newBadge
        }
    }

    func moveTaskInQueue(_ task: DownloadTask, offset: Int, how: QueuePositionHow) async {
        guard let client else { return }
        do {
            _ = try await client.changePosition(gid: task.gid, pos: offset, how: how)
            await refreshNow()
        } catch {
            RPCActivityLogger.shared.record(method: "aria2.changePosition", summary: error.localizedDescription, isError: true)
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func addMirrorURI(_ rawURI: String, gid: String, fileIndex: Int = 1) async -> Bool {
        guard let client else { return false }
        let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            _ = try await client.changeURI(gid: gid, fileIndex: fileIndex, delURIs: [], addURIs: [trimmed])
            showBanner(tr(isZH, "Added mirror URL", "已添加镜像链接"))
            await refreshNow()
            if let task = tasks.first(where: { $0.gid == gid }) {
                await refreshInspectorIfNeeded(for: task, force: true)
            }
            return true
        } catch {
            RPCActivityLogger.shared.record(method: "aria2.changeUri", summary: error.localizedDescription, isError: true)
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    func removeMirrorURI(_ uri: String, gid: String, fileIndex: Int = 1) async {
        guard let client else { return }
        do {
            _ = try await client.changeURI(gid: gid, fileIndex: fileIndex, delURIs: [uri], addURIs: [])
            showBanner(tr(isZH, "Removed URL", "已移除链接"))
            await refreshNow()
            if let task = tasks.first(where: { $0.gid == gid }) {
                await refreshInspectorIfNeeded(for: task, force: true)
            }
        } catch {
            RPCActivityLogger.shared.record(method: "aria2.changeUri", summary: error.localizedDescription, isError: true)
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    func isDefaultMagnetHandler() -> Bool {
        guard let sample = URL(string: "magnet:?xt=urn:btih:0000000000000000000000000000000000000000"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: sample),
              let bundleID = Bundle.main.bundleIdentifier,
              let handlerBundle = Bundle(url: appURL)?.bundleIdentifier else {
            return false
        }
        return handlerBundle == bundleID
    }

    func registerAsDefaultMagnetHandler() async -> Bool {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            showBanner(tr(isZH, "Available when running the packaged Aria2Flow.app bundle.", "仅在打包后的 Aria2Flow.app 中可设为默认应用。"), isError: true)
            return false
        }
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "magnet")
            showBanner(tr(isZH, "Aria2Flow is now the default handler for magnet: links", "已将 Aria2Flow 设为 magnet: 磁力链默认应用"))
            return true
        } catch {
            showBanner(error.localizedDescription, isError: true)
            return false
        }
    }

    func updateTaskOption(gid: String, key: String, value: String) async {
        guard let client else { return }
        let targetServerID = selectedServerID
        do {
            try await client.changeOption(gid: gid, options: [key: value])
            if selectedServerID == targetServerID && inspectedTaskGID == gid {
                inspectedOptions[key] = value
            }
            showBanner(tr(isZH, "Updated \(key)", "已更新 \(key)"))
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
        }
    }

    @discardableResult
    func loadGlobalOptions() async -> Bool {
        guard let client else {
            globalOptionsLoadGeneration += 1
            isLoadingGlobalOptions = false
            return false
        }
        let targetServerID = selectedServerID
        globalOptionsLoadGeneration += 1
        let gen = globalOptionsLoadGeneration
        isLoadingGlobalOptions = true
        defer {
            if globalOptionsLoadGeneration == gen {
                isLoadingGlobalOptions = false
            }
        }
        do {
            let loaded = try await client.getGlobalOption()
            guard globalOptionsLoadGeneration == gen, selectedServerID == targetServerID else {
                return false
            }
            globalOptions = loaded
            return true
        } catch {
            guard globalOptionsLoadGeneration == gen, selectedServerID == targetServerID else {
                return false
            }
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    @discardableResult
    func saveGlobalOptions(_ changes: [String: String]) async -> Bool {
        guard let client, !changes.isEmpty else { return false }
        let targetServerID = selectedServerID
        // Invalidate any earlier in-flight loadGlobalOptions (and clear its spinner) so an older read cannot overwrite this save.
        globalOptionsLoadGeneration += 1
        isLoadingGlobalOptions = false
        do {
            try await client.changeGlobalOption(changes)
            if selectedServerID == targetServerID {
                globalOptionsLoadGeneration += 1
                isLoadingGlobalOptions = false
                for (k, v) in changes {
                    globalOptions[k] = v
                }
            }
            showBanner(tr(isZH, "Applied aria2 global options", "已应用 aria2 全局选项"))
            return true
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    // MARK: - Finder & Clipboard & Drag-Drop

    func localURL(for task: DownloadTask) -> URL? {
        guard let remotePath = task.primaryPath else { return nil }
        return selectedProfile.localFileURL(forRemotePath: remotePath, taskDir: task.dir)
    }

    func revealInFinder(_ task: DownloadTask) {
        guard let url = localURL(for: task) else {
            showBanner(
                tr(isZH, "Configure a Local Mount Path in Server Settings to reveal remote NAS files in Finder.", "在服务器设置中配置「本地挂载路径」后即可在访达中显示远程文件。"),
                isError: true
            )
            return
        }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let folder = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: folder.path) {
                NSWorkspace.shared.open(folder)
            } else {
                showBanner(tr(isZH, "File not found at \(url.path)", "未找到本地文件：\(url.path)"), isError: true)
            }
        }
    }

    func copyPrimaryURI(_ task: DownloadTask) {
        let value = task.primaryURI ?? task.displayName
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        showBanner(tr(isZH, "Copied to clipboard", "已复制到剪贴板"))
    }

    func isLaunchAtLoginEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            showBanner(tr(isZH, "Launch at Login requires the packaged Aria2Flow.app bundle.", "开机启动需要在打包后的 Aria2Flow.app 中启用。"), isError: true)
            return false
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return isLaunchAtLoginEnabled()
        } catch {
            showBanner(error.localizedDescription, isError: true)
            return isLaunchAtLoginEnabled()
        }
    }

    func handleExternalURLs(_ urls: [URL]) {
        var webLinks: [String] = []
        var files: [URL] = []

        for url in urls {
            if url.isFileURL {
                let ext = url.pathExtension.lowercased()
                if ["torrent", "metalink", "meta4"].contains(ext) {
                    files.append(url)
                }
            } else {
                webLinks.append(url.absoluteString)
            }
        }

        if !webLinks.isEmpty || !files.isEmpty {
            var existingURIs = Set(pendingDroppedURIs)
            for uri in webLinks where existingURIs.insert(uri).inserted {
                pendingDroppedURIs.append(uri)
            }
            var existingFiles = Set(pendingDroppedFiles)
            for file in files where existingFiles.insert(file).inserted {
                pendingDroppedFiles.append(file)
            }
            showAddDownloadSheet = true
        }
    }

    // MARK: - Local aria2c Daemon

    func refreshLocalDaemonStatus() async {
        localDaemonStatus = await localDaemon.status(customPath: customAria2cPath)
    }

    @discardableResult
    func startLocalDaemon(silentIfMissing: Bool = false, reconnect: Bool = true) async -> Bool {
        let localProfile = profiles.first(where: \.isLocalManaged) ?? ServerProfile.defaultLocal()
        let secrets = repository.resolve(localProfile).secrets
        let port = (try? RPCURLBuilder.build(from: localProfile.rpcURLString).httpURL.port) ?? 6800
        do {
            _ = try await localDaemon.start(
                port: port,
                rpcSecret: secrets.rpcSecret,
                downloadDir: localProfile.defaultDownloadDir,
                customBinaryPath: customAria2cPath
            )
            await refreshLocalDaemonStatus()
            showBanner(tr(isZH, "Started local aria2c daemon", "已启动本地 aria2c 服务"))
            if reconnect && profiles.contains(where: { $0.id == localProfile.id }) {
                try? await Task.sleep(nanoseconds: 500_000_000)
                connectInBackground(to: localProfile.id)
            }
            return true
        } catch {
            await refreshLocalDaemonStatus()
            if !silentIfMissing {
                showBanner(localizedErrorText(error, zh: isZH), isError: true)
            }
            return false
        }
    }

    func stopLocalDaemon() async {
        await localDaemon.stop()
        await refreshLocalDaemonStatus()
        showBanner(tr(isZH, "Stopped local aria2c daemon", "已停止本地 aria2c 服务"))
    }

    func readLocalDaemonLog() async -> String {
        await localDaemon.readRecentLog()
    }

    func readLocalDaemonConfig() async -> String {
        await localDaemon.readConfig()
    }

    func clearLocalDaemonLog() async {
        await localDaemon.clearLog()
    }

    // MARK: - Banners

    func showBanner(_ message: String, isError: Bool = false) {
        bannerMessage = message
        bannerIsError = isError
        bannerDismissTask?.cancel()
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.bannerMessage = nil
        }
    }
}

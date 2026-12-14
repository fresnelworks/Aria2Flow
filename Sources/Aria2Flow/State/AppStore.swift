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

    var isZH: Bool { language.isChinese }

    // MARK: - Servers & Connection
    var profiles: [ServerProfile] = []
    var selectedServerID: UUID
    var connectionState: ConnectionState = .disconnected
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

    private var client: Aria2Client?
    private var connectTask: Task<Void, Never>?
    private var connectionGeneration: Int = 0
    private var pollTask: Task<Void, Never>?
    private var isRefreshingSnapshot: Bool = false
    private var lastDockBadgeLabel: String?
    private var hasBootstrapped: Bool = false
    private var hasCompletedInitialSnapshot: Bool = false
    private var knownTaskGIDs: Set<String> = []
    private var knownActiveGIDs: Set<String> = []
    private var bannerDismissTask: Task<Void, Never>?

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
        tasks.filter { selectedTaskIDs.contains($0.gid) }
    }

    var primarySelectedTask: DownloadTask? {
        if selectedTaskIDs.count == 1, let gid = selectedTaskIDs.first {
            return tasks.first(where: { $0.gid == gid })
        }
        return nil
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

    private func recomputeFilterCounts() {
        var downloading = 0
        var waiting = 0
        var completed = 0
        var failed = 0
        for task in tasks {
            switch task.status {
            case .active: downloading += 1
            case .waiting, .paused: waiting += 1
            case .complete: completed += 1
            case .error, .removed: failed += 1
            }
        }
        filterCounts = [
            .all: tasks.count,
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
            if autoStartLocalDaemon && selectedProfile.isLocalManaged {
                await startLocalDaemon(silentIfMissing: true)
            }
            await connect(to: selectedServerID)
        }
    }

    func shutdownOnQuit() {
        pollTask?.cancel()
        Task {
            await client?.close()
        }
    }

    func selectServer(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        selectedServerID = id
        UserDefaults.standard.set(id.uuidString, forKey: "aria2flow.selectedServerID")
        selectedTaskIDs.removeAll()
        tasks.removeAll()
        filteredTasks.removeAll()
        filterCounts.removeAll()
        globalStat = GlobalStat()
        globalSpeedHistory.removeAll()
        taskSpeedHistory.removeAll()
        hasCompletedInitialSnapshot = false
        knownTaskGIDs.removeAll()
        knownActiveGIDs.removeAll()
        connectTask?.cancel()
        connectTask = Task {
            await connect(to: id)
        }
    }

    func connect(to serverID: UUID) async {
        connectionGeneration += 1
        let gen = connectionGeneration

        pollTask?.cancel()
        pollTask = nil
        let previousClient = client
        client = nil
        if let previousClient {
            await previousClient.close()
        }

        guard gen == connectionGeneration, !Task.isCancelled else { return }
        guard let profile = profiles.first(where: { $0.id == serverID }) else { return }
        connectionState = .connecting

        let resolved = repository.resolve(profile)
        var createdClient: Aria2Client?
        do {
            let newClient = try Aria2Client(config: resolved) { [weak self] method, _ in
                if method.hasPrefix("aria2.on") {
                    Task { @MainActor [weak self] in
                        await self?.refreshNow()
                    }
                }
            }
            createdClient = newClient
            self.client = newClient
            let diag = try await newClient.testConnection()
            guard gen == connectionGeneration, !Task.isCancelled else {
                await newClient.close()
                return
            }
            self.connectionState = .connected(transport: diag.transport, version: diag.version)
            await refreshNow()
            guard gen == connectionGeneration, !Task.isCancelled else { return }
            startPolling(intervalSeconds: profile.refreshIntervalSeconds)
        } catch is CancellationError {
            if let createdClient, gen != connectionGeneration {
                await createdClient.close()
            }
        } catch {
            guard gen == connectionGeneration, !Task.isCancelled else {
                if let createdClient {
                    await createdClient.close()
                }
                return
            }
            self.connectionState = .error(localizedErrorText(error, zh: isZH))
            startPolling(intervalSeconds: max(3.0, profile.refreshIntervalSeconds))
        }
    }

    private func startPolling(intervalSeconds: Double) {
        pollTask?.cancel()
        let baseInterval = max(0.5, intervalSeconds)
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let sleepSeconds = self?.effectivePollInterval(baseInterval: baseInterval) ?? baseInterval
                try? await Task.sleep(nanoseconds: UInt64(sleepSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await self?.refreshNow()
            }
        }
    }

    private func effectivePollInterval(baseInterval: Double) -> Double {
        if case .error = connectionState {
            return max(4.0, baseInterval * 4.0)
        }
        let hasActiveTraffic = globalStat.downloadSpeed > 0
            || globalStat.uploadSpeed > 0
            || tasks.contains(where: \.isFetchingMetadata)
        let windowVisible = Aria2FlowAppDelegate.shared?.hasVisibleMainWindow ?? true
        switch (hasActiveTraffic, windowVisible) {
        case (true, true):
            return baseInterval
        case (true, false):
            return max(2.0, baseInterval * 2.0)
        case (false, true):
            return max(3.0, baseInterval * 3.0)
        case (false, false):
            return max(5.0, baseInterval * 5.0)
        }
    }

    func refreshNow() async {
        guard let client, !isRefreshingSnapshot else { return }
        let gen = connectionGeneration
        isRefreshingSnapshot = true
        defer { isRefreshingSnapshot = false }
        do {
            let snapshot = try await client.fetchSnapshot()
            guard gen == connectionGeneration, !Task.isCancelled else { return }
            applySnapshot(snapshot)
            if case .error = connectionState {
                if let ver = try? await client.getVersion() {
                    guard gen == connectionGeneration else { return }
                    connectionState = .connected(transport: snapshot.transport, version: ver.version)
                } else {
                    connectionState = .connected(transport: snapshot.transport, version: "")
                }
            } else if case .connecting = connectionState {
                connectionState = .connected(transport: snapshot.transport, version: "")
            }

            if showInspector, let selected = primarySelectedTask {
                await refreshInspectorIfNeeded(for: selected, force: false)
            }
        } catch is CancellationError {
            return
        } catch {
            guard gen == connectionGeneration, !Task.isCancelled else { return }
            let msg = localizedErrorText(error, zh: isZH)
            if case .error(let existing) = connectionState, existing == msg {
                // Skip redundant @Observable invalidation while error persists
            } else {
                connectionState = .error(msg)
            }
        }
    }

    private func applySnapshot(_ snapshot: Aria2Snapshot) {
        let gids = snapshot.tasks.map(\.gid)
        timestampTracker.recordSeen(gids: gids, now: snapshot.fetchedAt)

        // Detect newly started & newly completed downloads (including tasks added externally via browser extensions)
        if hasCompletedInitialSnapshot {
            if notifyOnDownloadStart {
                for task in snapshot.tasks where task.status == .active && !knownTaskGIDs.contains(task.gid) {
                    NotificationService.shared.notifyDownloadStarted(
                        name: task.displayName,
                        zh: isZH
                    )
                }
            }
            if enableNotifications {
                for task in snapshot.tasks where task.status == .complete && knownActiveGIDs.contains(task.gid) {
                    NotificationService.shared.notifyDownloadCompleted(
                        name: task.displayName,
                        sizeText: ByteFormatting.bytes(task.totalLength),
                        zh: isZH
                    )
                }
            }
        }
        hasCompletedInitialSnapshot = true
        knownTaskGIDs = Set(gids)
        knownActiveGIDs = Set(snapshot.tasks.filter { $0.status == .active }.map(\.gid))

        // Diff before mutating @Observable properties so idle polls trigger zero SwiftUI view redraws
        if self.tasks != snapshot.tasks {
            self.tasks = snapshot.tasks
            self.recomputeFilterCounts()
            self.recomputeDisplayedTasks()
        }
        if self.globalStat != snapshot.globalStat {
            self.globalStat = snapshot.globalStat
        }
        self.updateDockBadge()

        // Append speed sample only while traffic is flowing (or once on transition to zero)
        // so Swift Charts stops redrawing completely when idle at 0 B/s.
        let now = snapshot.fetchedAt
        let hasTraffic = snapshot.globalStat.downloadSpeed > 0 || snapshot.globalStat.uploadSpeed > 0
        let lastHadTraffic = (globalSpeedHistory.last?.downloadBytesPerSec ?? 0) > 0
            || (globalSpeedHistory.last?.uploadBytesPerSec ?? 0) > 0
        if hasTraffic || lastHadTraffic || globalSpeedHistory.count < 2 {
            globalSpeedHistory.append(SpeedSample(
                timestamp: now,
                downloadBytesPerSec: snapshot.globalStat.downloadSpeed,
                uploadBytesPerSec: snapshot.globalStat.uploadSpeed
            ))
            if globalSpeedHistory.count > 60 {
                globalSpeedHistory.removeFirst(globalSpeedHistory.count - 60)
            }
        }

        let currentGIDSet = knownTaskGIDs
        for task in snapshot.tasks where task.status == .active || task.downloadSpeed > 0 || task.uploadSpeed > 0 {
            var list = taskSpeedHistory[task.gid] ?? []
            list.append(SpeedSample(
                timestamp: now,
                downloadBytesPerSec: task.downloadSpeed,
                uploadBytesPerSec: task.uploadSpeed
            ))
            if list.count > 60 {
                list.removeFirst(list.count - 60)
            }
            taskSpeedHistory[task.gid] = list
        }
        if taskSpeedHistory.keys.contains(where: { !currentGIDSet.contains($0) }) {
            taskSpeedHistory = taskSpeedHistory.filter { currentGIDSet.contains($0.key) }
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
        let resolved = repository.resolve(profile)
        serverEditorContext = ServerEditorContext(
            profile: resolved.profile,
            secrets: resolved.secrets,
            isNew: false
        )
    }

    func saveServer(_ profile: ServerProfile, secrets: ServerSecrets) {
        do {
            profiles = try repository.save(profile, secrets: secrets, in: profiles)
            selectedServerID = profile.id
            UserDefaults.standard.set(profile.id.uuidString, forKey: "aria2flow.selectedServerID")
            serverEditorContext = nil
            showBanner(tr(isZH, "Saved server '\(profile.name)'", "已保存服务器「\(profile.name)」"))
            Task { await connect(to: profile.id) }
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func deleteServer(_ profile: ServerProfile) {
        do {
            profiles = try repository.delete(id: profile.id, from: profiles)
            if selectedServerID == profile.id {
                selectServer(profiles[0].id)
            }
            showBanner(tr(isZH, "Removed server '\(profile.name)'", "已删除服务器「\(profile.name)」"))
        } catch {
            showBanner(error.localizedDescription, isError: true)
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

    func addDownloads(uris: [String], torrentFiles: [URL], options: [String: String]) async -> Bool {
        guard let client else {
            showBanner(tr(isZH, "Not connected to aria2 server.", "未连接到 aria2 服务器。"), isError: true)
            return false
        }

        var addedCount = 0
        do {
            for raw in uris {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                _ = try await client.addURI([trimmed], options: options)
                addedCount += 1
            }

            for fileURL in torrentFiles {
                let data = try Data(contentsOf: fileURL)
                let ext = fileURL.pathExtension.lowercased()
                if ext == "metalink" || ext == "meta4" {
                    let gids = try await client.addMetalink(data, options: options)
                    addedCount += max(1, gids.count)
                } else {
                    _ = try await client.addTorrent(data, options: options)
                    addedCount += 1
                }
            }

            if addedCount > 0 {
                showBanner(tr(isZH, "Added \(addedCount) download(s)", "已添加 \(addedCount) 个下载任务"))
                await refreshNow()
                return true
            }
            return false
        } catch {
            showBanner(localizedErrorText(error, zh: isZH), isError: true)
            return false
        }
    }

    func quickAddURL(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = await addDownloads(uris: [trimmed], torrentFiles: [], options: [:])
    }

    func pauseTasks(_ target: [DownloadTask], force: Bool = false) async {
        guard let client else { return }
        let gids = target.filter { $0.status == .active || $0.status == .waiting }.map(\.gid)
        guard !gids.isEmpty else { return }
        do {
            try await client.pause(gids: gids, force: force)
            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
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
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func togglePauseSelected() async {
        let sel = selectedTasks
        guard !sel.isEmpty else { return }
        if sel.contains(where: { $0.status == .active || $0.status == .waiting }) {
            await pauseTasks(sel)
        } else {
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
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func retryTask(_ task: DownloadTask) async {
        guard let client else { return }
        do {
            _ = try await client.retry(task: task, removeOriginal: true)
            showBanner(tr(isZH, "Retrying '\(task.displayName)'", "正在重试「\(task.displayName)」"))
            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func pauseAll() async {
        guard let client else { return }
        do {
            try await client.pauseAll()
            showBanner(tr(isZH, "Paused all downloads", "已暂停全部下载"))
            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func resumeAll() async {
        guard let client else { return }
        do {
            try await client.unpauseAll()
            showBanner(tr(isZH, "Resumed all downloads", "已恢复全部下载"))
            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func purgeStopped() async {
        guard let client else { return }
        do {
            try await client.purgeDownloadResult()
            showBanner(tr(isZH, "Cleared completed/stopped records", "已清理已完成与已停止记录"))
            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func clearAllFailed(deleteFiles: Bool) async {
        guard let client, !isClearingFailed else { return }
        let targets = failedTasks
        guard !targets.isEmpty else { return }

        isClearingFailed = true
        defer { isClearingFailed = false }

        do {
            let clearedCount = try await client.clearFailedResults(from: targets)
            let clearedGIDs = Set(targets.map(\.gid))
            selectedTaskIDs.subtract(clearedGIDs)
            tasks.removeAll { clearedGIDs.contains($0.gid) }
            recomputeFilterCounts()

            if deleteFiles {
                let profile = selectedProfile
                let report = await Task.detached(priority: .userInitiated) {
                    LocalFileCleaner.deleteFiles(for: targets, profile: profile, preferTrash: true)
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

            await refreshNow()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Inspector & Options

    func refreshInspectorIfNeeded(for task: DownloadTask, force: Bool) async {
        guard let client else { return }
        if !force && inspectedTaskGID == task.gid && !inspectedFiles.isEmpty {
            // Still refresh live peers for active torrents
            if task.isBitTorrent && task.status == .active {
                if let peers = try? await client.getPeers(gid: task.gid) {
                    inspectedPeers = peers
                }
            }
            return
        }

        inspectedTaskGID = task.gid
        isLoadingInspector = true
        defer { isLoadingInspector = false }

        async let filesReq = try? client.getFiles(gid: task.gid)
        async let optsReq = try? client.getOption(gid: task.gid)
        async let peersReq: [PeerInfo]? = task.isBitTorrent ? (try? await client.getPeers(gid: task.gid)) : []

        inspectedFiles = await filesReq ?? task.files
        inspectedOptions = await optsReq ?? [:]
        inspectedPeers = await peersReq ?? []
    }

    func applyFileSelection(gid: String, selectedIndices: [Int]) async {
        guard let client, !selectedIndices.isEmpty else { return }
        let csv = selectedIndices.sorted().map(String.init).joined(separator: ",")
        do {
            try await client.changeOption(gid: gid, options: ["select-file": csv])
            showBanner(tr(isZH, "Updated selected files", "已更新选中文件"))
            if let task = tasks.first(where: { $0.gid == gid }) {
                await refreshInspectorIfNeeded(for: task, force: true)
            }
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func updateDockBadge() {
        let newBadge: String? = (showDockIconSpeed && globalStat.downloadSpeed > 0)
            ? ByteFormatting.compactSpeed(globalStat.downloadSpeed)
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
        do {
            try await client.changeOption(gid: gid, options: [key: value])
            inspectedOptions[key] = value
            showBanner(tr(isZH, "Updated \(key)", "已更新 \(key)"))
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func loadGlobalOptions() async {
        guard let client else { return }
        isLoadingGlobalOptions = true
        defer { isLoadingGlobalOptions = false }
        do {
            globalOptions = try await client.getGlobalOption()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func saveGlobalOptions(_ changes: [String: String]) async {
        guard let client, !changes.isEmpty else { return }
        do {
            try await client.changeGlobalOption(changes)
            for (k, v) in changes {
                globalOptions[k] = v
            }
            showBanner(tr(isZH, "Applied aria2 global options", "已应用 aria2 全局选项"))
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Finder & Clipboard & Drag-Drop

    func localURL(for task: DownloadTask) -> URL? {
        guard let remotePath = task.primaryPath else { return nil }
        return ByteFormatting.mapToLocalURL(
            remoteFilePath: remotePath,
            remoteBaseDir: task.dir.isEmpty ? selectedProfile.defaultDownloadDir : task.dir,
            localMountPath: selectedProfile.localMountPath,
            isLoopback: selectedProfile.isLoopback
        )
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

    func startLocalDaemon(silentIfMissing: Bool = false) async {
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
            if selectedProfile.isLocalManaged {
                try? await Task.sleep(nanoseconds: 500_000_000)
                await connect(to: selectedServerID)
            }
        } catch {
            await refreshLocalDaemonStatus()
            if !silentIfMissing {
                showBanner(error.localizedDescription, isError: true)
            }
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

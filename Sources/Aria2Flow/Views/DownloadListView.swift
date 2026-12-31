import Aria2Core
import SwiftUI
import UniformTypeIdentifiers

struct DownloadListView: View {
    @Bindable var store: AppStore
    @State private var isDropTargeted = false
    @State private var showClearFailedDeleteConfirm = false

    private var failedCount: Int {
        store.count(for: .failed)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Batch action bar whenever multiple tasks are selected
            if store.selectedTasks.count > 1 {
                multiSelectionActionBar
                Divider().opacity(0.45)
            } else if store.selectedFilter == .failed && failedCount > 0 {
                // One-click Clear All Failed bar (shown in Failed view whenever failed tasks exist)
                failedBulkActionBar
                Divider().opacity(0.45)
            }

            Group {
                if case .error(let message) = store.connectionState, store.tasks.isEmpty {
                    connectionErrorHero(message: message)
                } else if store.filteredTasks.isEmpty {
                    emptyStateHero
                } else {
                    // Native macOS NSTableView-backed List with true multi-select (⌘-click, ⇧-click, ⌘A, arrow keys)
                    List(selection: $store.selectedTaskIDs) {
                        ForEach(store.filteredTasks) { task in
                            let isSelected = store.selectedTaskIDs.contains(task.gid)
                            DownloadCardRow(
                                task: task,
                                density: store.density,
                                isSelected: isSelected,
                                zh: store.isZH,
                                canReveal: store.canRevealTask(task),
                                onPause: { Task { await store.pauseTasks([task]) } },
                                onResume: { Task { await store.resumeTasks([task]) } },
                                onRetry: { Task { await store.retryTask(task) } },
                                onReveal: { store.revealInFinder(task) },
                                onRemove: { Task { await store.removeTasks([task]) } }
                            )
                            .equatable()
                            .tag(task.gid)
                            .listRowInsets(EdgeInsets(
                                top: store.density == .comfortable ? 4 : 2,
                                leading: 14,
                                bottom: store.density == .comfortable ? 4 : 2,
                                trailing: 14
                            ))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .contextMenu {
                                taskContextMenu(for: task)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(TableViewMultiSelectConfigurator())
                    .onChange(of: store.selectedTaskIDs) { _, _ in
                        if let primary = store.primarySelectedTask {
                            Task { await store.refreshInspectorIfNeeded(for: primary, force: true) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FlowPalette.accent, style: StrokeStyle(lineWidth: 1.75, dash: [7, 5]))
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(FlowPalette.accent)
                        Text(tr(store.isZH, "Drop links, .torrent, or .metalink to start", "拖放链接、.torrent 或 .metalink 开始下载"))
                            .font(.headline)
                    }
                }
                .padding(16)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(FlowMotion.snappy, value: isDropTargeted)
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .alert(
            tr(store.isZH, "Clear Failed Tasks & Delete Files?", "清空失败任务并删除文件？"),
            isPresented: $showClearFailedDeleteConfirm
        ) {
            Button(tr(store.isZH, "Delete Files & Clear", "删除文件并清空"), role: .destructive) {
                Task {
                    await store.clearAllFailed(deleteFiles: true)
                }
            }
            Button(tr(store.isZH, "Cancel", "取消"), role: .cancel) {}
        } message: {
            Text(tr(
                store.isZH,
                "Partial downloads and .aria2 control files for \(failedCount) failed task(s) will be moved to Trash, or permanently deleted if the volume does not support Trash.",
                "将同时删除 \(failedCount) 个失败任务的未完成文件和 .aria2 控制文件。支持废纸篓的磁盘会移至废纸篓，网络共享盘（SMB/NFS）可能会被永久删除。"
            ))
        }
    }

    // MARK: - Multi-Selection Batch Action Bar

    private var multiSelectionActionBar: some View {
        let selected = store.selectedTasks
        let canPause = selected.contains { $0.status == .active || $0.status == .waiting }
        let canResume = selected.contains { $0.status == .paused }
        let totalSize = selected.reduce(Int64(0)) { $0 + $1.totalLength }

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(FlowPalette.accent)
                    .frame(width: 6.5, height: 6.5)
                Text(
                    totalSize > 0
                        ? tr(store.isZH, "\(selected.count) selected · \(ByteFormatting.bytes(totalSize))", "已选择 \(selected.count) 项 · \(ByteFormatting.bytes(totalSize))")
                        : tr(store.isZH, "\(selected.count) selected", "已选择 \(selected.count) 项")
                )
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary)
            }

            Spacer()

            if canPause {
                Button {
                    Task { await store.pauseTasks(selected) }
                } label: {
                    Label(tr(store.isZH, "Pause", "暂停"), systemImage: "pause.fill")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if canResume {
                Button {
                    Task { await store.resumeTasks(selected) }
                } label: {
                    Label(tr(store.isZH, "Resume", "继续"), systemImage: "play.fill")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button(role: .destructive) {
                Task { await store.removeTasks(selected, force: false) }
            } label: {
                Label(tr(store.isZH, "Remove", "移除"), systemImage: "trash")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.selectedTaskIDs.removeAll()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(tr(store.isZH, "Clear Selection", "取消选择"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(FlowPalette.accent.opacity(0.06))
    }

    // MARK: - One-Click Clear All Failed Bar

    private var failedBulkActionBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(FlowPalette.danger)
                    .frame(width: 6.5, height: 6.5)
                Text(tr(store.isZH, "\(failedCount) failed download(s)", "\(failedCount) 个失败任务"))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle(
                tr(store.isZH, "Also delete files", "同时删除文件"),
                isOn: $store.deleteFilesWhenClearingFailed
            )
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))
            .foregroundStyle(store.canDeleteLocalFilesOnSelectedServer ? .secondary : .tertiary)
            .disabled(!store.canDeleteLocalFilesOnSelectedServer)
            .help(
                store.canDeleteLocalFilesOnSelectedServer
                    ? tr(store.isZH, "Move partial files and .aria2 control files to Trash when clearing", "清空时同时将未完成文件和 .aria2 控制文件移至废纸篓")
                    : tr(store.isZH, "Configure a Local Mount Path in Server Settings to delete remote files", "在服务器设置中配置「本地挂载路径」后即可同时删除远程文件")
            )

            Button {
                let shouldDelete = store.canDeleteLocalFilesOnSelectedServer && store.deleteFilesWhenClearingFailed
                if shouldDelete {
                    showClearFailedDeleteConfirm = true
                } else {
                    Task {
                        await store.clearAllFailed(deleteFiles: false)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    if store.isClearingFailed {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .medium))
                    }
                    Text(tr(store.isZH, "Clear All Failed", "一键清空失败任务"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(FlowPalette.danger, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(ScalePressButtonStyle())
            .disabled(store.isClearingFailed)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(FlowPalette.danger.opacity(0.05))
    }

    // MARK: - Crafted Onboarding / Empty / Error States

    private func connectionErrorHero(message: String) -> some View {
        let isLocalUnstarted = store.selectedProfile.isLocalManaged
        let hasLocalBinary = store.localDaemonStatus?.binaryPath != nil

        return VStack(spacing: 18) {
            AppIconMarkView(size: 68)

            VStack(spacing: 6) {
                Text(
                    isLocalUnstarted
                        ? (hasLocalBinary
                            ? tr(store.isZH, "Start Local Engine or Connect a Server", "启动本地引擎或连接远程服务器")
                            : tr(store.isZH, "Connect to an aria2 Server", "连接到 aria2 服务器"))
                        : tr(store.isZH, "Unable to Reach Server", "无法连接到服务器")
                )
                .font(.title3.weight(.semibold))

                Text(
                    isLocalUnstarted
                        ? (hasLocalBinary
                            ? tr(store.isZH, "Launch the built-in local aria2 engine with one click, or connect to your NAS / remote HTTPS/WSS server.", "一键启动本地下载引擎，或添加你的 NAS / 远程 HTTPS/WSS 服务器。")
                            : tr(store.isZH, "Connect to a NAS or remote aria2 server, or install local aria2 via Homebrew.", "可直接添加 NAS / 远程 aria2 服务器，或通过 Homebrew 安装本地 aria2 引擎。"))
                        : message
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            }

            HStack(spacing: 10) {
                if isLocalUnstarted && hasLocalBinary {
                    Button {
                        Task { await store.startLocalDaemon() }
                    } label: {
                        Label(tr(store.isZH, "Start Local Engine", "启动本地引擎"), systemImage: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button(tr(store.isZH, "Add Remote Server", "添加远程服务器")) {
                        store.openNewServerEditor()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button {
                        store.openNewServerEditor()
                    } label: {
                        Label(tr(store.isZH, "Add Server", "添加服务器"), systemImage: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button(tr(store.isZH, "Retry", "重试")) {
                        Task { await store.connect(to: store.selectedServerID) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateHero: some View {
        VStack(spacing: 16) {
            if store.searchQuery.isEmpty {
                AppIconMarkView(size: 64)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.tertiary)
            }

            VStack(spacing: 5) {
                Text(
                    store.searchQuery.isEmpty
                        ? tr(store.isZH, "Ready to Download", "准备就绪")
                        : tr(store.isZH, "No Matching Downloads", "没有匹配的下载任务")
                )
                .font(.title3.weight(.semibold))

                Text(
                    store.searchQuery.isEmpty
                        ? tr(store.isZH, "Press ⌘N to add URLs or drop a .torrent file anywhere here.", "按 ⌘N 添加下载链接，或直接将 .torrent 文件拖放到此处。")
                        : tr(store.isZH, "Try adjusting your search query or switching views.", "请尝试调整搜索词或切换侧边栏视图。")
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            }

            if store.searchQuery.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        store.showAddDownloadSheet = true
                    } label: {
                        Label(tr(store.isZH, "Add Download", "添加下载"), systemImage: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button {
                        withAnimation(FlowMotion.snappy) {
                            store.viewMode = .minimal
                        }
                    } label: {
                        Label(tr(store.isZH, "Minimal Mode", "极简悬浮模式"), systemImage: "rectangle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(.primary.opacity(0.09), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }

                HStack(spacing: 14) {
                    emptyShortcutPill(keys: "⌘N", label: tr(store.isZH, "Add URL", "添加链接"))
                    emptyShortcutPill(keys: "⌘\\", label: tr(store.isZH, "Minimal", "极简视图"))
                    emptyShortcutPill(keys: "⌘⇧N", label: tr(store.isZH, "Add Server", "添加服务器"))
                }
                .padding(.top, 4)
            } else {
                Button(tr(store.isZH, "Clear Filter", "清除筛选")) {
                    withAnimation(FlowMotion.snappy) {
                        store.searchQuery = ""
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyShortcutPill(keys: String, label: String) -> some View {
        HStack(spacing: 5) {
            Text(keys)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5.5)
                .padding(.vertical, 2)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.6)
                )
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func taskContextMenu(for task: DownloadTask) -> some View {
        let targets = store.selectedTaskIDs.contains(task.gid) ? store.selectedTasks : [task]

        if targets.contains(where: \.isSeedingCompleted) {
            Button(tr(store.isZH, "Stop Seeding & Mark Completed", "停止做种并标记为已完成")) {
                Task { await store.finishSeedingTasks(targets) }
            }
        }
        if targets.contains(where: { $0.status == .active || $0.status == .waiting }) {
            Button(tr(store.isZH, "Pause", "暂停")) {
                Task { await store.pauseTasks(targets) }
            }
        }
        if targets.contains(where: { $0.status == .paused }) {
            Button(tr(store.isZH, "Resume", "继续下载")) {
                Task { await store.resumeTasks(targets) }
            }
        }
        if task.status.isFailed && task.primaryURI != nil {
            Button(tr(store.isZH, "Retry Download", "重新下载")) {
                Task { await store.retryTask(task) }
            }
        }
        if task.status == .waiting || task.status == .paused {
            Menu(tr(store.isZH, "Queue Position", "队列顺序")) {
                Button(tr(store.isZH, "Move to Top", "移到队首")) {
                    Task { await store.moveTaskInQueue(task, offset: 0, how: .set) }
                }
                Button(tr(store.isZH, "Move Up", "上移一位")) {
                    Task { await store.moveTaskInQueue(task, offset: -1, how: .current) }
                }
                Button(tr(store.isZH, "Move Down", "下移一位")) {
                    Task { await store.moveTaskInQueue(task, offset: 1, how: .current) }
                }
                Button(tr(store.isZH, "Move to Bottom", "移到队尾")) {
                    Task { await store.moveTaskInQueue(task, offset: 0, how: .end) }
                }
            }
        }

        Divider()

        if store.localURL(for: task) != nil {
            Button(tr(store.isZH, "Reveal in Finder", "在访达中显示")) {
                store.revealInFinder(task)
            }
        }
        Button(tr(store.isZH, "Copy Source URL", "复制下载链接")) {
            store.copyPrimaryURI(task)
        }

        Divider()

        Button(tr(store.isZH, "Remove", "移除"), role: .destructive) {
            Task { await store.removeTasks(targets, force: false) }
        }
        if targets.contains(where: { $0.status.isRunningOrQueued }) {
            Button(tr(store.isZH, "Force Remove", "强制移除"), role: .destructive) {
                Task { await store.removeTasks(targets, force: true) }
            }
        }
    }

    // MARK: - Drag & Drop

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        DropPayloadLoader.load(providers: providers) { urls in
            store.handleExternalURLs(urls)
        }
    }
}

// MARK: - Virtualized, Zero-Shapeshift Download Card Row

private struct DownloadCardRow: View, Equatable {
    let task: DownloadTask
    let density: ListDensity
    let isSelected: Bool
    let zh: Bool
    let canReveal: Bool
    let onPause: () -> Void
    let onResume: () -> Void
    let onRetry: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    nonisolated static func == (lhs: DownloadCardRow, rhs: DownloadCardRow) -> Bool {
        lhs.task == rhs.task
            && lhs.density == rhs.density
            && lhs.isSelected == rhs.isSelected
            && lhs.zh == rhs.zh
            && lhs.canReveal == rhs.canReveal
    }

    private var tint: Color {
        FlowPalette.statusColor(task.status, isSeeder: task.isSeeder)
    }

    private var showActions: Bool {
        isHovered || isSelected
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: density == .comfortable ? 11 : 8, style: .continuous)
        Group {
            if density == .compact {
                compactContent
            } else {
                comfortableContent
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, density == .comfortable ? 11 : 7)
        .background(cardBackground, in: shape)
        .overlay(
            shape.strokeBorder(borderColor, lineWidth: isSelected ? 1.2 : 0.7)
        )
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    private var cardBackground: Color {
        if isSelected {
            return FlowPalette.accent.opacity(0.09)
        }
        if isHovered {
            return FlowPalette.hoverFill
        }
        return FlowPalette.subtleFill
    }

    private var borderColor: Color {
        if isSelected {
            return FlowPalette.accent.opacity(0.45)
        }
        if isHovered {
            return Color.primary.opacity(0.12)
        }
        return FlowPalette.hairline
    }

    private var comfortableContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                PulseDot(
                    color: tint,
                    isPulsing: task.status == .active && (task.downloadSpeed > 0 || (task.isSeeder && task.uploadSpeed > 0)),
                    size: 7
                )

                Text(task.displayName)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if task.isBitTorrent {
                    Text("BT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }

                Spacer(minLength: 8)

                // Fixed-width reserved action slot: fades opacity only, zero horizontal/vertical shapeshift on hover
                hoverActionCluster
                    .frame(width: 56, alignment: .trailing)
                    .opacity(showActions ? 1 : 0)
                    .allowsHitTesting(showActions)

                // Fixed-width trailing metric/status so nothing shifts across rows or ticks
                Group {
                    if task.isFetchingMetadata {
                        Text(tr(zh, "Fetching metadata…", "获取元数据中…"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FlowPalette.accent)
                    } else if task.status == .active && task.isSeeder {
                        Text(task.uploadSpeed > 0 ? "↑ \(ByteFormatting.speed(task.uploadSpeed))" : tr(zh, "Seeding", "做种中"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(FlowPalette.success)
                    } else if task.status == .active {
                        Text(ByteFormatting.speed(task.downloadSpeed))
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(FlowPalette.accent)
                    } else {
                        Text(localizedStatus)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(task.status.isFailed ? FlowPalette.danger : .secondary)
                    }
                }
                .frame(minWidth: 68, alignment: .trailing)
            }

            FlowProgressBar(
                progress: task.progress,
                tint: tint,
                isActive: task.status == .active,
                height: 4.5
            )

            HStack(spacing: 8) {
                Text("\(ByteFormatting.bytes(task.completedLength)) / \(task.totalLength > 0 ? ByteFormatting.bytes(task.totalLength) : "—")")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.quaternary)

                Text(String(format: "%.0f%%", task.progress * 100))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)

                if task.status == .active {
                    if let eta = task.etaSeconds {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(ByteFormatting.eta(eta))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if task.connections > 0 {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(task.isBitTorrent
                             ? "\(task.connections) \(tr(zh, "peers", "节点"))"
                             : "\(task.connections) \(tr(zh, "conn", "连接"))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }

                    if task.uploadSpeed > 0 {
                        Text("· ↑ \(ByteFormatting.compactSpeed(task.uploadSpeed))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                if let errMsg = task.errorMessage, task.status.isFailed {
                    Text("· \(errMsg)")
                        .font(.system(size: 11))
                        .foregroundStyle(FlowPalette.danger)
                        .lineLimit(1)
                }

                Spacer()
            }
        }
    }

    private var compactContent: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tint)
                .frame(width: 6.5, height: 6.5)

            Text(task.displayName)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            // Fixed-width reserved action slot: fades in place with zero layout shift
            hoverActionCluster
                .frame(width: 56, alignment: .trailing)
                .opacity(showActions ? 1 : 0)
                .allowsHitTesting(showActions)

            FlowProgressBar(
                progress: task.progress,
                tint: tint,
                isActive: task.status == .active,
                height: 4
            )
            .frame(width: 84)

            Text(String(format: "%3.0f%%", task.progress * 100))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)

            Text(
                task.status == .active
                    ? (task.isSeeder
                        ? (task.uploadSpeed > 0 ? "↑ \(ByteFormatting.compactSpeed(task.uploadSpeed))" : tr(zh, "Seeding", "做种中"))
                        : ByteFormatting.compactSpeed(task.downloadSpeed))
                    : localizedStatus
            )
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(task.status == .active ? (task.isSeeder ? FlowPalette.success : FlowPalette.accent) : .secondary)
                .frame(width: 72, alignment: .trailing)
        }
    }

    private var hoverActionCluster: some View {
        HStack(spacing: 2) {
            switch task.status {
            case .active, .waiting:
                QuietIconButton(systemImage: "pause.fill", helpText: tr(zh, "Pause", "暂停"), action: onPause)
            case .paused:
                QuietIconButton(systemImage: "play.fill", helpText: tr(zh, "Resume", "继续"), action: onResume)
            case .error, .removed:
                if task.primaryURI != nil {
                    QuietIconButton(systemImage: "arrow.clockwise", helpText: tr(zh, "Retry", "重试"), action: onRetry)
                }
            case .complete:
                if canReveal {
                    QuietIconButton(systemImage: "folder", helpText: tr(zh, "Reveal in Finder", "在访达中显示"), action: onReveal)
                }
            }
            QuietIconButton(systemImage: "xmark", helpText: tr(zh, "Remove", "移除"), roleColor: FlowPalette.danger, action: onRemove)
        }
    }

    private var localizedStatus: String {
        switch task.status {
        case .active: return task.isSeeder ? tr(zh, "Seeding", "做种中") : tr(zh, "Active", "下载中")
        case .waiting: return tr(zh, "Waiting", "等待中")
        case .paused: return tr(zh, "Paused", "已暂停")
        case .complete: return tr(zh, "Completed", "已完成")
        case .error: return tr(zh, "Failed", "失败")
        case .removed: return tr(zh, "Removed", "已移除")
        }
    }
}

/// Configures the backing `NSTableView` of SwiftUI's `List(selection:)` so native macOS
/// multi-select (`⌘-click`, `⇧-click`, `⌘A`, arrow keys) works while letting `DownloadCardRow`
/// draw its own crisp rounded card highlight without AppKit's full-width blue selection bar.
private struct TableViewMultiSelectConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> TableViewObserverNSView {
        TableViewObserverNSView()
    }

    func updateNSView(_ nsView: TableViewObserverNSView, context: Context) {
        nsView.scheduleConfigure()
    }

    static func dismantleNSView(_ nsView: TableViewObserverNSView, coordinator: ()) {
        nsView.tearDown()
    }

    @MainActor
    final class TableViewObserverNSView: NSView {
        private weak var observedTableView: NSTableView?
        private var highlightStyleObservation: NSKeyValueObservation?
        private var pendingConfigure = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            scheduleConfigure()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                tearDown()
            } else {
                scheduleConfigure()
            }
        }

        override func layout() {
            super.layout()
            guard let tableView = observedTableView,
                  tableView.selectionHighlightStyle == .none else {
                scheduleConfigure()
                return
            }
        }

        func tearDown() {
            highlightStyleObservation?.invalidate()
            highlightStyleObservation = nil
            observedTableView = nil
        }

        func scheduleConfigure() {
            configureIfPossible()
            guard !pendingConfigure else { return }
            pendingConfigure = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingConfigure = false
                self.configureIfPossible()
            }
        }

        private func configureIfPossible() {
            guard let tableView = locateAssociatedTableView() else {
                return
            }

            if observedTableView !== tableView {
                highlightStyleObservation?.invalidate()
                observedTableView = tableView
                highlightStyleObservation = tableView.observe(\.selectionHighlightStyle, options: [.new]) { [weak tableView] _, _ in
                    MainActor.assumeIsolated {
                        guard let tableView, tableView.selectionHighlightStyle != .none else { return }
                        Self.applySettings(to: tableView)
                    }
                }
            }

            Self.applySettings(to: tableView)
        }

        private static func applySettings(to tableView: NSTableView) {
            if tableView.selectionHighlightStyle != .none {
                tableView.selectionHighlightStyle = .none
            }
            if !tableView.allowsMultipleSelection {
                tableView.allowsMultipleSelection = true
            }
            if !tableView.allowsEmptySelection {
                tableView.allowsEmptySelection = true
            }
            tableView.enumerateAvailableRowViews { rowView, _ in
                if rowView.selectionHighlightStyle != .none {
                    rowView.selectionHighlightStyle = .none
                }
            }
        }

        private func locateAssociatedTableView() -> NSTableView? {
            if let existing = observedTableView, existing.window === window, existing.window != nil {
                return existing
            }
            guard let searchRoot = window?.contentView else {
                return nil
            }
            var candidates: [NSTableView] = []
            collectTableViews(in: searchRoot, into: &candidates)
            guard !candidates.isEmpty else { return nil }
            if candidates.count == 1 {
                return candidates[0]
            }
            let myFrameInWindow = convert(bounds, to: nil)
            if !myFrameInWindow.isEmpty {
                if let matching = candidates.first(where: { tableView in
                    let host = tableView.enclosingScrollView ?? tableView
                    return host.convert(host.bounds, to: nil).intersects(myFrameInWindow)
                }) {
                    return matching
                }
            }
            return candidates.first
        }

        private func collectTableViews(in view: NSView, into result: inout [NSTableView]) {
            if let tableView = view as? NSTableView {
                result.append(tableView)
                return
            }
            for subview in view.subviews {
                collectTableViews(in: subview, into: &result)
            }
        }
    }
}

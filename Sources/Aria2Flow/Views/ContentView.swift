import Aria2Core
import Charts
import SwiftUI

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var showSidebar: Bool = true
    @State private var showClearFailedDeleteConfirm: Bool = false

    var body: some View {
        ZStack {
            if store.viewMode == .minimal {
                minimalShell
                    .transition(.opacity)
            } else {
                fullReviewShell
                    .transition(.opacity)
            }
        }
        .animation(FlowMotion.smooth, value: store.viewMode)
        .sheet(isPresented: $store.showAddDownloadSheet) {
            AddDownloadSheet(store: store)
        }
        .sheet(item: $store.serverEditorContext) { ctx in
            ServerEditorSheet(store: store, context: ctx)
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
            let count = store.count(for: .failed)
            Text(tr(
                store.isZH,
                "Partial downloads and .aria2 control files for \(count) failed task(s) will be moved to Trash, or permanently deleted if the volume does not support Trash.",
                "将同时删除 \(count) 个失败任务的未完成文件和 .aria2 控制文件。支持废纸篓的磁盘会移至废纸篓，网络共享盘（SMB/NFS）可能会被永久删除。"
            ))
        }
    }

    // MARK: - Minimal Mode Shell (Default)

    private var minimalShell: some View {
        MinimalView(store: store)
    }

    // MARK: - Full Review Mode Shell (Pure SwiftUI layout — exact 1:1 mouse hit-testing)

    private var fullReviewShell: some View {
        HStack(spacing: 0) {
            if showSidebar {
                VStack(spacing: 0) {
                    // Integrated sidebar titlebar row aligned 1:1 with the 40pt native titlebar
                    HStack {
                        Spacer().frame(width: 68)
                        Spacer()
                        QuietIconButton(
                            systemImage: "sidebar.leading",
                            helpText: tr(store.isZH, "Hide Sidebar", "隐藏侧边栏")
                        ) {
                            withAnimation(FlowMotion.smooth) {
                                showSidebar = false
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(WindowTitlebarDoubleClickArea())

                    SidebarView(store: store)
                }
                .frame(width: 224)
                .background {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .allowsHitTesting(false)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))

                Divider().opacity(0.6)
            }

            // Main detail column
            VStack(spacing: 0) {
                fullTopBar
                Divider().opacity(0.55)

                ZStack(alignment: .bottom) {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            ThroughputHeroHeader(store: store)
                            Divider().opacity(0.45)

                            DownloadListView(store: store)

                            Divider().opacity(0.45)
                            StatusBarView(store: store)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if store.showInspector {
                            Divider().opacity(0.55)
                            InspectorView(store: store)
                                .background(.ultraThinMaterial.opacity(0.7))
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }

                    if let banner = store.bannerMessage {
                        FloatingToastView(
                            message: banner,
                            isError: store.bannerIsError,
                            onDismiss: {
                                withAnimation(FlowMotion.snappy) {
                                    store.bannerMessage = nil
                                }
                            }
                        )
                        .padding(.bottom, 42)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(FlowMotion.snappy, value: store.bannerMessage)
                .animation(FlowMotion.smooth, value: store.showInspector)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    // MARK: - Integrated Full Mode Top Bar

    private var fullTopBar: some View {
        HStack(spacing: 6) {
            if !showSidebar {
                Spacer().frame(width: 68)
                QuietIconButton(
                    systemImage: "sidebar.leading",
                    helpText: tr(store.isZH, "Show Sidebar", "显示侧边栏")
                ) {
                    withAnimation(FlowMotion.smooth) {
                        showSidebar = true
                    }
                }
            }

            QuietIconButton(
                systemImage: "plus",
                helpText: tr(store.isZH, "Add Download (⌘N)", "添加下载 (⌘N)")
            ) {
                store.showAddDownloadSheet = true
            }

            let willResume = store.canResumeSelected && !store.canPauseSelected
            QuietIconButton(
                systemImage: willResume ? "play" : "pause",
                helpText: tr(store.isZH, "Pause / Resume Selected (⌘P)", "暂停 / 继续选中项 (⌘P)")
            ) {
                Task { await store.togglePauseSelected() }
            }
            .disabled(!store.canTogglePauseSelected)
            .opacity(store.canTogglePauseSelected ? 1.0 : 0.35)

            QuietIconButton(
                systemImage: "trash",
                helpText: tr(store.isZH, "Remove Selected", "移除选中项"),
                roleColor: FlowPalette.danger
            ) {
                Task { await store.removeTasks(store.selectedTasks) }
            }
            .disabled(store.selectedTasks.isEmpty)
            .opacity(store.selectedTasks.isEmpty ? 0.35 : 1.0)

            Divider().frame(height: 16).opacity(0.4).padding(.horizontal, 4)

            QuietIconButton(
                systemImage: "rectangle",
                helpText: tr(store.isZH, "Switch to Minimal Mode (⌘\\)", "切换极简模式 (⌘\\)")
            ) {
                withAnimation(FlowMotion.smooth) {
                    store.viewMode = .minimal
                }
            }

            Menu {
                Button(tr(store.isZH, "Pause All", "全部暂停")) {
                    Task { await store.pauseAll() }
                }
                Button(tr(store.isZH, "Resume All", "全部继续")) {
                    Task { await store.resumeAll() }
                }
                Divider()
                Button(tr(store.isZH, "Clear All Failed Downloads", "清空全部失败任务")) {
                    Task { await store.clearAllFailed(deleteFiles: false) }
                }
                .disabled(store.count(for: .failed) == 0)

                if store.canDeleteLocalFilesOnSelectedServer {
                    Button(tr(store.isZH, "Clear All Failed & Delete Files", "清空失败任务并删除文件"), role: .destructive) {
                        showClearFailedDeleteConfirm = true
                    }
                    .disabled(store.count(for: .failed) == 0)
                }

                Button(tr(store.isZH, "Clear Completed / Stopped", "清理已完成与已停止")) {
                    Task { await store.purgeStopped() }
                }
                Divider()
                Button(tr(store.isZH, "Refresh Now", "立即刷新")) {
                    Task { await store.refreshNow() }
                }
                Divider()
                Section(tr(store.isZH, "Language / 语言", "语言 / Language")) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            store.language = lang
                        } label: {
                            if store.language == lang {
                                Label(lang.label(zh: store.isZH), systemImage: "checkmark")
                            } else {
                                Text(lang.label(zh: store.isZH))
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .tint(.secondary)
            .help(tr(store.isZH, "More Actions", "更多操作"))

            QuietIconButton(
                systemImage: "sidebar.trailing",
                helpText: tr(store.isZH, "Toggle Inspector (⌘⌥I)", "切换检查器 (⌘⌥I)")
            ) {
                withAnimation(FlowMotion.smooth) {
                    store.showInspector.toggle()
                }
            }

            Spacer(minLength: 12)

            // Crisp inline search capsule
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                TextField(tr(store.isZH, "Filter downloads…", "筛选下载任务…"), text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(width: 220)
            .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(FlowPalette.hairline, lineWidth: 0.65)
            )
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background {
            ZStack {
                Rectangle()
                    .fill(.bar.opacity(0.65))
                    .allowsHitTesting(false)
                WindowTitlebarDoubleClickArea()
            }
        }
    }
}

/// Isolated subview so 1-second speed ticks only re-render the throughput header
/// without invalidating `ContentView`, `SidebarView`, or active toolbar menus.
private struct ThroughputHeroHeader: View {
    @Bindable var store: AppStore

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(store.isZH, "DOWNLOAD", "下载速度"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(.tertiary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.globalStat.downloadSpeed > 0 ? FlowPalette.accent : .secondary)
                    Text(ByteFormatting.speed(store.globalStat.downloadSpeed))
                        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                }
            }

            Divider().frame(height: 26).opacity(0.45)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr(store.isZH, "UPLOAD", "上传速度"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(.tertiary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.globalStat.uploadSpeed > 0 ? FlowPalette.success : .secondary)
                    Text(ByteFormatting.speed(store.globalStat.uploadSpeed))
                        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                }
            }

            if store.globalSpeedHistory.count >= 2 && store.globalSpeedHistory.contains(where: { $0.downloadBytesPerSec > 0 }) {
                Chart(store.globalSpeedHistory) { sample in
                    AreaMark(
                        x: .value("T", sample.timestamp),
                        y: .value("Down", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [FlowPalette.accent.opacity(0.22), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("T", sample.timestamp),
                        y: .value("Down", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(FlowPalette.accent.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: true))
                .frame(maxWidth: 160, maxHeight: 30)
                .transition(.opacity)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                SortMenuButton(store: store)

                QuietIconButton(
                    systemImage: store.density == .comfortable ? "rectangle.grid.1x2" : "list.bullet",
                    helpText: tr(store.isZH, "Toggle Row Density", "切换列表密度")
                ) {
                    withAnimation(FlowMotion.snappy) {
                        store.density = store.density == .comfortable ? .compact : .comfortable
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar.opacity(0.5))
    }
}

/// Isolated bottom status bar so connection/count updates do not invalidate `ContentView`.
private struct StatusBarView: View {
    @Bindable var store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            PulseDot(
                color: statusDotColor,
                isPulsing: (store.globalStat.downloadSpeed > 0 || store.globalStat.uploadSpeed > 0) && statusDotColor == FlowPalette.success,
                size: 6
            )
            Text(connectionLabel)
                .font(.system(size: 11.5))
                .foregroundStyle(isConnectionError ? FlowPalette.danger : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(connectionHelpText)

            Spacer()

            Text("\(store.filteredTasks.count) \(tr(store.isZH, "items", "项")) · \(store.globalStat.numActive) \(tr(store.isZH, "active", "进行中"))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar.opacity(0.8))
    }

    private var isLocalStopped: Bool {
        if case .error = store.connectionState {
            return store.selectedProfile.isLocalManaged && !(store.localDaemonStatus?.isRunning ?? false)
        }
        return false
    }

    private var statusDotColor: Color {
        switch store.connectionState {
        case .connected: return FlowPalette.success
        case .connecting: return FlowPalette.warning
        case .error: return isLocalStopped ? .secondary.opacity(0.45) : FlowPalette.danger
        case .disconnected: return .secondary
        }
    }

    private var isConnectionError: Bool {
        if case .error = store.connectionState { return !isLocalStopped }
        return false
    }

    private var connectionHelpText: String {
        if isLocalStopped {
            return tr(store.isZH, "Local aria2 engine is stopped", "本地 aria2 引擎未启动")
        }
        if case .error(let message) = store.connectionState {
            return message
        }
        return connectionLabel
    }

    private var connectionLabel: String {
        switch store.connectionState {
        case .connected(let transport, let version):
            let verPart = version.isEmpty ? "" : " · aria2 \(version)"
            return "\(store.selectedProfile.name) · \(transport.rawValue)\(verPart)"
        case .connecting:
            return "\(store.selectedProfile.name) · \(tr(store.isZH, "Connecting…", "连接中…"))"
        case .error(let message):
            if isLocalStopped {
                return "\(store.selectedProfile.name) · \(tr(store.isZH, "Engine stopped", "引擎未启动"))"
            }
            return "\(store.selectedProfile.name) · \(message)"
        case .disconnected:
            return tr(store.isZH, "Disconnected", "未连接")
        }
    }
}

private struct SortMenuButton: View {
    @Bindable var store: AppStore
    @State private var isHovered = false

    private var leadingSymbol: String {
        if store.sortOrder == .defaultOrder {
            return "arrow.up.arrow.down"
        }
        return store.sortAscending ? "arrow.up" : "arrow.down"
    }

    var body: some View {
        Menu {
            ForEach(DownloadSortOrder.allCases) { order in
                Button {
                    if store.sortOrder == order {
                        store.sortAscending.toggle()
                    } else {
                        store.sortOrder = order
                        // Default sensible direction: A→Z for Name, High→Low for Speed/Size/Progress
                        store.sortAscending = (order == .name)
                    }
                } label: {
                    if store.sortOrder == order {
                        Label(order.title(zh: store.isZH), systemImage: "checkmark")
                    } else {
                        Text(order.title(zh: store.isZH))
                    }
                }
            }

            Divider()

            Button {
                store.sortAscending = true
            } label: {
                if store.sortAscending {
                    Label(tr(store.isZH, "Ascending", "升序"), systemImage: "checkmark")
                } else {
                    Text(tr(store.isZH, "Ascending", "升序"))
                }
            }

            Button {
                store.sortAscending = false
            } label: {
                if !store.sortAscending {
                    Label(tr(store.isZH, "Descending", "降序"), systemImage: "checkmark")
                } else {
                    Text(tr(store.isZH, "Descending", "降序"))
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: leadingSymbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(store.sortOrder.title(zh: store.isZH))
                    .font(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                isHovered ? FlowPalette.hoverFill : FlowPalette.subtleFill,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isHovered ? Color.primary.opacity(0.14) : FlowPalette.hairline, lineWidth: 0.65)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .tint(.secondary)
        .fixedSize()
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(tr(store.isZH, "Sort Downloads", "排序方式"))
    }
}

import Aria2Core
import Charts
import SwiftUI

struct ContentView: View {
    @Bindable var store: AppStore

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
    }

    // MARK: - Minimal Mode Shell (Default — zero native toolbar chrome)

    private var minimalShell: some View {
        MinimalView(store: store)
    }

    // MARK: - Full Review Mode Shell

    private var fullReviewShell: some View {
        NavigationSplitView {
            SidebarView(store: store)
        } detail: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    throughputHeroHeader
                    Divider().opacity(0.5)

                    DownloadListView(store: store)

                    Divider().opacity(0.5)
                    statusBar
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
            .inspector(isPresented: $store.showInspector) {
                InspectorView(store: store)
            }
        }
        .navigationTitle(store.selectedProfile.name)
        .searchable(text: $store.searchQuery, prompt: tr(store.isZH, "Filter downloads…", "筛选下载任务…"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.showAddDownloadSheet = true
                } label: {
                    Label(tr(store.isZH, "Add", "添加"), systemImage: "plus")
                }
                .help(tr(store.isZH, "Add URL, Magnet, or Torrent (⌘N)", "添加链接、磁力链或种子 (⌘N)"))

                Button {
                    Task { await store.togglePauseSelected() }
                } label: {
                    let willResume = !store.selectedTasks.isEmpty
                        && !store.selectedTasks.contains(where: { $0.status == .active || $0.status == .waiting })
                    Label(
                        willResume ? tr(store.isZH, "Resume", "继续") : tr(store.isZH, "Pause", "暂停"),
                        systemImage: willResume ? "play" : "pause"
                    )
                }
                .disabled(store.selectedTasks.isEmpty)
                .help(tr(store.isZH, "Pause / Resume Selected (⌘P)", "暂停 / 继续选中项 (⌘P)"))

                Button {
                    Task { await store.removeTasks(store.selectedTasks) }
                } label: {
                    Label(tr(store.isZH, "Remove", "移除"), systemImage: "trash")
                }
                .disabled(store.selectedTasks.isEmpty)
                .help(tr(store.isZH, "Remove Selected", "移除选中项"))
            }

            ToolbarItemGroup(placement: .automatic) {
                modeToggleButton

                Menu {
                    Button(tr(store.isZH, "Pause All", "全部暂停")) {
                        Task { await store.pauseAll() }
                    }
                    Button(tr(store.isZH, "Resume All", "全部继续")) {
                        Task { await store.resumeAll() }
                    }
                    Divider()
                    Button(tr(store.isZH, "Clear Completed / Stopped", "清理已完成与已停止")) {
                        Task { await store.purgeStopped() }
                    }
                    Divider()
                    Button(tr(store.isZH, "Refresh Now", "立即刷新")) {
                        Task { await store.refreshNow() }
                    }
                } label: {
                    Label(tr(store.isZH, "More", "更多"), systemImage: "ellipsis.circle")
                }

                Button {
                    withAnimation(FlowMotion.smooth) {
                        store.showInspector.toggle()
                    }
                } label: {
                    Label(tr(store.isZH, "Inspector", "检查器"), systemImage: "sidebar.trailing")
                }
                .help(tr(store.isZH, "Toggle Inspector (⌘⌥I)", "切换检查器 (⌘⌥I)"))
            }
        }
    }

    // MARK: - Shared Controls

    private var modeToggleButton: some View {
        Button {
            withAnimation(FlowMotion.smooth) {
                store.viewMode = store.viewMode == .minimal ? .full : .minimal
            }
        } label: {
            Label(
                store.viewMode == .minimal
                    ? tr(store.isZH, "Full View", "完整视图")
                    : tr(store.isZH, "Minimal", "极简视图"),
                systemImage: store.viewMode == .minimal ? "rectangle.split.3x1" : "rectangle"
            )
        }
        .help(tr(store.isZH, "Switch Minimal / Full Review Mode (⌘\\)", "切换极简 / 完整模式 (⌘\\)"))
    }

    private var serverMenuPill: some View {
        Menu {
            ForEach(store.profiles) { profile in
                Button {
                    store.selectServer(profile.id)
                } label: {
                    HStack {
                        Text(profile.name)
                        if profile.id == store.selectedServerID {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Button(tr(store.isZH, "Edit Current Server…", "编辑当前服务器…")) {
                store.openEditServerEditor(store.selectedProfile)
            }
            Button(tr(store.isZH, "Add Server…", "添加服务器…")) {
                store.openNewServerEditor()
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6.5, height: 6.5)
                Text(store.selectedProfile.name)
                    .font(.system(size: 12, weight: .medium))
            }
        }
    }

    // MARK: - Full Mode Live Throughput Hero Strip

    private var throughputHeroHeader: some View {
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
                        .contentTransition(.numericText())
                        .animation(FlowMotion.snappy, value: store.globalStat.downloadSpeed)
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
                        .contentTransition(.numericText())
                        .animation(FlowMotion.snappy, value: store.globalStat.uploadSpeed)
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
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("T", sample.timestamp),
                        y: .value("Down", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(FlowPalette.accent.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(maxWidth: 160, maxHeight: 30)
                .transition(.opacity)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Menu {
                    Picker(tr(store.isZH, "Sort By", "排序方式"), selection: $store.sortOrder) {
                        ForEach(DownloadSortOrder.allCases) { order in
                            Text(order.title(zh: store.isZH)).tag(order)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 10.5, weight: .medium))
                        Text(store.sortOrder.title(zh: store.isZH))
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(FlowPalette.hairline, lineWidth: 0.6)
                    )
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .tint(.secondary)
                .fixedSize()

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
        .padding(.vertical, 12)
        .background(.bar.opacity(0.65))
    }

    // MARK: - Quiet Bottom Status Bar

    private var statusBar: some View {
        HStack(spacing: 10) {
            PulseDot(
                color: statusDotColor,
                isPulsing: store.globalStat.numActive > 0 && statusDotColor == FlowPalette.success,
                size: 6
            )
            Text(connectionLabel)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Text("\(store.filteredTasks.count) \(tr(store.isZH, "items", "项")) · \(store.globalStat.numActive) \(tr(store.isZH, "active", "进行中"))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar.opacity(0.8))
    }

    private var statusDotColor: Color {
        switch store.connectionState {
        case .connected: return FlowPalette.success
        case .connecting: return FlowPalette.warning
        case .error: return FlowPalette.danger
        case .disconnected: return .secondary
        }
    }

    private var connectionLabel: String {
        switch store.connectionState {
        case .connected(let transport, let version):
            let verPart = version.isEmpty ? "" : " · aria2 \(version)"
            return "\(store.selectedProfile.name) · \(transport.rawValue)\(verPart)"
        case .connecting:
            return "\(store.selectedProfile.name) · \(tr(store.isZH, "Connecting…", "连接中…"))"
        case .error:
            return "\(store.selectedProfile.name) · \(tr(store.isZH, "Disconnected", "未连接"))"
        case .disconnected:
            return tr(store.isZH, "Disconnected", "未连接")
        }
    }
}

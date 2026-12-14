import Aria2Core
import SwiftUI
import UniformTypeIdentifiers

struct DownloadListView: View {
    @Bindable var store: AppStore
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if case .error(let message) = store.connectionState, store.tasks.isEmpty {
                connectionErrorHero(message: message)
            } else if store.filteredTasks.isEmpty {
                emptyStateHero
            } else {
                ScrollView {
                    LazyVStack(spacing: store.density == .comfortable ? 8 : 4) {
                        ForEach(store.filteredTasks) { task in
                            let isSelected = store.selectedTaskIDs.contains(task.gid)
                            DownloadCardRow(
                                task: task,
                                density: store.density,
                                isSelected: isSelected,
                                zh: store.isZH,
                                canReveal: store.localURL(for: task) != nil,
                                onSelect: { multi in
                                    handleSelection(gid: task.gid, additive: multi)
                                },
                                onPause: { Task { await store.pauseTasks([task]) } },
                                onResume: { Task { await store.resumeTasks([task]) } },
                                onRetry: { Task { await store.retryTask(task) } },
                                onReveal: { store.revealInFinder(task) },
                                onRemove: { Task { await store.removeTasks([task]) } }
                            )
                            .contextMenu {
                                taskContextMenu(for: task)
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .animation(FlowMotion.snappy, value: store.filteredTasks.map(\.gid))
                }
                .onTapGesture {
                    withAnimation(FlowMotion.gentle) {
                        store.selectedTaskIDs.removeAll()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    }

    private func handleSelection(gid: String, additive: Bool) {
        withAnimation(FlowMotion.snappy) {
            if additive {
                if store.selectedTaskIDs.contains(gid) {
                    store.selectedTaskIDs.remove(gid)
                } else {
                    store.selectedTaskIDs.insert(gid)
                }
            } else {
                store.selectedTaskIDs = [gid]
                if !store.showInspector {
                    store.showInspector = true
                }
            }
        }
        if let primary = store.primarySelectedTask {
            Task { await store.refreshInspectorIfNeeded(for: primary, force: true) }
        }
    }

    // MARK: - Crafted Onboarding / Empty / Error States

    private func connectionErrorHero(message: String) -> some View {
        VStack(spacing: 18) {
            AppIconMarkView(size: 68)

            VStack(spacing: 6) {
                Text(tr(store.isZH, "Connect to an aria2 Server", "连接到 aria2 服务器"))
                    .font(.title3.weight(.semibold))
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            HStack(spacing: 10) {
                Button {
                    store.openNewServerEditor()
                } label: {
                    Label(tr(store.isZH, "Add Remote HTTPS Server", "添加远程 HTTPS 服务器"), systemImage: "lock.shield")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            LinearGradient(
                                colors: [FlowPalette.accentCyan.opacity(0.95), FlowPalette.accent],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                        )
                        .shadow(color: FlowPalette.accent.opacity(0.32), radius: 8, y: 3)
                }
                .buttonStyle(ScalePressButtonStyle())

                Button(tr(store.isZH, "Retry", "重试")) {
                    Task { await store.connect(to: store.selectedServerID) }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                if store.selectedProfile.isLocalManaged {
                    Button(tr(store.isZH, "Start Local aria2c", "启动本地 aria2c")) {
                        Task { await store.startLocalDaemon() }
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
                Button {
                    store.showAddDownloadSheet = true
                } label: {
                    Label(tr(store.isZH, "Add Download", "添加下载"), systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            LinearGradient(
                                colors: [FlowPalette.accentCyan.opacity(0.95), FlowPalette.accent],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                        )
                        .shadow(color: FlowPalette.accent.opacity(0.32), radius: 8, y: 3)
                }
                .buttonStyle(ScalePressButtonStyle())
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

    // MARK: - Context Menu

    @ViewBuilder
    private func taskContextMenu(for task: DownloadTask) -> some View {
        let targets = store.selectedTaskIDs.contains(task.gid) ? store.selectedTasks : [task]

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
        var matched = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in store.handleExternalURLs([url]) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in store.handleExternalURLs([url]) }
                    } else if let url = item as? URL {
                        Task { @MainActor in store.handleExternalURLs([url]) }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if let text = item as? String {
                        let urls = text.components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .compactMap { URL(string: $0) }
                        if !urls.isEmpty {
                            Task { @MainActor in store.handleExternalURLs(urls) }
                        }
                    }
                }
            }
        }
        return matched
    }
}

// MARK: - Crafted Download Card Row

private struct DownloadCardRow: View {
    let task: DownloadTask
    let density: ListDensity
    let isSelected: Bool
    let zh: Bool
    let canReveal: Bool
    let onSelect: (Bool) -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onRetry: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    private var tint: Color {
        FlowPalette.statusColor(task.status, isSeeder: task.isSeeder)
    }

    var body: some View {
        Group {
            if density == .compact {
                compactContent
            } else {
                comfortableContent
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, density == .comfortable ? 11 : 7)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: density == .comfortable ? 11 : 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: density == .comfortable ? 11 : 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelected ? 1.2 : 0.7)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            let cmdPressed = NSEvent.modifierFlags.contains(.command)
            onSelect(cmdPressed)
        }
        .onHover { hovering in
            withAnimation(FlowMotion.gentle) {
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
                // Single subtle status indicator dot (no noisy rainbow icon pack)
                PulseDot(
                    color: tint,
                    isPulsing: task.status == .active && task.downloadSpeed > 0,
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

                // Hover-revealed quiet monochrome controls
                if isHovered || isSelected {
                    hoverActionCluster
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                // Right-aligned live rate or quiet state text
                if task.status == .active {
                    Text(ByteFormatting.speed(task.downloadSpeed))
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(FlowPalette.accent)
                        .contentTransition(.numericText())
                } else {
                    Text(localizedStatus)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(task.status.isFailed ? FlowPalette.danger : .secondary)
                }
            }

            // Custom luminous progress track
            FlowProgressBar(
                progress: task.progress,
                tint: tint,
                isActive: task.status == .active,
                height: 4.5
            )

            // Secondary metadata row
            HStack(spacing: 8) {
                Text("\(ByteFormatting.bytes(task.completedLength)) / \(task.totalLength > 0 ? ByteFormatting.bytes(task.totalLength) : "—")")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.quaternary)

                Text(String(format: "%.0f%%", task.progress * 100))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())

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

            if isHovered || isSelected {
                hoverActionCluster
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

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

            Text(task.status == .active ? ByteFormatting.compactSpeed(task.downloadSpeed) : localizedStatus)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(task.status == .active ? FlowPalette.accent : .secondary)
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
        case .active: return tr(zh, "Active", "下载中")
        case .waiting: return tr(zh, "Waiting", "等待中")
        case .paused: return tr(zh, "Paused", "已暂停")
        case .complete: return tr(zh, "Completed", "已完成")
        case .error: return tr(zh, "Failed", "失败")
        case .removed: return tr(zh, "Removed", "已移除")
        }
    }
}

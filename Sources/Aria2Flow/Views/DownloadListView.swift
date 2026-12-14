import Aria2Core
import SwiftUI
import UniformTypeIdentifiers

struct DownloadListView: View {
    @Bindable var store: AppStore
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if case .error(let message) = store.connectionState, store.tasks.isEmpty {
                connectionErrorView(message: message)
            } else if store.filteredTasks.isEmpty {
                emptyStateView
            } else {
                List(selection: $store.selectedTaskIDs) {
                    ForEach(store.filteredTasks) { task in
                        DownloadRowView(
                            task: task,
                            density: store.density,
                            zh: store.isZH,
                            onPause: { Task { await store.pauseTasks([task]) } },
                            onResume: { Task { await store.resumeTasks([task]) } },
                            onRetry: { Task { await store.retryTask(task) } },
                            onReveal: { store.revealInFinder(task) },
                            canReveal: store.localURL(for: task) != nil
                        )
                        .tag(task.gid)
                        .contextMenu {
                            taskContextMenu(for: task)
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .onChange(of: store.selectedTaskIDs) { _, _ in
                    if let primary = store.primarySelectedTask {
                        Task { await store.refreshInspectorIfNeeded(for: primary, force: true) }
                    }
                }
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(Color.accentColor)
                            Text(tr(store.isZH, "Drop .torrent, .metalink, or URLs to add", "拖放 .torrent、.metalink 或链接以添加下载"))
                                .font(.headline)
                        }
                    }
                    .padding(12)
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func connectionErrorView(message: String) -> some View {
        ContentUnavailableView {
            Label(tr(store.isZH, "Unable to Connect to aria2", "无法连接到 aria2 服务器"), systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
                .frame(maxWidth: 420)
        } actions: {
            HStack(spacing: 10) {
                Button(tr(store.isZH, "Retry", "重试连接")) {
                    Task { await store.connect(to: store.selectedServerID) }
                }
                .buttonStyle(.borderedProminent)

                Button(tr(store.isZH, "Edit Server…", "编辑服务器…")) {
                    store.openEditServerEditor(store.selectedProfile)
                }
                .buttonStyle(.bordered)

                if store.selectedProfile.isLocalManaged {
                    Button(tr(store.isZH, "Start Local aria2c", "启动本地 aria2c")) {
                        Task { await store.startLocalDaemon() }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                store.searchQuery.isEmpty
                    ? tr(store.isZH, "No Downloads", "暂无下载任务")
                    : tr(store.isZH, "No Matching Downloads", "没有匹配的下载任务"),
                systemImage: store.searchQuery.isEmpty ? "arrow.down.circle" : "magnifyingglass"
            )
        } description: {
            Text(
                store.searchQuery.isEmpty
                    ? tr(store.isZH, "Click Add Download (⌘N) or drop a .torrent / URL anywhere here.", "点击「添加下载」(⌘N) 或直接拖放 .torrent / 链接到此处。")
                    : tr(store.isZH, "Try a different search keyword or filter.", "请尝试更换搜索关键词或筛选条件。")
            )
        } actions: {
            if store.searchQuery.isEmpty {
                Button(tr(store.isZH, "Add Download…", "添加下载…")) {
                    store.showAddDownloadSheet = true
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(tr(store.isZH, "Clear Search", "清除搜索")) {
                    store.searchQuery = ""
                }
                .buttonStyle(.bordered)
            }
        }
    }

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

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var matched = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in
                        store.handleExternalURLs([url])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in
                            store.handleExternalURLs([url])
                        }
                    } else if let url = item as? URL {
                        Task { @MainActor in
                            store.handleExternalURLs([url])
                        }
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
                            Task { @MainActor in
                                store.handleExternalURLs(urls)
                            }
                        }
                    }
                }
            }
        }
        return matched
    }
}

private struct DownloadRowView: View {
    let task: DownloadTask
    let density: ListDensity
    let zh: Bool
    let onPause: () -> Void
    let onResume: () -> Void
    let onRetry: () -> Void
    let onReveal: () -> Void
    let canReveal: Bool

    var body: some View {
        if density == .compact {
            compactRow
        } else {
            comfortableRow
        }
    }

    private var comfortableRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: statusIcon)
                    .foregroundStyle(statusColor)
                    .frame(width: 16)

                Text(task.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                if task.status == .active {
                    Text(ByteFormatting.speed(task.downloadSpeed))
                        .font(.callout.monospacedDigit().weight(.medium))
                        .foregroundStyle(.blue)
                    if task.uploadSpeed > 0 {
                        Text("↑ \(ByteFormatting.compactSpeed(task.uploadSpeed))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                } else {
                    statusBadge
                }

                inlineActionButton
            }

            HStack(spacing: 10) {
                ProgressView(value: task.progress)
                    .progressViewStyle(.linear)
                    .tint(progressTint)

                Text(String(format: "%.0f%%", task.progress * 100))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Text("\(ByteFormatting.bytes(task.completedLength)) / \(task.totalLength > 0 ? ByteFormatting.bytes(task.totalLength) : "—")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                if task.status == .active {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(tr(zh, "ETA", "剩余")) \(ByteFormatting.eta(task.etaSeconds))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    if task.connections > 0 {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(task.isBitTorrent
                             ? "\(task.connections) \(tr(zh, "peers", "节点"))"
                             : "\(task.connections) \(tr(zh, "conn", "连接"))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if task.isBitTorrent {
                    Text("BT")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.12), in: Capsule())
                }

                if let errMsg = task.errorMessage, task.status.isFailed {
                    Text(errMsg)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }

                Spacer()
            }
        }
        .padding(.vertical, 5)
    }

    private var compactRow: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .foregroundStyle(statusColor)
                .frame(width: 14)

            Text(task.displayName)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            ProgressView(value: task.progress)
                .progressViewStyle(.linear)
                .tint(progressTint)
                .frame(width: 90)

            Text(String(format: "%3.0f%%", task.progress * 100))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)

            Text(task.status == .active ? ByteFormatting.compactSpeed(task.downloadSpeed) : localizedStatus)
                .font(.caption.monospacedDigit())
                .foregroundStyle(task.status == .active ? .blue : .secondary)
                .frame(width: 72, alignment: .trailing)

            inlineActionButton
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var inlineActionButton: some View {
        switch task.status {
        case .active, .waiting:
            Button(action: onPause) {
                Image(systemName: "pause.fill")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help(tr(zh, "Pause", "暂停"))

        case .paused:
            Button(action: onResume) {
                Image(systemName: "play.fill")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help(tr(zh, "Resume", "继续"))

        case .error, .removed:
            if task.primaryURI != nil {
                Button(tr(zh, "Retry", "重试"), action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }

        case .complete:
            if canReveal {
                Button(action: onReveal) {
                    Image(systemName: "folder")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help(tr(zh, "Reveal in Finder", "在访达中显示"))
            }
        }
    }

    private var statusBadge: some View {
        Text(localizedStatus)
            .font(.caption2.weight(.medium))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(statusColor.opacity(0.12), in: Capsule())
    }

    private var localizedStatus: String {
        switch task.status {
        case .active: return tr(zh, "Active", "下载中")
        case .waiting: return tr(zh, "Waiting", "等待中")
        case .paused: return tr(zh, "Paused", "已暂停")
        case .complete: return tr(zh, "Completed", "已完成")
        case .error: return tr(zh, "Error", "失败")
        case .removed: return tr(zh, "Removed", "已移除")
        }
    }

    private var statusIcon: String {
        switch task.status {
        case .active: return task.isSeeder ? "arrow.up.circle.fill" : "arrow.down.circle.fill"
        case .waiting: return "clock.fill"
        case .paused: return "pause.circle.fill"
        case .complete: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .removed: return "trash.circle.fill"
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .active: return task.isSeeder ? .green : .blue
        case .waiting, .paused: return .orange
        case .complete: return .green
        case .error, .removed: return .red
        }
    }

    private var progressTint: Color {
        switch task.status {
        case .active: return task.isSeeder ? .green : .blue
        case .waiting, .paused: return .orange
        case .complete: return .green
        case .error, .removed: return .red
        }
    }
}

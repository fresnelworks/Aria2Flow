import Aria2Core
import SwiftUI
import UniformTypeIdentifiers

struct MinimalView: View {
    @Bindable var store: AppStore
    @State private var urlInput: String = ""
    @State private var isSubmitting: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var isDropTargeted: Bool = false

    private var activeDownloads: [DownloadTask] {
        store.tasks.filter { $0.status == .active || $0.status == .waiting || $0.status == .paused }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        createDownloadComposer

                        if case .error(let message) = store.connectionState, activeDownloads.isEmpty {
                            disconnectedCard(message: message)
                        } else if activeDownloads.isEmpty {
                            idleCard
                        } else {
                            activeSection
                        }
                    }
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                    .padding(.bottom, 36)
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
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(FlowMotion.snappy, value: store.bannerMessage)
        .overlay {
            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FlowPalette.accent, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(FlowPalette.accent)
                        Text(tr(store.isZH, "Drop link or .torrent to start downloading", "拖放链接或 .torrent 立即开始下载"))
                            .font(.callout.weight(.medium))
                    }
                }
                .padding(16)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(FlowMotion.snappy, value: isDropTargeted)
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "torrent") ?? .data,
                UTType(filenameExtension: "metalink") ?? .data,
                UTType(filenameExtension: "meta4") ?? .data,
            ],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                Task {
                    _ = await store.addDownloads(uris: [], torrentFiles: urls, options: [:])
                }
            }
        }
    }

    // MARK: - Create New Download Composer

    private var createDownloadComposer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.tertiary)

                TextField(
                    tr(store.isZH, "Paste URL or magnet link to download…", "粘贴下载链接或磁力链…"),
                    text: $urlInput
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .onSubmit(submitURL)

                QuietIconButton(
                    systemImage: "paperclip",
                    helpText: tr(store.isZH, "Attach .torrent / .metalink", "选择 .torrent / .metalink")
                ) {
                    showFileImporter = true
                }

                QuietIconButton(
                    systemImage: "slider.horizontal.3",
                    helpText: tr(store.isZH, "More download options (⌘N)", "更多下载选项 (⌘N)")
                ) {
                    if !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        store.pendingDroppedURIs = [urlInput]
                    }
                    store.showAddDownloadSheet = true
                }

                Button(action: submitURL) {
                    Group {
                        if isSubmitting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tr(store.isZH, "Download", "下载"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(
                        canSubmit ? FlowPalette.accent : Color.secondary.opacity(0.28),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
                .disabled(!canSubmit || isSubmitting)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(FlowPalette.hairline, lineWidth: 0.85)
            )
        }
    }

    private var canSubmit: Bool {
        !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitURL() {
        let raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isSubmitting = true
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        Task {
            let ok = await store.addDownloads(uris: lines, torrentFiles: [], options: [:])
            isSubmitting = false
            if ok {
                withAnimation(FlowMotion.snappy) {
                    urlInput = ""
                }
            }
        }
    }

    // MARK: - Active Downloads

    private var activeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr(store.isZH, "ACTIVE DOWNLOADS", "当前下载"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)

                Text("\(activeDownloads.count)")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .contentTransition(.numericText())

                Spacer()

                if store.globalStat.downloadSpeed > 0 {
                    Text("↓ \(ByteFormatting.speed(store.globalStat.downloadSpeed))")
                        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(FlowPalette.accent)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 2)

            LazyVStack(spacing: 8) {
                ForEach(activeDownloads) { task in
                    MinimalActiveRow(
                        task: task,
                        zh: store.isZH,
                        onPause: { Task { await store.pauseTasks([task]) } },
                        onResume: { Task { await store.resumeTasks([task]) } },
                        onRemove: { Task { await store.removeTasks([task]) } }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .animation(FlowMotion.snappy, value: activeDownloads.map(\.gid))
        }
    }

    private var idleCard: some View {
        HStack(spacing: 12) {
            PulseDot(color: FlowPalette.success, isPulsing: false, size: 6.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(store.isZH, "No active downloads", "当前没有正在进行的下载"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(tr(store.isZH, "Paste a link above or drop a .torrent file anywhere in this window.", "在上方粘贴链接，或直接拖放 .torrent 文件到窗口中。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(16)
        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
        )
    }

    private func disconnectedCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(FlowPalette.danger)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(store.isZH, "Server Not Connected", "服务器未连接"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Button {
                    store.openNewServerEditor()
                } label: {
                    Text(tr(store.isZH, "Add HTTPS Server", "添加 HTTPS 服务器"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(ScalePressButtonStyle())

                Button(tr(store.isZH, "Edit Server", "编辑服务器")) {
                    store.openEditServerEditor(store.selectedProfile)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button(tr(store.isZH, "Retry", "重试")) {
                    Task { await store.connect(to: store.selectedServerID) }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                if store.selectedProfile.isLocalManaged {
                    Button(tr(store.isZH, "Start Local aria2c", "启动本地 aria2c")) {
                        Task { await store.startLocalDaemon() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }
        }
        .padding(16)
        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
        )
    }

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

private struct MinimalActiveRow: View {
    let task: DownloadTask
    let zh: Bool
    let onPause: () -> Void
    let onResume: () -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    private var tint: Color {
        FlowPalette.statusColor(task.status, isSeeder: task.isSeeder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PulseDot(color: tint, isPulsing: task.status == .active && task.downloadSpeed > 0, size: 6.5)

                Text(task.displayName)
                    .font(.system(size: 13.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                if isHovered {
                    HStack(spacing: 2) {
                        if task.status == .paused {
                            QuietIconButton(systemImage: "play.fill", helpText: tr(zh, "Resume", "继续"), action: onResume)
                        } else {
                            QuietIconButton(systemImage: "pause.fill", helpText: tr(zh, "Pause", "暂停"), action: onPause)
                        }
                        QuietIconButton(systemImage: "xmark", helpText: tr(zh, "Remove", "移除"), roleColor: FlowPalette.danger, action: onRemove)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                Text(task.status == .active
                     ? ByteFormatting.speed(task.downloadSpeed)
                     : (task.status == .paused ? tr(zh, "Paused", "已暂停") : tr(zh, "Waiting", "等待中")))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(task.status == .active ? FlowPalette.accent : .secondary)
                    .contentTransition(.numericText())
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
                    .contentTransition(.numericText())

                if let eta = task.etaSeconds, task.status == .active {
                    Text("·")
                        .foregroundStyle(.quaternary)
                    Text(ByteFormatting.eta(eta))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(isHovered ? FlowPalette.hoverFill : FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isHovered ? Color.primary.opacity(0.12) : FlowPalette.hairline, lineWidth: 0.75)
        )
        .onHover { hovering in
            withAnimation(FlowMotion.gentle) {
                isHovered = hovering
            }
        }
    }
}

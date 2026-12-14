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
            VStack(spacing: 12) {
                // Compact Create Download bar
                createBar

                // Active transfers or Downie-style compact drop zone
                if activeDownloads.isEmpty {
                    dropZoneCard
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(activeDownloads) { task in
                                CompactActiveRow(
                                    task: task,
                                    zh: store.isZH,
                                    onPause: { Task { await store.pauseTasks([task]) } },
                                    onResume: { Task { await store.resumeTasks([task]) } },
                                    onRemove: { Task { await store.removeTasks([task]) } }
                                )
                                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            }
                        }
                        .animation(FlowMotion.snappy, value: activeDownloads.map(\.gid))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Compact single-line footer (connection status / live speed / quick fix if disconnected)
                compactFooter
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 12)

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
                .padding(.bottom, 36)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(FlowMotion.snappy, value: store.bannerMessage)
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

    // MARK: - Compact Create Bar

    private var createBar: some View {
        HStack(spacing: 6) {
            TextField(
                tr(store.isZH, "Paste URL or magnet…", "粘贴链接或磁力链…"),
                text: $urlInput
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .onSubmit(submitURL)

            QuietIconButton(
                systemImage: "paperclip",
                helpText: tr(store.isZH, "Attach .torrent / .metalink", "选择 .torrent / .metalink")
            ) {
                showFileImporter = true
            }

            Button(action: submitURL) {
                Group {
                    if isSubmitting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 26, height: 24)
                .background(
                    canSubmit ? FlowPalette.accent : Color.secondary.opacity(0.25),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(ScalePressButtonStyle())
            .disabled(!canSubmit || isSubmitting)
            .help(tr(store.isZH, "Start Download", "开始下载"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(FlowPalette.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Downie-Style Compact Drop Zone

    private var dropZoneCard: some View {
        VStack(spacing: 10) {
            Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "arrow.down.circle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(isDropTargeted ? FlowPalette.accent : Color.secondary.opacity(0.5))
                .scaleEffect(isDropTargeted ? 1.12 : 1.0)
                .animation(FlowMotion.snappy, value: isDropTargeted)

            VStack(spacing: 3) {
                Text(
                    isDropTargeted
                        ? tr(store.isZH, "Release to Download", "松开以开始下载")
                        : tr(store.isZH, "Drop links or .torrent here", "拖放链接或 .torrent 到此处")
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isDropTargeted ? .primary : .secondary)

                Text(tr(store.isZH, "or paste a URL above · ⌘N for options", "或在上方粘贴链接 · ⌘N 打开更多选项"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            isDropTargeted ? FlowPalette.accent.opacity(0.08) : FlowPalette.subtleFill.opacity(0.6),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? FlowPalette.accent : Color.primary.opacity(0.11),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 1, dash: [5, 4])
                )
        )
        .onTapGesture {
            showFileImporter = true
        }
    }

    // MARK: - Single-Line Footer

    private var compactFooter: some View {
        HStack(spacing: 8) {
            PulseDot(
                color: footerDotColor,
                isPulsing: store.globalStat.downloadSpeed > 0 && footerDotColor == FlowPalette.success,
                size: 6
            )

            if case .error = store.connectionState {
                Text(tr(store.isZH, "Offline", "未连接"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button(tr(store.isZH, "Add HTTPS Server", "添加 HTTPS 服务器")) {
                    store.openNewServerEditor()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)

                Button(tr(store.isZH, "Retry", "重试")) {
                    Task { await store.connect(to: store.selectedServerID) }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            } else {
                Text(connectedFooterText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if store.globalStat.downloadSpeed > 0 {
                    Text("↓ \(ByteFormatting.speed(store.globalStat.downloadSpeed))")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(FlowPalette.accent)
                        .contentTransition(.numericText())
                } else {
                    Text(tr(store.isZH, "Idle", "空闲"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var footerDotColor: Color {
        switch store.connectionState {
        case .connected: return FlowPalette.success
        case .connecting: return FlowPalette.warning
        case .error: return FlowPalette.danger
        case .disconnected: return .secondary
        }
    }

    private var connectedFooterText: String {
        switch store.connectionState {
        case .connected(let transport, _):
            return "\(store.selectedProfile.name) · \(transport.rawValue)"
        case .connecting:
            return "\(store.selectedProfile.name) · \(tr(store.isZH, "Connecting…", "连接中…"))"
        default:
            return store.selectedProfile.name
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

/// Transmission/Safari-inspired ultra-compact active transfer row.
private struct CompactActiveRow: View {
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
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Text(task.displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                if isHovered {
                    HStack(spacing: 1) {
                        if task.status == .paused {
                            QuietIconButton(systemImage: "play.fill", helpText: tr(zh, "Resume", "继续"), action: onResume)
                        } else {
                            QuietIconButton(systemImage: "pause.fill", helpText: tr(zh, "Pause", "暂停"), action: onPause)
                        }
                        QuietIconButton(systemImage: "xmark", helpText: tr(zh, "Remove", "移除"), roleColor: FlowPalette.danger, action: onRemove)
                    }
                    .transition(.opacity)
                } else {
                    Text(task.status == .active
                         ? ByteFormatting.compactSpeed(task.downloadSpeed)
                         : (task.status == .paused ? tr(zh, "Paused", "已暂停") : tr(zh, "Waiting", "等待中")))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(task.status == .active ? FlowPalette.accent : .secondary)
                        .contentTransition(.numericText())
                }
            }

            FlowProgressBar(
                progress: task.progress,
                tint: tint,
                isActive: task.status == .active,
                height: 3.5
            )

            HStack(spacing: 6) {
                Text("\(ByteFormatting.bytes(task.completedLength)) / \(task.totalLength > 0 ? ByteFormatting.bytes(task.totalLength) : "—")")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                Text(String(format: "%.0f%%", task.progress * 100))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())

                if let eta = task.etaSeconds, task.status == .active {
                    Text("· \(ByteFormatting.eta(eta))")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(isHovered ? FlowPalette.hoverFill : FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isHovered ? Color.primary.opacity(0.12) : FlowPalette.hairline, lineWidth: 0.7)
        )
        .onHover { hovering in
            withAnimation(FlowMotion.gentle) {
                isHovered = hovering
            }
        }
    }
}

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
            VStack(spacing: 10) {
                // Integrated 32pt titlebar row aligned right beside macOS traffic lights
                integratedHeader

                // Compact URL / magnet input bar
                createBar

                // Active transfers or sleek Downie-style drop zone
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

                // Crisp single-line status footer
                compactFooter
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(alignment: .top) {
                WindowTitlebarDoubleClickArea()
                    .frame(height: 36)
            }
            .ignoresSafeArea(.container, edges: .top)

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
                .padding(.bottom, 32)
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

    // MARK: - Integrated Slim Header (Traffic Lights | Server Pill ... Full Mode Toggle)

    private var integratedHeader: some View {
        HStack(spacing: 6) {
            // Clearance for macOS traffic lights
            Spacer()
                .frame(width: 64)

            Menu {
                ForEach(store.profiles) { profile in
                    Button {
                        store.selectServer(profile.id)
                    } label: {
                        let speed = store.globalStat(for: profile.id).downloadSpeed
                        let suffix = speed > 0 ? " (\(ByteFormatting.compactSpeed(speed)))" : ""
                        if profile.id == store.selectedServerID {
                            Label("\(profile.name)\(suffix)", systemImage: "checkmark")
                        } else {
                            Text("\(profile.name)\(suffix)")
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
                HStack(spacing: 4) {
                    Text(store.selectedProfile.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(FlowPalette.subtleFill, in: Capsule())
                .overlay(Capsule().strokeBorder(FlowPalette.hairline, lineWidth: 0.6))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .tint(.secondary)
            .fixedSize()

            Spacer(minLength: 8)

            QuietIconButton(
                systemImage: "rectangle.split.3x1",
                helpText: tr(store.isZH, "Full Review Mode (⌘\\)", "切换完整视图 (⌘\\)")
            ) {
                withAnimation(FlowMotion.smooth) {
                    store.viewMode = .full
                }
            }
        }
        .frame(height: 24)
    }

    // MARK: - Compact Create Bar

    private var createBar: some View {
        HStack(spacing: 5) {
            TextField(
                tr(store.isZH, "Paste URL or magnet…", "粘贴链接或磁力链…"),
                text: $urlInput
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .disabled(isSubmitting)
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
                            .font(.system(size: 11, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 24, height: 22)
                .background(
                    canSubmit ? FlowPalette.accent : Color.secondary.opacity(0.24),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(ScalePressButtonStyle())
            .disabled(!canSubmit || isSubmitting)
            .help(tr(store.isZH, "Start Download", "开始下载"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
        )
    }

    // MARK: - Downie-Style Compact Drop Zone

    private var dropZoneCard: some View {
        VStack(spacing: 7) {
            Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "arrow.down.circle")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(isDropTargeted ? FlowPalette.accent : Color.secondary.opacity(0.45))
                .scaleEffect(isDropTargeted ? 1.12 : 1.0)
                .animation(FlowMotion.snappy, value: isDropTargeted)

            VStack(spacing: 2) {
                Text(
                    isDropTargeted
                        ? tr(store.isZH, "Release to Download", "松开以开始下载")
                        : tr(store.isZH, "Drop links or .torrent here", "拖放链接或 .torrent 到此处")
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDropTargeted ? .primary : .secondary)

                Text(tr(store.isZH, "or click to browse · ⌘N for options", "或点击选择文件 · ⌘N 更多选项"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            isDropTargeted ? FlowPalette.accent.opacity(0.08) : FlowPalette.subtleFill.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? FlowPalette.accent : Color.primary.opacity(0.10),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 1, dash: [5, 4])
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            showFileImporter = true
        }
    }

    // MARK: - Single-Line Footer

    private var compactFooter: some View {
        HStack(spacing: 6) {
            PulseDot(
                color: footerDotColor,
                isPulsing: store.globalStat.downloadSpeed > 0 && footerDotColor == FlowPalette.success,
                size: 5.5
            )

            if case .error(let message) = store.connectionState {
                let isLocalStopped = store.selectedProfile.isLocalManaged
                    && !(store.localDaemonStatus?.isRunning ?? false)
                    && store.localDaemonStatus?.binaryPath != nil

                if isLocalStopped {
                    Text(tr(store.isZH, "Local engine stopped", "本地引擎未启动"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Button {
                        Task { await store.startLocalDaemon() }
                    } label: {
                        Text(tr(store.isZH, "Start Engine", "启动引擎"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button(tr(store.isZH, "Add Server", "添加服务器")) {
                        store.openNewServerEditor()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Text(message)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(FlowPalette.danger)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(message)

                    Spacer(minLength: 6)

                    Button {
                        Task { await store.connect(to: store.selectedServerID) }
                    } label: {
                        Text(tr(store.isZH, "Retry", "重试"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(FlowPalette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button(tr(store.isZH, "Edit Server", "编辑服务器")) {
                        store.openEditServerEditor(store.selectedProfile)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                Text(connectedFooterText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if store.globalStat.downloadSpeed > 0 {
                    Text("↓ \(ByteFormatting.speed(store.globalStat.downloadSpeed))")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(FlowPalette.accent)
                } else {
                    Text(tr(store.isZH, "Idle", "空闲"))
                        .font(.system(size: 10.5))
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
        case .error:
            if store.selectedProfile.isLocalManaged && !(store.localDaemonStatus?.isRunning ?? false) {
                return .secondary.opacity(0.45)
            }
            return FlowPalette.danger
        case .disconnected: return .secondary
        }
    }

    private var connectedFooterText: String {
        switch store.connectionState {
        case .connected(let transport, _):
            return "\(transport.rawValue) · \(tr(store.isZH, "Connected", "已连接"))"
        case .connecting:
            return tr(store.isZH, "Connecting…", "连接中…")
        default:
            return store.selectedProfile.name
        }
    }

    private var canSubmit: Bool {
        !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitURL() {
        guard !isSubmitting else { return }
        let raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isSubmitting = true
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        Task {
            let result = await store.addDownloads(uris: lines, torrentFiles: [], options: [:])
            isSubmitting = false
            let acceptedCount = max(0, lines.count - result.remainingURIs.count)
            guard acceptedCount > 0 else { return }
            var toDrop: [String: Int] = [:]
            for uri in lines.prefix(acceptedCount) {
                toDrop[uri, default: 0] += 1
            }
            let currentLines = urlInput
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { line in
                    guard !line.isEmpty else { return false }
                    if let c = toDrop[line], c > 0 {
                        toDrop[line] = c - 1
                        return false
                    }
                    return true
                }
            withAnimation(FlowMotion.snappy) {
                urlInput = currentLines.joined(separator: "\n")
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        DropPayloadLoader.load(providers: providers) { urls in
            store.handleExternalURLs(urls)
        }
    }
}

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
            HStack(spacing: 6) {
                Text(task.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                // Fixed-width trailing slot prevents filename from shifting on hover
                ZStack(alignment: .trailing) {
                    Text(task.isFetchingMetadata
                         ? tr(zh, "Metadata…", "获取元数据…")
                         : (task.status == .active
                            ? (task.isSeeder
                               ? (task.uploadSpeed > 0 ? "↑ \(ByteFormatting.compactSpeed(task.uploadSpeed))" : tr(zh, "Seeding", "做种中"))
                               : ByteFormatting.compactSpeed(task.downloadSpeed))
                            : (task.status == .paused ? tr(zh, "Paused", "已暂停") : tr(zh, "Waiting", "等待中"))))
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(task.status == .active ? (task.isSeeder ? FlowPalette.success : FlowPalette.accent) : .secondary)
                        .opacity(isHovered ? 0 : 1)

                    HStack(spacing: 1) {
                        if task.status == .paused {
                            QuietIconButton(systemImage: "play.fill", helpText: tr(zh, "Resume", "继续"), action: onResume)
                        } else {
                            QuietIconButton(systemImage: "pause.fill", helpText: tr(zh, "Pause", "暂停"), action: onPause)
                        }
                        QuietIconButton(systemImage: "xmark", helpText: tr(zh, "Remove", "移除"), roleColor: FlowPalette.danger, action: onRemove)
                    }
                    .opacity(isHovered ? 1 : 0)
                    .allowsHitTesting(isHovered)
                }
                .frame(width: 66, height: 24, alignment: .trailing)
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

                if let eta = task.etaSeconds, task.status == .active {
                    Text("· \(ByteFormatting.eta(eta))")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isHovered ? FlowPalette.hoverFill : FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isHovered ? Color.primary.opacity(0.12) : FlowPalette.hairline, lineWidth: 0.7)
        )
        .onHover { hovering in
            withAnimation(FlowMotion.gentle) {
                isHovered = hovering
            }
        }
    }
}

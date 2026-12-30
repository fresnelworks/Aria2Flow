import Aria2Core
import Charts
import SwiftUI

enum InspectorTab: String, CaseIterable, Identifiable {
    case overview
    case files
    case peers
    case options

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .overview: return tr(zh, "Overview", "概览")
        case .files: return tr(zh, "Files", "文件")
        case .peers: return tr(zh, "Peers", "节点")
        case .options: return tr(zh, "Options", "选项")
        }
    }
}

struct InspectorView: View {
    @Bindable var store: AppStore
    @State private var activeTab: InspectorTab = .overview
    @State private var selectedFileIndices: Set<Int> = []
    @State private var fileSelectionDirty: Bool = false
    @State private var fileSelectionRevision: Int = 0
    @State private var editingOptionKey: String?
    @State private var editingOptionValue: String = ""
    @State private var customOptionKey: String = ""
    @State private var customOptionValue: String = ""
    @State private var newMirrorURI: String = ""
    @State private var folderExpansionState: [String: Bool] = [:]

    var body: some View {
        Group {
            if let task = store.primarySelectedTask {
                VStack(spacing: 0) {
                    SlidingPillControl(
                        items: visibleTabs(for: task),
                        selection: $activeTab,
                        title: { $0.title(zh: store.isZH) }
                    )
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)

                    Divider().opacity(0.5)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch activeTab {
                            case .overview:
                                overviewSection(task)
                            case .files:
                                filesSection(task)
                            case .peers:
                                peersSection(task)
                            case .options:
                                optionsSection(task)
                            }
                        }
                        .padding(12)
                        .animation(FlowMotion.snappy, value: activeTab)
                    }
                }
                .onChange(of: task.gid) { _, _ in
                    editingOptionKey = nil
                    editingOptionValue = ""
                    newMirrorURI = ""
                    folderExpansionState = [:]
                    fileSelectionRevision += 1
                    syncFileSelection(for: task)
                    if !task.isBitTorrent && activeTab == .peers {
                        activeTab = .overview
                    }
                }
                .onChange(of: store.inspectedFiles) { _, _ in
                    if !fileSelectionDirty {
                        syncFileSelection(for: task)
                    }
                }
                .onAppear {
                    syncFileSelection(for: task)
                    Task { await store.refreshInspectorIfNeeded(for: task, force: true) }
                }
            } else if store.selectedTasks.count > 1 {
                let selected = store.selectedTasks
                let totalBytes = selected.reduce(Int64(0)) { $0 + $1.totalLength }
                let completedBytes = selected.reduce(Int64(0)) { $0 + $1.completedLength }
                let combinedDown = selected.reduce(Int64(0)) { $0 + $1.downloadSpeed }
                let canPause = selected.contains { $0.status == .active || $0.status == .waiting }
                let canResume = selected.contains { $0.status == .paused }

                VStack(spacing: 14) {
                    Image(systemName: "checklist")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(FlowPalette.accent)

                    VStack(spacing: 4) {
                        Text(tr(store.isZH, "\(selected.count) Downloads Selected", "已选择 \(selected.count) 个下载任务"))
                            .font(.callout.weight(.semibold))
                        Text("\(ByteFormatting.bytes(completedBytes)) / \(ByteFormatting.bytes(totalBytes))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if combinedDown > 0 {
                            Text("↓ \(ByteFormatting.speed(combinedDown))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(FlowPalette.accent)
                        }
                    }

                    VStack(spacing: 8) {
                        if canPause {
                            Button {
                                Task { await store.pauseTasks(selected) }
                            } label: {
                                Label(tr(store.isZH, "Pause Selected", "暂停所选"), systemImage: "pause.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        if canResume {
                            Button {
                                Task { await store.resumeTasks(selected) }
                            } label: {
                                Label(tr(store.isZH, "Resume Selected", "继续所选"), systemImage: "play.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        Button(role: .destructive) {
                            Task { await store.removeTasks(selected, force: false) }
                        } label: {
                            Label(tr(store.isZH, "Remove Selected", "移除所选"), systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: 180)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(tr(store.isZH, "No Selection", "未选择任务"))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(tr(store.isZH, "Select a download to inspect live throughput, pieces, and files.", "选择一个下载任务以查看实时速度、分片与文件详情。"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 210)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
        }
        .frame(minWidth: 280, idealWidth: 310, maxWidth: 380)
    }

    private func visibleTabs(for task: DownloadTask) -> [InspectorTab] {
        task.isBitTorrent ? InspectorTab.allCases : [.overview, .files, .options]
    }

    private func syncFileSelection(for task: DownloadTask) {
        let source = (store.inspectedTaskGID == task.gid && !store.inspectedFiles.isEmpty)
            ? store.inspectedFiles
            : task.files
        selectedFileIndices = Set(source.filter(\.selected).map(\.index))
        fileSelectionDirty = false
    }

    // MARK: - Overview

    @ViewBuilder
    private func overviewSection(_ task: DownloadTask) -> some View {
        // Title + Progress Card
        FlowCard {
            Text(task.displayName)
                .font(.system(size: 13.5, weight: .semibold))
                .textSelection(.enabled)

            HStack {
                Text("GID \(task.gid)")
                    .font(.system(size: 10.5).monospaced())
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                Spacer()
                Text(String(format: "%.1f%%", task.progress * 100))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            FlowProgressBar(
                progress: task.progress,
                tint: FlowPalette.statusColor(task.status, isSeeder: task.isSeeder),
                isActive: task.status == .active,
                height: 5
            )
        }

        // Throughput Sparkline Card
        let samples = store.taskSpeedHistory[task.gid] ?? []
        FlowCard {
            HStack {
                Text(tr(store.isZH, "THROUGHPUT", "实时速率"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(ByteFormatting.speed(task.downloadSpeed))
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(FlowPalette.accent)
            }

            if samples.count >= 2 {
                Chart(samples) { sample in
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Speed", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [FlowPalette.accent.opacity(0.28), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Speed", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(FlowPalette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.75))
                    .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: true))
                .frame(height: 62)
            } else {
                Text(tr(store.isZH, "Waiting for live transfer data…", "等待实时速率采样…"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(height: 36, alignment: .center)
                    .frame(maxWidth: .infinity)
            }
        }

        // Piece Map Card
        if !task.bitfield.isEmpty {
            let buckets = ByteFormatting.bitfieldBuckets(task.bitfield, totalPieces: task.numPieces, bucketCount: 96)
            FlowCard {
                HStack {
                    Text(tr(store.isZH, "PIECES", "分片分布"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text("\(task.numPieces) × \(ByteFormatting.bytes(task.pieceLength))")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                PieceBitfieldCanvas(buckets: buckets)
                    .frame(height: 30)
            }
        }

        // Metadata Card
        FlowCard {
            Text(tr(store.isZH, "DETAILS", "详细信息"))
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.tertiary)

            metadataRow(tr(store.isZH, "Size", "大小"), "\(ByteFormatting.bytes(task.completedLength)) / \(ByteFormatting.bytes(task.totalLength))")
            if task.status == .active {
                metadataRow(tr(store.isZH, "ETA", "剩余时间"), ByteFormatting.eta(task.etaSeconds))
                metadataRow(tr(store.isZH, "Connections", "连接数"), "\(task.connections)")
            }
            if task.isBitTorrent {
                metadataRow(tr(store.isZH, "Uploaded", "已上传"), ByteFormatting.bytes(task.uploadLength))
                if let ratio = task.shareRatio {
                    metadataRow(tr(store.isZH, "Share Ratio", "分享率"), String(format: "%.2f", ratio))
                }
                metadataRow(tr(store.isZH, "Seeders", "做种数"), "\(task.numSeeders)")
            }
            if !task.dir.isEmpty {
                metadataRow(tr(store.isZH, "Server Dir", "服务器目录"), task.dir)
            }
            if let local = store.localURL(for: task) {
                metadataRow(tr(store.isZH, "Local Path", "本地路径"), local.path)
            }
        }

        if task.errorCode != nil || task.errorMessage != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let errCode = task.errorCode {
                    Text(tr(store.isZH, "Error \(errCode)", "错误 \(errCode)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FlowPalette.danger)
                }
                if let errMsg = task.errorMessage {
                    Text(errMsg)
                        .font(.caption)
                        .foregroundStyle(FlowPalette.danger.opacity(0.9))
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FlowPalette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(FlowPalette.danger.opacity(0.22), lineWidth: 0.75)
            )
        }

        // Actions
        HStack(spacing: 8) {
            if store.localURL(for: task) != nil {
                Button {
                    store.revealInFinder(task)
                } label: {
                    Label(tr(store.isZH, "Finder", "访达"), systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Button {
                store.copyPrimaryURI(task)
            } label: {
                Label(tr(store.isZH, "Copy URL", "复制链接"), systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Files

    @ViewBuilder
    private func filesSection(_ task: DownloadTask) -> some View {
        let files = (store.inspectedTaskGID == task.gid && !store.inspectedFiles.isEmpty)
            ? store.inspectedFiles
            : task.files
        let tree = FileTreeBuilder.build(files: files, baseDir: task.dir)
        let useTree = FileTreeBuilder.hasNestedFolders(tree)

        if files.isEmpty {
            FlowCard {
                Text(tr(store.isZH, "No files reported yet.", "暂无文件信息。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            if files.count > 1 && !task.status.isStopped {
                HStack(spacing: 8) {
                    Text(tr(store.isZH, "\(selectedFileIndices.count) of \(files.count) selected", "已选 \(selectedFileIndices.count) / \(files.count) 个文件"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr(store.isZH, "All", "全选")) {
                        selectedFileIndices = Set(files.map(\.index))
                        fileSelectionRevision += 1
                        fileSelectionDirty = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(FlowPalette.accent)

                    Button(tr(store.isZH, "None", "全不选")) {
                        selectedFileIndices.removeAll()
                        fileSelectionRevision += 1
                        fileSelectionDirty = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }

            if fileSelectionDirty {
                HStack {
                    Text(tr(store.isZH, "Unsaved file selection", "文件选择尚未应用"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FlowPalette.warning)
                    Spacer()
                    Button(tr(store.isZH, "Apply", "应用")) {
                        let submittedGID = task.gid
                        let submittedRev = fileSelectionRevision
                        let indices = Array(selectedFileIndices)
                        Task {
                            let ok = await store.applyFileSelection(gid: submittedGID, selectedIndices: indices)
                            if ok,
                               store.primarySelectedTask?.gid == submittedGID,
                               fileSelectionRevision == submittedRev {
                                fileSelectionDirty = false
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(selectedFileIndices.isEmpty)
                }
                .padding(.horizontal, 4)
            }

            FlowCard(padding: 10) {
                if useTree {
                    ForEach(tree) { node in
                        fileTreeNodeView(node, task: task, depth: 0)
                        if node.id != tree.last?.id {
                            Divider().opacity(0.35)
                        }
                    }
                } else {
                    ForEach(files) { file in
                        singleFileRow(file, task: task)
                        if file.id != files.last?.id {
                            Divider().opacity(0.4)
                        }
                    }
                }
            }

            // Live Mirror / URI editor for non-BitTorrent tasks
            if !task.isBitTorrent, let primaryFile = files.first {
                FlowCard(padding: 10) {
                    Text("\(tr(store.isZH, "MIRRORS / URIS", "镜像链接")) (\(primaryFile.uris.count))")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.tertiary)

                    if !primaryFile.uris.isEmpty {
                        ForEach(Array(primaryFile.uris.enumerated()), id: \.offset) { _, uri in
                            HStack(spacing: 6) {
                                Text(uri.uri)
                                    .font(.system(size: 10.5).monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                Spacer(minLength: 4)
                                if !task.status.isStopped && primaryFile.uris.count > 1 {
                                    Button {
                                        Task {
                                            await store.removeMirrorURI(uri.uri, gid: task.gid, fileIndex: primaryFile.index)
                                        }
                                    } label: {
                                        Image(systemName: "minus.circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr(store.isZH, "Remove URL", "移除此链接"))
                                }
                            }
                        }
                    }

                    if !task.status.isStopped {
                        HStack(spacing: 6) {
                            TextField(tr(store.isZH, "Add mirror URL…", "添加镜像 URL…"), text: $newMirrorURI)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospaced())
                                .onSubmit { submitMirrorURI(task: task, fileIndex: primaryFile.index) }

                            Button(tr(store.isZH, "Add", "添加")) {
                                submitMirrorURI(task: task, fileIndex: primaryFile.index)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(newMirrorURI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func submitMirrorURI(task: DownloadTask, fileIndex: Int) {
        let candidate = newMirrorURI
        Task {
            if await store.addMirrorURI(candidate, gid: task.gid, fileIndex: fileIndex) {
                newMirrorURI = ""
            }
        }
    }

    @ViewBuilder
    private func singleFileRow(_ file: DownloadFile, task: DownloadTask) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Toggle("", isOn: Binding(
                get: { selectedFileIndices.contains(file.index) },
                set: { checked in
                    if checked { selectedFileIndices.insert(file.index) }
                    else { selectedFileIndices.remove(file.index) }
                    fileSelectionRevision += 1
                    fileSelectionDirty = true
                }
            ))
            .labelsHidden()
            .disabled(task.status.isStopped)

            VStack(alignment: .leading, spacing: 4) {
                Text(file.fileName)
                    .font(.system(size: 12))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    FlowProgressBar(
                        progress: file.progress,
                        tint: FlowPalette.accent,
                        isActive: false,
                        height: 3.5
                    )
                    Text(ByteFormatting.bytes(file.length))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func fileTreeNodeView(_ node: FileTreeNode, task: DownloadTask, depth: Int) -> AnyView {
        if let file = node.file {
            return AnyView(
                singleFileRow(file, task: task)
                    .padding(.leading, CGFloat(depth) * 14)
                    .padding(.vertical, 2)
            )
        }

        let leafIndices = node.leafFileIndices
        let allSelected = !leafIndices.isEmpty && leafIndices.allSatisfy { selectedFileIndices.contains($0) }
        let isExpanded = Binding<Bool>(
            get: { folderExpansionState[node.id] ?? (depth == 0) },
            set: { open in
                folderExpansionState[node.id] = open
            }
        )

        return AnyView(
            DisclosureGroup(isExpanded: isExpanded) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(node.children) { child in
                        fileTreeNodeView(child, task: task, depth: depth + 1)
                    }
                }
                .padding(.top, 4)
            } label: {
                HStack(spacing: 6) {
                    Toggle("", isOn: Binding(
                        get: { allSelected },
                        set: { checked in
                            for idx in leafIndices {
                                if checked { selectedFileIndices.insert(idx) }
                                else { selectedFileIndices.remove(idx) }
                            }
                            fileSelectionRevision += 1
                            fileSelectionDirty = true
                        }
                    ))
                    .labelsHidden()
                    .disabled(task.status.isStopped)

                    Image(systemName: "folder")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    Text(node.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Text(ByteFormatting.bytes(node.totalLength))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(depth) * 14)
        )
    }

    // MARK: - Peers & Trackers

    @ViewBuilder
    private func peersSection(_ task: DownloadTask) -> some View {
        FlowCard {
            Text("\(tr(store.isZH, "PEERS", "活动节点")) (\(store.inspectedPeers.count))")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.tertiary)

            if store.inspectedPeers.isEmpty {
                if store.isLoadingInspector {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(tr(store.isZH, "Loading peers…", "正在加载节点…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(tr(store.isZH, "No connected peers.", "当前无活动节点。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(store.inspectedPeers) { peer in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(peer.ip):\(peer.port)")
                                .font(.system(size: 11.5).monospaced())
                            if peer.seeder {
                                Text(tr(store.isZH, "Seeder", "做种者"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("↓ \(ByteFormatting.compactSpeed(peer.downloadSpeed))")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(FlowPalette.accent)
                            Text("↑ \(ByteFormatting.compactSpeed(peer.uploadSpeed))")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if peer.id != store.inspectedPeers.last?.id {
                        Divider().opacity(0.4)
                    }
                }
            }
        }

        let trackers = task.bittorrent?.announceList.flatMap { $0 } ?? []
        if !trackers.isEmpty {
            FlowCard {
                Text("\(tr(store.isZH, "TRACKERS", "TRACKER 列表")) (\(trackers.count))")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)

                ForEach(Array(trackers.enumerated()), id: \.offset) { _, tracker in
                    Text(tracker)
                        .font(.system(size: 10.5).monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Options

    @ViewBuilder
    private func optionsSection(_ task: DownloadTask) -> some View {
        if !task.status.isStopped {
            FlowCard(padding: 10) {
                Text(tr(store.isZH, "SET CUSTOM OPTION", "设置自定义选项"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)

                HStack(spacing: 6) {
                    TextField(tr(store.isZH, "key (e.g. max-download-limit)", "键名（如 max-download-limit）"), text: $customOptionKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                    TextField(tr(store.isZH, "value", "值"), text: $customOptionValue)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                        .frame(width: 72)
                    Button(tr(store.isZH, "Set", "应用")) {
                        let k = customOptionKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        let v = customOptionValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !k.isEmpty else { return }
                        customOptionKey = ""
                        customOptionValue = ""
                        Task {
                            await store.updateTaskOption(gid: task.gid, key: k, value: v)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(customOptionKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }

        let sortedKeys = store.inspectedOptions.keys.sorted()
        if sortedKeys.isEmpty {
            FlowCard {
                if store.isLoadingInspector {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(tr(store.isZH, "Loading options…", "正在加载选项…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(tr(store.isZH, "No task options loaded.", "暂无任务选项。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            FlowCard(padding: 10) {
                ForEach(sortedKeys, id: \.self) { key in
                    let value = store.inspectedOptions[key] ?? ""
                    let def = Aria2OptionCatalog.definition(for: key)
                    let editable = (def?.supportsTaskChange ?? true) && !task.status.isStopped

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(key)
                                .font(.system(size: 11.5, weight: .medium).monospaced())
                            Spacer()
                            if editable {
                                Button(tr(store.isZH, "Edit", "编辑")) {
                                    editingOptionKey = key
                                    editingOptionValue = value
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                        }

                        if editingOptionKey == key {
                            HStack {
                                TextField("", text: $editingOptionValue)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.caption.monospaced())
                                Button(tr(store.isZH, "Save", "保存")) {
                                    let newValue = editingOptionValue
                                    editingOptionKey = nil
                                    Task {
                                        await store.updateTaskOption(gid: task.gid, key: key, value: newValue)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        } else {
                            Text(value.isEmpty ? "—" : value)
                                .font(.system(size: 11).monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    if key != sortedKeys.last {
                        Divider().opacity(0.35)
                    }
                }
            }
        }
    }
}

private struct PieceBitfieldCanvas: View {
    let buckets: [Double]

    var body: some View {
        Canvas { context, size in
            guard !buckets.isEmpty else { return }
            let cols = min(buckets.count, 32)
            let rows = max(1, Int(ceil(Double(buckets.count) / Double(cols))))
            let gap: CGFloat = 2
            let cellW = max(2, (size.width - CGFloat(cols - 1) * gap) / CGFloat(cols))
            let cellH = max(4, (size.height - CGFloat(rows - 1) * gap) / CGFloat(rows))

            for (index, ratio) in buckets.enumerated() {
                let row = index / cols
                let col = index % cols
                let rect = CGRect(
                    x: CGFloat(col) * (cellW + gap),
                    y: CGFloat(row) * (cellH + gap),
                    width: cellW,
                    height: cellH
                )
                let color: Color = ratio <= 0
                    ? Color.primary.opacity(0.08)
                    : FlowPalette.accent.opacity(0.28 + 0.72 * ratio)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
            }
        }
    }
}

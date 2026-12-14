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
    @State private var editingOptionKey: String?
    @State private var editingOptionValue: String = ""

    var body: some View {
        Group {
            if let task = store.primarySelectedTask {
                VStack(spacing: 0) {
                    Picker("", selection: $activeTab) {
                        ForEach(visibleTabs(for: task)) { tab in
                            Text(tab.title(zh: store.isZH)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(10)

                    Divider()

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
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
                    }
                }
                .onChange(of: task.gid) { _, _ in
                    syncFileSelection()
                    if !task.isBitTorrent && activeTab == .peers {
                        activeTab = .overview
                    }
                }
                .onChange(of: store.inspectedFiles) { _, _ in
                    if !fileSelectionDirty {
                        syncFileSelection()
                    }
                }
                .onAppear {
                    syncFileSelection()
                }
            } else {
                ContentUnavailableView {
                    Label(tr(store.isZH, "No Selection", "未选择任务"), systemImage: "sidebar.trailing")
                } description: {
                    Text(tr(store.isZH, "Select a download to inspect speed history, piece map, files, and options.", "选择一个下载任务以查看速度曲线、分片图、文件列表与选项。"))
                }
            }
        }
        .frame(minWidth: 270, idealWidth: 300, maxWidth: 380)
    }

    private func visibleTabs(for task: DownloadTask) -> [InspectorTab] {
        task.isBitTorrent ? InspectorTab.allCases : [.overview, .files, .options]
    }

    private func syncFileSelection() {
        selectedFileIndices = Set(store.inspectedFiles.filter(\.selected).map(\.index))
        fileSelectionDirty = false
    }

    // MARK: - Overview

    @ViewBuilder
    private func overviewSection(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.displayName)
                .font(.headline)
                .textSelection(.enabled)
            Text("GID: \(task.gid)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }

        // Speed Sparkline
        let samples = store.taskSpeedHistory[task.gid] ?? []
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr(store.isZH, "SPEED HISTORY", "实时速度"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ByteFormatting.speed(task.downloadSpeed))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.blue)
            }

            if samples.count >= 2 {
                Chart(samples) { sample in
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Speed", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(.blue.opacity(0.2))
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("Speed", sample.downloadBytesPerSec)
                    )
                    .foregroundStyle(.blue)
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 64)
                .padding(6)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text(tr(store.isZH, "Waiting for live speed samples…", "等待实时速度采样…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
        }

        // Piece Bitfield Map
        if !task.bitfield.isEmpty {
            let buckets = ByteFormatting.bitfieldBuckets(task.bitfield, totalPieces: task.numPieces, bucketCount: 96)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr(store.isZH, "PIECES", "分片进度"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(task.numPieces) × \(ByteFormatting.bytes(task.pieceLength))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                PieceBitfieldView(buckets: buckets)
                    .frame(height: 28)
            }
        }

        // Metadata
        VStack(alignment: .leading, spacing: 8) {
            metadataRow(tr(store.isZH, "Downloaded", "已下载"), "\(ByteFormatting.bytes(task.completedLength)) / \(ByteFormatting.bytes(task.totalLength))")
            metadataRow(tr(store.isZH, "Progress", "进度"), String(format: "%.1f%%", task.progress * 100))
            if task.status == .active {
                metadataRow(tr(store.isZH, "ETA", "预计剩余"), ByteFormatting.eta(task.etaSeconds))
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
            if let errCode = task.errorCode, let errMsg = task.errorMessage {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(store.isZH, "Error (\(errCode))", "错误 (\(errCode))"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                    Text(errMsg)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }
        }

        // Quick Actions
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
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.caption.monospacedDigit())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Files

    @ViewBuilder
    private func filesSection(_ task: DownloadTask) -> some View {
        let files = store.inspectedFiles.isEmpty ? task.files : store.inspectedFiles
        if files.isEmpty {
            Text(tr(store.isZH, "No files reported yet.", "暂无文件信息。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            if fileSelectionDirty {
                HStack {
                    Text(tr(store.isZH, "Selection changed", "文件选择已修改"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button(tr(store.isZH, "Apply", "应用")) {
                        Task {
                            await store.applyFileSelection(gid: task.gid, selectedIndices: Array(selectedFileIndices))
                            fileSelectionDirty = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(selectedFileIndices.isEmpty)
                }
            }

            ForEach(files) { file in
                HStack(alignment: .top, spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { selectedFileIndices.contains(file.index) },
                        set: { checked in
                            if checked {
                                selectedFileIndices.insert(file.index)
                            } else {
                                selectedFileIndices.remove(file.index)
                            }
                            fileSelectionDirty = true
                        }
                    ))
                    .labelsHidden()
                    .disabled(task.status.isStopped)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.fileName)
                            .font(.caption)
                            .lineLimit(2)
                        HStack {
                            ProgressView(value: file.progress)
                                .progressViewStyle(.linear)
                            Text(ByteFormatting.bytes(file.length))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Peers & Trackers

    @ViewBuilder
    private func peersSection(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(tr(store.isZH, "Connected Peers", "已连接节点")) (\(store.inspectedPeers.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if store.inspectedPeers.isEmpty {
                Text(tr(store.isZH, "No active peers.", "当前无活动节点。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.inspectedPeers) { peer in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(peer.ip):\(peer.port)")
                                .font(.caption.monospaced())
                            if peer.seeder {
                                Text("Seeder")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("↓ \(ByteFormatting.compactSpeed(peer.downloadSpeed))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.blue)
                            Text("↑ \(ByteFormatting.compactSpeed(peer.uploadSpeed))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }

            let trackers = task.bittorrent?.announceList.flatMap { $0 } ?? []
            if !trackers.isEmpty {
                Text("\(tr(store.isZH, "Trackers", "Tracker 列表")) (\(trackers.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)

                ForEach(trackers, id: \.self) { tracker in
                    Text(tracker)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Per-Task Options

    @ViewBuilder
    private func optionsSection(_ task: DownloadTask) -> some View {
        let sortedKeys = store.inspectedOptions.keys.sorted()
        if sortedKeys.isEmpty {
            Text(tr(store.isZH, "No task options loaded.", "暂无任务选项。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(sortedKeys, id: \.self) { key in
                let value = store.inspectedOptions[key] ?? ""
                let def = Aria2OptionCatalog.definition(for: key)
                let editable = (def?.supportsTaskChange ?? false) && !task.status.isStopped

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(key)
                            .font(.caption.monospaced().weight(.medium))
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
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 2)
                Divider()
            }
        }
    }
}

private struct PieceBitfieldView: View {
    let buckets: [Double]

    var body: some View {
        Canvas { context, size in
            guard !buckets.isEmpty else { return }
            let cols = min(buckets.count, 32)
            let rows = max(1, Int(ceil(Double(buckets.count) / Double(cols))))
            let gap: CGFloat = 2
            let cellW = max(2, (size.width - CGFloat(cols - 1) * gap) / CGFloat(cols))
            let cellH = max(3, (size.height - CGFloat(rows - 1) * gap) / CGFloat(rows))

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
                    ? Color.secondary.opacity(0.2)
                    : Color.blue.opacity(0.25 + 0.75 * ratio)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
            }
        }
        .padding(4)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
    }
}

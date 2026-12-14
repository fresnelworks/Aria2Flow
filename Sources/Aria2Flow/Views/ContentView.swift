import Aria2Core
import SwiftUI

struct ContentView: View {
    @Bindable var store: AppStore

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
        } detail: {
            VStack(spacing: 0) {
                if let banner = store.bannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: store.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        Text(banner)
                            .font(.callout)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            store.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(store.bannerIsError ? .red : .green)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background((store.bannerIsError ? Color.red : Color.green).opacity(0.1))
                    Divider()
                }

                DownloadListView(store: store)

                Divider()
                statusBar
            }
            .inspector(isPresented: $store.showInspector) {
                InspectorView(store: store)
            }
        }
        .navigationTitle(store.selectedProfile.name)
        .searchable(text: $store.searchQuery, prompt: tr(store.isZH, "Search downloads…", "搜索下载任务…"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.showAddDownloadSheet = true
                } label: {
                    Label(tr(store.isZH, "Add Download", "添加下载"), systemImage: "plus")
                }
                .help(tr(store.isZH, "Add URL, Magnet, or Torrent (⌘N)", "添加链接、磁力链或种子 (⌘N)"))

                Button {
                    Task { await store.resumeTasks(store.selectedTasks) }
                } label: {
                    Label(tr(store.isZH, "Resume", "继续"), systemImage: "play.fill")
                }
                .disabled(!store.selectedTasks.contains(where: { $0.status == .paused }))
                .help(tr(store.isZH, "Resume selected", "继续选中任务"))

                Button {
                    Task { await store.pauseTasks(store.selectedTasks) }
                } label: {
                    Label(tr(store.isZH, "Pause", "暂停"), systemImage: "pause.fill")
                }
                .disabled(!store.selectedTasks.contains(where: { $0.status == .active || $0.status == .waiting }))
                .help(tr(store.isZH, "Pause selected", "暂停选中任务"))

                Button {
                    Task { await store.removeTasks(store.selectedTasks) }
                } label: {
                    Label(tr(store.isZH, "Remove", "移除"), systemImage: "trash")
                }
                .disabled(store.selectedTasks.isEmpty)
                .help(tr(store.isZH, "Remove selected", "移除选中任务"))
            }

            ToolbarItemGroup(placement: .automatic) {
                Menu {
                    Picker(tr(store.isZH, "Sort By", "排序方式"), selection: $store.sortOrder) {
                        ForEach(DownloadSortOrder.allCases) { order in
                            Text(order.title(zh: store.isZH)).tag(order)
                        }
                    }

                    Divider()

                    Picker(tr(store.isZH, "Row Density", "列表密度"), selection: $store.density) {
                        ForEach(ListDensity.allCases) { d in
                            Text(d.title(zh: store.isZH)).tag(d)
                        }
                    }

                    Divider()

                    Button(tr(store.isZH, "Pause All", "全部暂停")) {
                        Task { await store.pauseAll() }
                    }
                    Button(tr(store.isZH, "Resume All", "全部继续")) {
                        Task { await store.resumeAll() }
                    }
                    Button(tr(store.isZH, "Clear Completed / Stopped", "清理已完成与已停止")) {
                        Task { await store.purgeStopped() }
                    }
                } label: {
                    Label(tr(store.isZH, "Actions", "更多操作"), systemImage: "ellipsis.circle")
                }

                Button {
                    store.showInspector.toggle()
                } label: {
                    Label(tr(store.isZH, "Inspector", "检查器"), systemImage: "sidebar.trailing")
                }
                .help(tr(store.isZH, "Toggle Inspector (⌘⌥I)", "切换检查器 (⌘⌥I)"))
            }
        }
        .sheet(isPresented: $store.showAddDownloadSheet) {
            AddDownloadSheet(store: store)
        }
        .sheet(item: $store.serverEditorContext) { ctx in
            ServerEditorSheet(store: store, context: ctx)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)
                Text(connectionLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 14) {
                Label(ByteFormatting.speed(store.globalStat.downloadSpeed), systemImage: "arrow.down")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(store.globalStat.downloadSpeed > 0 ? .blue : .secondary)

                Label(ByteFormatting.speed(store.globalStat.uploadSpeed), systemImage: "arrow.up")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(store.globalStat.uploadSpeed > 0 ? .green : .secondary)

                Text("\(store.globalStat.numActive) \(tr(store.isZH, "active", "进行中"))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var statusDotColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .connecting: return .orange
        case .error: return .red
        case .disconnected: return .secondary
        }
    }

    private var connectionLabel: String {
        switch store.connectionState {
        case .connected(let transport, let version):
            let verPart = version.isEmpty ? "" : " · aria2 \(version)"
            return "\(store.selectedProfile.name) (\(transport.rawValue)\(verPart))"
        case .connecting:
            return "\(store.selectedProfile.name) · \(tr(store.isZH, "Connecting…", "连接中…"))"
        case .error(let msg):
            return "\(store.selectedProfile.name) · \(msg)"
        case .disconnected:
            return tr(store.isZH, "Disconnected", "未连接")
        }
    }
}

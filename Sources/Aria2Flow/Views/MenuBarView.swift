import Aria2Core
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @State private var quickURL: String = ""

    private var activeTasks: [DownloadTask] {
        store.tasks.filter { $0.status == .active || $0.status == .waiting || $0.status == .paused }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.selectedProfile.name)
                        .font(.headline)
                    HStack(spacing: 8) {
                        Text("↓ \(ByteFormatting.speed(store.globalStat.downloadSpeed))")
                            .foregroundStyle(.blue)
                        Text("↑ \(ByteFormatting.speed(store.globalStat.uploadSpeed))")
                            .foregroundStyle(.green)
                    }
                    .font(.caption.monospacedDigit())
                }
                Spacer()
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(tr(store.isZH, "Open Main Window", "打开主窗口"))
            }

            HStack(spacing: 6) {
                TextField(tr(store.isZH, "Paste URL or magnet…", "粘贴链接或磁力链…"), text: $quickURL)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submitQuickURL)
                Button(tr(store.isZH, "Add", "添加")) {
                    submitQuickURL()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(quickURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            if activeTasks.isEmpty {
                Text(tr(store.isZH, "No active downloads.", "当前没有活动下载。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 8) {
                    ForEach(activeTasks.prefix(5)) { task in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(task.displayName)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    Task {
                                        if task.status == .paused {
                                            await store.resumeTasks([task])
                                        } else {
                                            await store.pauseTasks([task])
                                        }
                                    }
                                } label: {
                                    Image(systemName: task.status == .paused ? "play.fill" : "pause.fill")
                                        .font(.caption2)
                                }
                                .buttonStyle(.borderless)
                            }
                            HStack(spacing: 6) {
                                ProgressView(value: task.progress)
                                    .progressViewStyle(.linear)
                                Text(task.status == .active
                                     ? ByteFormatting.compactSpeed(task.downloadSpeed)
                                     : String(format: "%.0f%%", task.progress * 100))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button(tr(store.isZH, "Pause All", "全部暂停")) {
                    Task { await store.pauseAll() }
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Button(tr(store.isZH, "Resume All", "全部继续")) {
                    Task { await store.resumeAll() }
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Spacer()

                Button(tr(store.isZH, "Quit", "退出")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 320)
    }

    private func submitQuickURL() {
        let value = quickURL
        quickURL = ""
        Task {
            await store.quickAddURL(value)
        }
    }
}

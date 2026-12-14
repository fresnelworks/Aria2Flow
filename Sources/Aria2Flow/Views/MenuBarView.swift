import Aria2Core
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var quickURL: String = ""

    private var activeTasks: [DownloadTask] {
        store.tasks.filter { $0.status == .active || $0.status == .waiting || $0.status == .paused }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(alignment: .center, spacing: 10) {
                AppIconMarkView(size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    if store.profiles.count > 1 {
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
                        } label: {
                            HStack(spacing: 4) {
                                Text(store.selectedProfile.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .tint(.secondary)
                    } else {
                        Text(store.selectedProfile.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 10) {
                        Text("↓ \(ByteFormatting.speed(store.globalStat.downloadSpeed))")
                            .foregroundStyle(store.globalStat.downloadSpeed > 0 ? FlowPalette.accent : .secondary)
                        Text("↑ \(ByteFormatting.speed(store.globalStat.uploadSpeed))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11).monospacedDigit())
                }

                Spacer()

                HStack(spacing: 4) {
                    QuietIconButton(
                        systemImage: "gearshape",
                        helpText: tr(store.isZH, "Settings…", "设置…")
                    ) {
                        Aria2FlowAppDelegate.shared?.prepareForWindowPresentation()
                        openSettings()
                        DispatchQueue.main.async {
                            NSApp.activate(ignoringOtherApps: true)
                        }
                    }

                    QuietIconButton(
                        systemImage: "arrow.up.forward.app",
                        helpText: tr(store.isZH, "Open Main Window", "打开主窗口")
                    ) {
                        if let delegate = Aria2FlowAppDelegate.shared {
                            delegate.showMainWindow()
                        } else {
                            openWindow(id: "main")
                            NSApp.activate(ignoringOtherApps: true)
                        }
                    }
                }
            }

            // Sleek quick-add capsule
            HStack(spacing: 6) {
                TextField(tr(store.isZH, "Paste URL or magnet…", "粘贴链接或磁力链…"), text: $quickURL)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit(submitQuickURL)

                Button(action: submitQuickURL) {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(quickURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary.opacity(0.4) : FlowPalette.accent)
                }
                .buttonStyle(ScalePressButtonStyle())
                .disabled(quickURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
            )

            // Active transfers
            if activeTasks.isEmpty {
                VStack(spacing: 4) {
                    Text(tr(store.isZH, "No active transfers", "当前无活动下载"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(tr(store.isZH, "Paste a URL above to start", "在上方粘贴链接即可开始"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 8) {
                    ForEach(activeTasks.prefix(5)) { task in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(task.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                QuietIconButton(
                                    systemImage: task.status == .paused ? "play.fill" : "pause.fill",
                                    helpText: task.status == .paused ? tr(store.isZH, "Resume", "继续") : tr(store.isZH, "Pause", "暂停")
                                ) {
                                    Task {
                                        if task.status == .paused {
                                            await store.resumeTasks([task])
                                        } else {
                                            await store.pauseTasks([task])
                                        }
                                    }
                                }
                            }
                            HStack(spacing: 8) {
                                FlowProgressBar(
                                    progress: task.progress,
                                    tint: FlowPalette.statusColor(task.status, isSeeder: task.isSeeder),
                                    isActive: task.status == .active,
                                    height: 4
                                )
                                Text(task.isFetchingMetadata && task.downloadSpeed == 0
                                     ? tr(store.isZH, "Metadata…", "元数据…")
                                     : (task.status == .active
                                        ? ByteFormatting.compactSpeed(task.downloadSpeed)
                                        : String(format: "%.0f%%", task.progress * 100)))
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 62, alignment: .trailing)
                            }
                        }
                        .padding(8)
                        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            Divider().opacity(0.45)

            // Footer
            HStack(spacing: 12) {
                Button(tr(store.isZH, "Pause All", "全部暂停")) {
                    Task { await store.pauseAll() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

                Button(tr(store.isZH, "Resume All", "全部继续")) {
                    Task { await store.resumeAll() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

                Spacer()

                Button(tr(store.isZH, "Quit", "退出")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    private func submitQuickURL() {
        let value = quickURL
        quickURL = ""
        Task {
            await store.quickAddURL(value)
        }
    }
}

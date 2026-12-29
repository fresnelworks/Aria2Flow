import AppKit
import Aria2Core
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var quickURL: String = ""
    @State private var isSubmitting: Bool = false
    @State private var contentSize: CGSize = .zero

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
                    .disabled(isSubmitting)
                    .onSubmit(submitQuickURL)

                Button(action: submitQuickURL) {
                    if isSubmitting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(quickURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary.opacity(0.4) : FlowPalette.accent)
                    }
                }
                .buttonStyle(ScalePressButtonStyle())
                .disabled(isSubmitting || quickURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
            )

            if let banner = store.bannerMessage {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.bannerIsError ? FlowPalette.danger : FlowPalette.success)
                        .frame(width: 6, height: 6)
                    Text(banner)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(store.bannerIsError ? FlowPalette.danger : .secondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        store.bannerMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    (store.bannerIsError ? FlowPalette.danger : FlowPalette.success).opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            }

            // Active transfers
            if activeTasks.isEmpty {
                if case .error(let message) = store.connectionState {
                    VStack(spacing: 4) {
                        Text(tr(store.isZH, "Connection error", "连接失败"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FlowPalette.danger)
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else if case .disconnected = store.connectionState {
                    VStack(spacing: 4) {
                        Text(tr(store.isZH, "Disconnected", "未连接"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(tr(store.isZH, "Open main window to connect", "打开主窗口以连接"))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else {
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
                }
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
                                        ? (task.isSeeder
                                           ? (task.uploadSpeed > 0 ? "↑ \(ByteFormatting.compactSpeed(task.uploadSpeed))" : tr(store.isZH, "Seeding", "做种中"))
                                           : ByteFormatting.compactSpeed(task.downloadSpeed))
                                        : String(format: "%.0f%%", task.progress * 100)))
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 62, alignment: .trailing)
                            }
                        }
                        .padding(8)
                        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if activeTasks.count > 5 {
                        let remaining = activeTasks.count - 5
                        Button {
                            if let delegate = Aria2FlowAppDelegate.shared {
                                delegate.showMainWindow()
                            } else {
                                openWindow(id: "main")
                                NSApp.activate(ignoringOtherApps: true)
                            }
                        } label: {
                            Text(tr(store.isZH, "+\(remaining) more in main window", "还有 \(remaining) 个任务，在主窗口查看"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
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
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { contentSize = geo.size }
                    .onChange(of: geo.size) { _, newSize in
                        contentSize = newSize
                    }
            }
        )
        .background(MenuBarWindowAnchor(targetSize: contentSize))
    }

    private func submitQuickURL() {
        guard !isSubmitting else { return }
        let trimmed = quickURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let submittedLines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        isSubmitting = true
        Task {
            let result = await store.quickAddURL(trimmed)
            isSubmitting = false
            let acceptedCount = max(0, submittedLines.count - result.remainingURIs.count)
            guard acceptedCount > 0 else { return }
            var toDrop: [String: Int] = [:]
            for uri in submittedLines.prefix(acceptedCount) {
                toDrop[uri, default: 0] += 1
            }
            let remaining = quickURL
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
            quickURL = remaining.joined(separator: "\n")
        }
    }
}

/// Keeps `MenuBarExtra(.window)`'s `NSWindow` sized to SwiftUI's live content height and pinned
/// by its top edge (`maxY`) beneath the menu bar when switching servers or task counts change.
private struct MenuBarWindowAnchor: NSViewRepresentable {
    let targetSize: CGSize

    func makeNSView(context: Context) -> AnchorView {
        AnchorView()
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        nsView.scheduleApply(size: targetSize)
    }

    @MainActor
    final class AnchorView: NSView {
        private var targetSize: CGSize = .zero
        private var scheduled = false
        private weak var observedWindow: NSWindow?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if observedWindow !== window {
                let center = NotificationCenter.default
                if let old = observedWindow {
                    center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: old)
                    center.removeObserver(self, name: NSWindow.didResizeNotification, object: old)
                }
                observedWindow = window
                if let window {
                    center.addObserver(self, selector: #selector(handleWindowEvent(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
                    center.addObserver(self, selector: #selector(handleWindowEvent(_:)), name: NSWindow.didResizeNotification, object: window)
                }
            }
            scheduleApply(size: targetSize)
        }

        @objc private func handleWindowEvent(_ notification: Notification) {
            scheduleApply(size: targetSize)
        }

        func scheduleApply(size: CGSize) {
            guard size.width > 0, size.height > 0 else { return }
            targetSize = size
            guard !scheduled else { return }
            scheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scheduled = false
                self.applyNow()
            }
        }

        private func applyNow() {
            guard targetSize.width > 0,
                  targetSize.height > 0,
                  let window,
                  !window.styleMask.contains(.titled) else {
                return
            }

            let targetWidth = ceil(targetSize.width)
            let targetHeight = ceil(targetSize.height)
            var frame = window.frame
            guard frame.width > 0, frame.height > 0 else { return }
            guard abs(frame.width - targetWidth) > 0.5 || abs(frame.height - targetHeight) > 0.5 else {
                return
            }

            let anchorMaxY = frame.maxY
            var newY = anchorMaxY - targetHeight
            if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
                newY = max(visible.minY, newY)
            }
            frame.size.width = targetWidth
            frame.size.height = targetHeight
            frame.origin.y = newY
            window.setFrame(frame, display: true)
        }
    }
}

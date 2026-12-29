import AppKit
import Aria2Core
import FresnelKit
import SwiftUI

extension Notification.Name {
    static let aria2FlowReopenMainWindow = Notification.Name("com.fresnelworks.aria2flow.reopenMainWindow")
}

@MainActor
final class Aria2FlowAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: Aria2FlowAppDelegate?

    var openMainWindowAction: (() -> Void)?
    var keepRunningInMenuBarProvider: (() -> Bool)?
    var onWillTerminate: (() -> Void)?
    var onOpenExternalURLs: (([URL]) -> Void)?
    var onMainWindowBecameVisible: (() -> Void)?
    weak var mainWindow: NSWindow?
    private var isTerminating = false
    private var hasHandledInitialLaunchHide = false
    private var pendingExternalURLs: [URL] = []

    var hasVisibleMainWindow: Bool {
        guard let window = mainWindow else { return false }
        return window.isVisible && !window.isMiniaturized
    }

    private var startHiddenInMenuBar: Bool {
        UserDefaults.standard.bool(forKey: "aria2flow.startHiddenInMenuBar")
    }

    private var keepRunningInMenuBar: Bool {
        if let provider = keepRunningInMenuBarProvider {
            return provider()
        }
        if UserDefaults.standard.object(forKey: "aria2flow.keepRunningInMenuBar") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "aria2flow.keepRunningInMenuBar")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleWindowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(handleWindowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(handleAppWillTerminate(_:)), name: NSApplication.willTerminateNotification, object: nil)
    }

    func registerMainWindow(_ window: NSWindow) {
        mainWindow = window
        if !hasHandledInitialLaunchHide {
            hasHandledInitialLaunchHide = true
            if startHiddenInMenuBar && keepRunningInMenuBar {
                window.alphaValue = 0
                DispatchQueue.main.async {
                    window.close()
                    window.alphaValue = 1
                    NSApp.setActivationPolicy(.accessory)
                }
                return
            }
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func showMainWindow() {
        prepareForWindowPresentation()
        openMainWindowAction?()
        NotificationCenter.default.post(name: .aria2FlowReopenMainWindow, object: nil)
        onMainWindowBecameVisible?()
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.mainWindow?.makeKeyAndOrderFront(nil)
        }
    }

    func prepareForWindowPresentation() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Managed explicitly in handleWindowWillClose so MenuBarExtra's status-bar window
        // never blocks termination when menu-bar-only background mode is disabled.
        false
    }

    @objc private func handleAppWillTerminate(_ notification: Notification) {
        isTerminating = true
        NSApp.dockTile.badgeLabel = nil
        onWillTerminate?()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let handler = onOpenExternalURLs {
            showMainWindow()
            handler(urls)
        } else {
            pendingExternalURLs.append(contentsOf: urls)
        }
    }

    func flushPendingExternalURLsIfNeeded() {
        guard !pendingExternalURLs.isEmpty, let handler = onOpenExternalURLs else { return }
        let urls = pendingExternalURLs
        pendingExternalURLs.removeAll()
        showMainWindow()
        handler(urls)
    }

    @objc private func handleWindowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              isStandardAppWindow(window) else {
            return
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard !isTerminating,
              let closingWindow = notification.object as? NSWindow,
              isStandardAppWindow(closingWindow) else {
            return
        }

        let isClosingMainWindow = (closingWindow === mainWindow)
        let keepInMenuBar = keepRunningInMenuBar

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isTerminating else { return }

            let hasOpenStandardWindow = NSApp.windows.contains { window in
                window !== closingWindow
                    && (window.isVisible || window.isMiniaturized)
                    && self.isStandardAppWindow(window)
            }

            if !keepInMenuBar {
                if isClosingMainWindow || !hasOpenStandardWindow {
                    NSApp.terminate(nil)
                }
                return
            }

            if !hasOpenStandardWindow {
                if NSApp.activationPolicy() != .accessory {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }

    private func isStandardAppWindow(_ window: NSWindow) -> Bool {
        if window === mainWindow {
            return true
        }
        if window is NSPanel {
            return false
        }
        guard window.level == .normal,
              window.styleMask.contains(.titled),
              window.sheetParent == nil else {
            return false
        }
        let className = NSStringFromClass(type(of: window))
        if className.contains("StatusBar") || className.contains("Popover") {
            return false
        }
        return true
    }
}

@main
struct Aria2FlowApp: App {
    @NSApplicationDelegateAdaptor(Aria2FlowAppDelegate.self) private var appDelegate
    @State private var store = AppStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Aria2Flow", id: "main") {
            ContentView(store: store)
                .tint(FlowPalette.accent)
                .background(WindowModeConfigurator(mode: store.viewMode))
                .onAppear {
                    wireAppDelegate()
                    store.bootstrap()
                }
                .onOpenURL { url in
                    appDelegate.showMainWindow()
                    store.handleExternalURLs([url])
                }
                .sheet(isPresented: $store.showActivityLogSheet) {
                    ActivityLogSheet(store: store)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 390, height: 275)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(tr(store.isZH, "About Aria2Flow", "关于 Aria2Flow")) {
                    appDelegate.prepareForWindowPresentation()
                    openWindow(id: "about")
                    DispatchQueue.main.async {
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }

            CommandGroup(after: .appInfo) {
                if store.updater.isAvailable {
                    Button(tr(store.isZH, "Check for Updates…", "检查更新…")) {
                        store.updater.checkForUpdates(isZH: store.isZH)
                    }
                    .disabled(!store.updater.canCheckForUpdates)
                }
            }

            CommandGroup(replacing: .newItem) {
                Button(tr(store.isZH, "Add Download…", "添加下载…")) {
                    appDelegate.showMainWindow()
                    store.showAddDownloadSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(tr(store.isZH, "Add Server…", "添加服务器…")) {
                    appDelegate.showMainWindow()
                    store.openNewServerEditor()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(after: .windowArrangement) {
                Button(tr(store.isZH, "Show Main Window", "显示主窗口")) {
                    appDelegate.showMainWindow()
                }
                .keyboardShortcut("0", modifiers: .command)
            }

            CommandMenu(tr(store.isZH, "Downloads", "下载")) {
                Button(tr(store.isZH, "Pause / Resume Selected", "暂停 / 继续选中项")) {
                    Task { await store.togglePauseSelected() }
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!store.canTogglePauseSelected)

                Button(tr(store.isZH, "Remove Selected", "移除选中项")) {
                    Task { await store.removeTasks(store.selectedTasks, force: false) }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selectedTasks.isEmpty)

                Button(tr(store.isZH, "Select All Downloads", "全选当前列表")) {
                    store.selectedTaskIDs = Set(store.filteredTasks.map(\.gid))
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(store.filteredTasks.isEmpty)

                Button(tr(store.isZH, "Clear Selection", "取消选择")) {
                    store.selectedTaskIDs.removeAll()
                }
                .disabled(store.selectedTaskIDs.isEmpty)

                Button(tr(store.isZH, "Refresh Now", "立即刷新")) {
                    Task { await store.refreshNow() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                Button(tr(store.isZH, "Pause All", "全部暂停")) {
                    Task { await store.pauseAll() }
                }
                Button(tr(store.isZH, "Resume All", "全部继续")) {
                    Task { await store.resumeAll() }
                }
                Button(tr(store.isZH, "Clear All Failed Downloads", "清空全部失败任务")) {
                    Task { await store.clearAllFailed(deleteFiles: false) }
                }
                .disabled(store.count(for: .failed) == 0)

                Button(tr(store.isZH, "Clear Completed / Stopped", "清理已完成与已停止")) {
                    Task { await store.purgeStopped() }
                }

                Divider()

                Button(tr(store.isZH, "Toggle Minimal / Full Mode", "切换极简 / 完整模式")) {
                    withAnimation(FlowMotion.smooth) {
                        store.viewMode = store.viewMode == .minimal ? .full : .minimal
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button(tr(store.isZH, "Toggle Inspector", "切换检查器")) {
                    withAnimation(FlowMotion.smooth) {
                        store.showInspector.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button(tr(store.isZH, "Activity & RPC Log…", "活动与 RPC 日志…")) {
                    appDelegate.showMainWindow()
                    store.showActivityLogSheet = true
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Divider()

                Menu(tr(store.isZH, "Language / 语言", "语言 / Language")) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            store.language = lang
                        } label: {
                            if store.language == lang {
                                Label(lang.label(zh: store.isZH), systemImage: "checkmark")
                            } else {
                                Text(lang.label(zh: store.isZH))
                            }
                        }
                    }
                }
            }

            CommandGroup(after: .help) {
                Divider()
                Button(tr(store.isZH, "More Apps by FresnelWorks…", "更多 FresnelWorks 应用…")) {
                    appDelegate.prepareForWindowPresentation()
                    openWindow(id: "more-apps")
                }
                Button(tr(store.isZH, "Visit fresnelworks.com", "访问 FresnelWorks 官网")) {
                    NSWorkspace.shared.open(FresnelBrand.websiteURL(ref: .aria2flow))
                }
            }
        }

        MenuBarExtra {
            MenuBarView(store: store)
                .tint(FlowPalette.accent)
                .onAppear {
                    wireAppDelegate()
                    store.bootstrap()
                }
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: MenuBarFlowIcon.templateImage)
                let totalSpeed = store.aggregateDownloadSpeed
                let totalActive = store.aggregateActiveCount
                if totalSpeed > 0 {
                    Text(
                        totalActive > 1
                            ? "\(totalActive) · \(ByteFormatting.compactSpeed(totalSpeed))"
                            : ByteFormatting.compactSpeed(totalSpeed)
                    )
                    .monospacedDigit()
                } else if totalActive > 0 {
                    Text("\(totalActive)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window(tr(store.isZH, "About Aria2Flow", "关于 Aria2Flow"), id: "about") {
            AboutView(zh: store.isZH)
                .tint(FlowPalette.accent)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Window(tr(store.isZH, "More Apps by FresnelWorks", "更多 FresnelWorks 应用"), id: "more-apps") {
            FresnelMoreAppsWindowView(currentApp: .aria2flow, isChinese: store.isZH)
                .tint(FlowPalette.accent)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Settings {
            SettingsView(store: store)
                .tint(FlowPalette.accent)
        }
    }

    private func wireAppDelegate() {
        appDelegate.openMainWindowAction = { [openWindow] in
            openWindow(id: "main")
        }
        appDelegate.keepRunningInMenuBarProvider = { [store] in
            store.keepRunningInMenuBar
        }
        appDelegate.onWillTerminate = { [store] in
            store.shutdownOnQuit()
            if store.autoStopLocalDaemonOnQuit {
                store.localDaemon.terminateSynchronouslyIfRunning()
            }
        }
        appDelegate.onOpenExternalURLs = { [store] urls in
            store.handleExternalURLs(urls)
        }
        appDelegate.onMainWindowBecameVisible = { [store] in
            Task { await store.refreshNow() }
        }
        appDelegate.flushPendingExternalURLsIfNeeded()
    }
}

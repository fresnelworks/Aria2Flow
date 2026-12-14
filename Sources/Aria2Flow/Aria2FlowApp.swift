import AppKit
import Aria2Core
import SwiftUI

extension Notification.Name {
    static let aria2FlowReopenMainWindow = Notification.Name("io.github.natelindev.Aria2Flow.reopenMainWindow")
}

@MainActor
final class Aria2FlowAppDelegate: NSObject, NSApplicationDelegate {
    var openMainWindowAction: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindowAction?()
            NotificationCenter.default.post(name: .aria2FlowReopenMainWindow, object: nil)
            sender.activate(ignoringOtherApps: true)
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
                    appDelegate.openMainWindowAction = { [openWindow] in
                        openWindow(id: "main")
                    }
                    store.bootstrap()
                }
                .onOpenURL { url in
                    store.handleExternalURLs([url])
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 390, height: 275)
        .commands {
            CommandGroup(after: .appInfo) {
                if store.updater.isAvailable {
                    Button(tr(store.isZH, "Check for Updates…", "检查更新…")) {
                        store.updater.checkForUpdates()
                    }
                    .disabled(!store.updater.canCheckForUpdates)
                }
            }

            CommandGroup(replacing: .newItem) {
                Button(tr(store.isZH, "Add Download…", "添加下载…")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    store.showAddDownloadSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(tr(store.isZH, "Add Server…", "添加服务器…")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    store.openNewServerEditor()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(after: .windowArrangement) {
                Button(tr(store.isZH, "Show Main Window", "显示主窗口")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut("0", modifiers: .command)
            }

            CommandMenu(tr(store.isZH, "Downloads", "下载")) {
                Button(tr(store.isZH, "Pause / Resume Selected", "暂停 / 继续选中项")) {
                    Task { await store.togglePauseSelected() }
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(store.selectedTasks.isEmpty)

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
        }

        MenuBarExtra {
            MenuBarView(store: store)
                .tint(FlowPalette.accent)
                .onAppear {
                    appDelegate.openMainWindowAction = { [openWindow] in
                        openWindow(id: "main")
                    }
                }
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: MenuBarFlowIcon.templateImage)
                if store.globalStat.downloadSpeed > 0 {
                    Text(ByteFormatting.compactSpeed(store.globalStat.downloadSpeed))
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store)
                .tint(FlowPalette.accent)
        }
    }
}

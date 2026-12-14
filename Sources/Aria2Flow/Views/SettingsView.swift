import Aria2Core
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore

    var body: some View {
        TabView {
            GeneralSettingsTab(store: store)
                .tabItem {
                    Label(tr(store.isZH, "General", "通用"), systemImage: "gearshape")
                }

            GlobalOptionsSettingsTab(store: store)
                .tabItem {
                    Label(tr(store.isZH, "aria2 Options", "aria2 选项"), systemImage: "slider.horizontal.3")
                }

            LocalDaemonSettingsTab(store: store)
                .tabItem {
                    Label(tr(store.isZH, "Local aria2c", "本地 aria2c"), systemImage: "terminal")
                }

            UpdatesSettingsTab(store: store)
                .tabItem {
                    Label(tr(store.isZH, "Updates", "更新"), systemImage: "arrow.triangle.2.circlepath")
                }
        }
        .frame(width: 600, height: 440)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section(tr(store.isZH, "Appearance & Language", "外观与语言")) {
                Picker(tr(store.isZH, "Default View Mode", "默认视图模式"), selection: $store.viewMode) {
                    ForEach(AppViewMode.allCases) { mode in
                        Text(mode.title(zh: store.isZH)).tag(mode)
                    }
                }
                Picker(tr(store.isZH, "Language", "界面语言"), selection: $store.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.label(zh: store.isZH)).tag(lang)
                    }
                }
                Picker(tr(store.isZH, "List Density", "列表密度"), selection: $store.density) {
                    ForEach(ListDensity.allCases) { density in
                        Text(density.title(zh: store.isZH)).tag(density)
                    }
                }
            }

            Section(tr(store.isZH, "Notifications", "通知")) {
                Toggle(tr(store.isZH, "Notify when downloads complete", "下载完成时发送系统通知"), isOn: $store.enableNotifications)
            }

            Section(tr(store.isZH, "Servers", "服务器")) {
                HStack {
                    Text("\(store.profiles.count) \(tr(store.isZH, "configured server(s)", "个已配置服务器"))")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr(store.isZH, "Edit Current Server…", "编辑当前服务器…")) {
                        store.openEditServerEditor(store.selectedProfile)
                    }
                    Button(tr(store.isZH, "Add Server…", "添加服务器…")) {
                        store.openNewServerEditor()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct GlobalOptionsSettingsTab: View {
    @Bindable var store: AppStore
    @State private var showAllOptions: Bool = false
    @State private var searchText: String = ""
    @State private var draftValues: [String: String] = [:]
    @State private var isFetchingTrackers: Bool = false

    private var definitions: [Aria2OptionDefinition] {
        let base = showAllOptions ? Aria2OptionCatalog.all : Aria2OptionCatalog.common
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = query.isEmpty ? base : base.filter { def in
            def.key.lowercased().contains(query)
                || def.titleEN.lowercased().contains(query)
                || def.titleZH.lowercased().contains(query)
        }
        return filtered.filter(\.supportsGlobalChange)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField(tr(store.isZH, "Filter aria2 options…", "搜索 aria2 选项…"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                Toggle(tr(store.isZH, "All Options", "全部选项"), isOn: $showAllOptions)
                Button(tr(store.isZH, "Reload", "刷新")) {
                    Task {
                        await store.loadGlobalOptions()
                        draftValues = store.globalOptions
                    }
                }
            }
            .padding()

            Divider()

            if store.isLoadingGlobalOptions {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    ForEach(definitions) { def in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.isZH ? def.titleZH : def.titleEN)
                                        .font(.callout.weight(.medium))
                                    Text(def.key)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()

                                optionEditor(for: def)
                                    .frame(width: 220)
                            }

                            if def.key == "bt-tracker" {
                                HStack {
                                    Button {
                                        fetchTrackers()
                                    } label: {
                                        if isFetchingTrackers {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Text(tr(store.isZH, "Fetch Public Trackers (ngosang)", "拉取最新公开 Tracker"))
                                        }
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                    .disabled(isFetchingTrackers)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }

            Divider()

            HStack {
                Text(tr(store.isZH, "Applies live via aria2.changeGlobalOption on \(store.selectedProfile.name)", "通过 aria2.changeGlobalOption 实时应用至「\(store.selectedProfile.name)」"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(tr(store.isZH, "Apply Changes", "应用修改")) {
                    var delta: [String: String] = [:]
                    for (k, v) in draftValues where store.globalOptions[k] != v {
                        delta[k] = v
                    }
                    Task { await store.saveGlobalOptions(delta) }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .onAppear {
            Task {
                await store.loadGlobalOptions()
                draftValues = store.globalOptions
            }
        }
    }

    @ViewBuilder
    private func optionEditor(for def: Aria2OptionDefinition) -> some View {
        let binding = Binding<String>(
            get: { draftValues[def.key] ?? store.globalOptions[def.key] ?? "" },
            set: { draftValues[def.key] = $0 }
        )

        switch def.valueKind {
        case .boolean:
            Toggle("", isOn: Binding<Bool>(
                get: { binding.wrappedValue.lowercased() == "true" },
                set: { binding.wrappedValue = $0 ? "true" : "false" }
            ))
            .labelsHidden()
        case .choice(let choices):
            Picker("", selection: binding) {
                ForEach(choices, id: \.self) { c in
                    Text(c).tag(c)
                }
            }
            .labelsHidden()
        default:
            TextField("", text: binding)
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospaced())
        }
    }

    private func fetchTrackers() {
        isFetchingTrackers = true
        Task {
            defer { isFetchingTrackers = false }
            do {
                let list = try await TrackerListFetcher.fetch(source: .domains)
                draftValues["bt-tracker"] = list.joined(separator: ",")
                store.showBanner(tr(store.isZH, "Loaded \(list.count) trackers — click Apply Changes", "已获取 \(list.count) 条 Tracker，请点击「应用修改」"))
            } catch {
                store.showBanner(error.localizedDescription, isError: true)
            }
        }
    }
}

private struct LocalDaemonSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section(tr(store.isZH, "Local aria2c Daemon", "本地 aria2c 守护进程")) {
                Toggle(tr(store.isZH, "Auto-start local aria2c when launching Aria2Flow", "启动 Aria2Flow 时自动运行本地 aria2c"), isOn: $store.autoStartLocalDaemon)

                TextField(tr(store.isZH, "Custom aria2c Path (optional)", "自定义 aria2c 路径（可选）"), text: $store.customAria2cPath, prompt: Text("/opt/homebrew/bin/aria2c"))
                    .font(.body.monospaced())

                if let status = store.localDaemonStatus {
                    LabeledContent(tr(store.isZH, "Detected Binary", "检测到的程序")) {
                        Text(status.binaryPath ?? tr(store.isZH, "Not found (install via: brew install aria2)", "未找到（可执行 brew install aria2 安装）"))
                            .font(.caption.monospaced())
                            .foregroundStyle(status.binaryPath == nil ? .red : .secondary)
                    }

                    LabeledContent(tr(store.isZH, "Status", "运行状态")) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(status.isRunning ? Color.green : Color.secondary)
                                .frame(width: 8, height: 8)
                            Text(status.isRunning
                                 ? tr(store.isZH, "Running (PID \(status.pid ?? 0))", "运行中 (PID \(status.pid ?? 0))")
                                 : tr(store.isZH, "Stopped", "已停止"))
                                .font(.caption.monospacedDigit())
                        }
                    }

                    HStack {
                        Button(tr(store.isZH, "Start", "启动")) {
                            Task { await store.startLocalDaemon() }
                        }
                        .disabled(status.isRunning || status.binaryPath == nil)

                        Button(tr(store.isZH, "Stop", "停止")) {
                            Task { await store.stopLocalDaemon() }
                        }
                        .disabled(!status.isRunning)

                        Spacer()

                        Button(tr(store.isZH, "Refresh", "刷新")) {
                            Task { await store.refreshLocalDaemonStatus() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            Task { await store.refreshLocalDaemonStatus() }
        }
    }
}

private struct UpdatesSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section(tr(store.isZH, "Automatic Updates (Sparkle)", "自动更新（Sparkle）")) {
                if store.updater.isAvailable {
                    Toggle(tr(store.isZH, "Automatically check for updates", "自动检查更新"), isOn: Binding(
                        get: { store.updater.automaticallyChecksForUpdates },
                        set: { store.updater.automaticallyChecksForUpdates = $0 }
                    ))
                    Button(tr(store.isZH, "Check for Updates Now…", "立即检查更新…")) {
                        store.updater.checkForUpdates()
                    }
                    .disabled(!store.updater.canCheckForUpdates)
                } else {
                    Text(tr(store.isZH, "Sparkle updater activates automatically in packaged Aria2Flow.app releases. You can also update via Homebrew Cask.", "Sparkle 自动更新会在打包后的 Aria2Flow.app 发布版中自动启用，也支持通过 Homebrew Cask 更新。"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Homebrew Cask") {
                Text("brew upgrade --cask aria2flow")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

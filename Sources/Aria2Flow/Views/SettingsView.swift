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
                    Label(tr(store.isZH, "Downloads", "下载选项"), systemImage: "slider.horizontal.3")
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
        .frame(width: 640, height: 500)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var store: AppStore
    @State private var isDefaultMagnet: Bool = false
    @State private var launchAtLogin: Bool = false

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

            Section {
                Toggle(
                    tr(store.isZH, "Keep running in menu bar when window is closed", "关闭主窗口后仅在菜单栏运行"),
                    isOn: $store.keepRunningInMenuBar
                )
                Toggle(
                    tr(store.isZH, "Start silently in menu bar (hide main window on launch)", "启动时隐藏主窗口，仅在菜单栏运行"),
                    isOn: $store.startHiddenInMenuBar
                )
                .disabled(!store.keepRunningInMenuBar)
                Toggle(
                    tr(store.isZH, "Show live download speed on Dock icon", "在程序坞图标上显示实时下载速度"),
                    isOn: $store.showDockIconSpeed
                )
                Toggle(
                    tr(store.isZH, "Launch Aria2Flow at login", "登录 macOS 时自动启动"),
                    isOn: Binding(
                        get: { launchAtLogin },
                        set: { newValue in
                            launchAtLogin = store.setLaunchAtLogin(newValue)
                        }
                    )
                )
            } header: {
                Text(tr(store.isZH, "Window & Menu Bar", "窗口与菜单栏"))
            } footer: {
                Text(tr(
                    store.isZH,
                    "When enabled, closing the main window hides the Dock icon and keeps Aria2Flow active in the menu bar. Disable to quit when closing the main window.",
                    "开启后，关闭主窗口将隐藏程序坞图标，仅保留菜单栏图标继续运行。关闭此项后，关闭主窗口将直接退出应用。"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle(
                    tr(store.isZH, "Stop seeding torrents at 100% (mark as Completed)", "种子下载完成（100%）后停止做种并标记为已完成"),
                    isOn: $store.stopSeedingOnComplete
                )
            } header: {
                Text(tr(store.isZH, "BitTorrent", "BitTorrent 种子"))
            } footer: {
                Text(tr(
                    store.isZH,
                    "Enabled by default. BitTorrent tasks stop seeding once they reach 100% and are marked as Completed. Turn off to continue seeding according to aria2's seed ratio and seed time settings.",
                    "默认开启。种子任务达到 100% 后自动停止做种并标记为已完成；关闭后将按 aria2 的做种分享率与做种时间继续做种。"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(tr(store.isZH, "System & Notifications", "系统集成与通知")) {
                Toggle(tr(store.isZH, "Notify when new downloads start", "新任务开始下载时发送通知"), isOn: $store.notifyOnDownloadStart)
                Toggle(tr(store.isZH, "Notify when downloads complete", "下载完成时发送系统通知"), isOn: $store.enableNotifications)

                LabeledContent(tr(store.isZH, "Magnet Links (magnet:)", "磁力链接（magnet:）")) {
                    if isDefaultMagnet {
                        Label(tr(store.isZH, "Default Handler", "已设为默认"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(FlowPalette.success)
                    } else {
                        Button(tr(store.isZH, "Set as Default", "设为默认应用")) {
                            Task {
                                if await store.registerAsDefaultMagnetHandler() {
                                    isDefaultMagnet = store.isDefaultMagnetHandler()
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section(tr(store.isZH, "Servers", "服务器")) {
                HStack {
                    Text("\(store.profiles.count) \(tr(store.isZH, "configured server(s)", "个已配置服务器"))")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr(store.isZH, "Edit Current Server…", "编辑当前服务器…")) {
                        Aria2FlowAppDelegate.shared?.showMainWindow()
                        store.openEditServerEditor(store.selectedProfile)
                    }
                    Button(tr(store.isZH, "Add Server…", "添加服务器…")) {
                        Aria2FlowAppDelegate.shared?.showMainWindow()
                        store.openNewServerEditor()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            isDefaultMagnet = store.isDefaultMagnetHandler()
            launchAtLogin = store.isLaunchAtLoginEnabled()
        }
    }
}

// MARK: - Human-Friendly aria2 Options Tab

private enum OptionsViewTier: String, CaseIterable, Identifiable {
    case essentials
    case advanced

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .essentials: return tr(zh, "Essentials", "常用")
        case .advanced: return tr(zh, "Advanced", "高级")
        }
    }
}

private enum SpeedLimitUnit: String, CaseIterable, Identifiable {
    case kbps = "K"
    case mbps = "M"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kbps: return "KB/s"
        case .mbps: return "MB/s"
        }
    }
}

private struct GlobalOptionsSettingsTab: View {
    @Bindable var store: AppStore
    @State private var tier: OptionsViewTier = .essentials
    @State private var searchText: String = ""
    @State private var draftValues: [String: String] = [:]
    @State private var customOptionKey: String = ""
    @State private var customOptionValue: String = ""
    @State private var isFetchingTrackers: Bool = false
    @State private var isSaving: Bool = false

    private var pendingChanges: [String: String] {
        var delta: [String: String] = [:]
        for (k, v) in draftValues {
            let original = store.globalOptions[k] ?? ""
            if original == v { continue }
            if k.hasSuffix("-limit"),
               let origBytes = Self.normalizedSpeedBytes(original),
               let draftBytes = Self.normalizedSpeedBytes(v),
               origBytes == draftBytes {
                continue
            }
            delta[k] = v
        }
        return delta
    }

    private static func normalizedSpeedBytes(_ raw: String) -> Int64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed.isEmpty || trimmed == "0" { return 0 }
        if trimmed.hasSuffix("M"), let val = Int64(trimmed.dropLast()), val >= 0 {
            let (bytes, overflow) = val.multipliedReportingOverflow(by: 1_048_576)
            return overflow ? nil : bytes
        }
        if trimmed.hasSuffix("K"), let val = Int64(trimmed.dropLast()), val >= 0 {
            let (bytes, overflow) = val.multipliedReportingOverflow(by: 1024)
            return overflow ? nil : bytes
        }
        guard let val = Int64(trimmed), val >= 0 else { return nil }
        return val
    }

    private var hasUnsavedChanges: Bool {
        !pendingChanges.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: Essentials / Advanced switcher + optional Search + Reload
            HStack(spacing: 10) {
                SlidingPillControl(
                    items: OptionsViewTier.allCases,
                    selection: $tier,
                    title: { $0.title(zh: store.isZH) }
                )
                .frame(width: 180)

                if tier == .advanced {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                        TextField(tr(store.isZH, "Search options…", "搜索选项…"), text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FlowPalette.hairline, lineWidth: 0.65))
                } else {
                    Spacer()
                }

                QuietIconButton(
                    systemImage: "arrow.clockwise",
                    helpText: tr(store.isZH, "Reload from Server", "从服务器重新加载")
                ) {
                    reloadOptions()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().opacity(0.6)

            if store.isLoadingGlobalOptions && draftValues.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(tr(store.isZH, "Loading server settings…", "正在加载服务器设置…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .error = store.connectionState, draftValues.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(tr(store.isZH, "Connect to a server to adjust download settings.", "连接服务器后即可调整下载设置。"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button(tr(store.isZH, "Reload", "重试")) {
                        reloadOptions()
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tier == .essentials {
                essentialsForm
            } else {
                advancedForm
            }

            Divider().opacity(0.6)

            // Clean footer with unsaved indicator, Revert, and Save
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(hasUnsavedChanges ? FlowPalette.warning : FlowPalette.success)
                        .frame(width: 6.5, height: 6.5)
                    Text(
                        hasUnsavedChanges
                            ? tr(store.isZH, "\(pendingChanges.count) unsaved change(s) · \(store.selectedProfile.name)", "\(pendingChanges.count) 项未保存修改 · \(store.selectedProfile.name)")
                            : tr(store.isZH, "Synced with \(store.selectedProfile.name)", "已与「\(store.selectedProfile.name)」同步")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if hasUnsavedChanges {
                    Button(tr(store.isZH, "Revert", "还原")) {
                        withAnimation(FlowMotion.snappy) {
                            draftValues = store.globalOptions
                        }
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    applyChanges()
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(tr(store.isZH, "Save Changes", "保存更改"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!hasUnsavedChanges || isSaving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .onAppear {
            reloadOptions()
        }
        .onChange(of: store.selectedServerID) { _, _ in
            draftValues = [:]
            reloadOptions()
        }
    }

    // MARK: - Essentials Form (Human-First)

    private var essentialsForm: some View {
        Form {
            Section(tr(store.isZH, "Storage", "存储")) {
                LabeledContent(tr(store.isZH, "Download Folder", "默认下载目录")) {
                    TextField("", text: stringBinding(for: "dir"), prompt: Text(tr(store.isZH, "~/Downloads", "~/Downloads")))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 280)
                }

                Toggle(
                    tr(store.isZH, "Resume incomplete downloads", "断点续传未完成的文件"),
                    isOn: boolBinding(for: "continue")
                )
            }

            Section(tr(store.isZH, "Speed Limits", "速度限制")) {
                SpeedLimitRow(
                    title: tr(store.isZH, "Global Download Limit", "全局下载限速"),
                    zh: store.isZH,
                    rawValue: stringBinding(for: "max-overall-download-limit")
                )
                SpeedLimitRow(
                    title: tr(store.isZH, "Global Upload Limit", "全局上传限速"),
                    zh: store.isZH,
                    rawValue: stringBinding(for: "max-overall-upload-limit")
                )
                SpeedLimitRow(
                    title: tr(store.isZH, "Per-Download Limit", "单任务下载限速"),
                    zh: store.isZH,
                    rawValue: stringBinding(for: "max-download-limit")
                )
            }

            Section(tr(store.isZH, "Connections", "连接数")) {
                StepperRow(
                    title: tr(store.isZH, "Simultaneous Downloads", "同时下载任务数"),
                    value: intBinding(for: "max-concurrent-downloads", fallback: 5),
                    range: 1...32
                )
                StepperRow(
                    title: tr(store.isZH, "Connections per File", "单文件分段连接数"),
                    value: intBinding(for: "split", fallback: 5),
                    range: 1...32
                )
                StepperRow(
                    title: tr(store.isZH, "Connections per Server", "单服务器最大连接数"),
                    value: intBinding(for: "max-connection-per-server", fallback: 5),
                    range: 1...16
                )
            }

            Section(tr(store.isZH, "Network & BitTorrent", "网络与 BitTorrent")) {
                Toggle(
                    tr(store.isZH, "Stop seeding torrents at 100% (mark as Completed)", "种子达到 100% 后停止做种（标记为已完成）"),
                    isOn: $store.stopSeedingOnComplete
                )

                LabeledContent(tr(store.isZH, "Download Proxy", "下载代理")) {
                    TextField("", text: stringBinding(for: "all-proxy"), prompt: Text(tr(store.isZH, "None (e.g. http://127.0.0.1:7890)", "无（如 http://127.0.0.1:7890）")))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 280)
                }

                LabeledContent(tr(store.isZH, "Public BitTorrent Trackers", "公开 BitTorrent Tracker")) {
                    HStack(spacing: 8) {
                        let count = trackerCount
                        Text(count > 0
                             ? tr(store.isZH, "\(count) active", "\(count) 条已配置")
                             : tr(store.isZH, "None", "未配置"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Button {
                            fetchTrackers()
                        } label: {
                            if isFetchingTrackers {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text(tr(store.isZH, "Update List", "拉取最新"))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingTrackers)

                        trackerFilterMenu

                        if count > 0 {
                            Button(tr(store.isZH, "Clear", "清空")) {
                                draftValues["bt-tracker"] = ""
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Advanced Form (Grouped by Category)

    private var advancedForm: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = Aria2OptionCatalog.all.filter { def in
            guard def.supportsGlobalChange else { return false }
            if query.isEmpty { return true }
            return def.key.lowercased().contains(query)
                || def.titleEN.lowercased().contains(query)
                || def.titleZH.lowercased().contains(query)
                || def.summaryEN.lowercased().contains(query)
                || def.summaryZH.lowercased().contains(query)
        }

        return Form {
            ForEach(Aria2OptionCategory.allCases, id: \.self) { category in
                let items = matching.filter { $0.category == category }
                if !items.isEmpty {
                    Section(categoryTitle(category)) {
                        ForEach(items) { def in
                            advancedOptionRow(def)
                        }
                    }
                }
            }

            Section(tr(store.isZH, "Custom aria2 Option", "自定义任意 aria2 参数")) {
                HStack(spacing: 8) {
                    TextField(tr(store.isZH, "Option key (e.g. bt-exclude-tracker)", "参数名（如 bt-exclude-tracker）"), text: $customOptionKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospaced())
                    TextField(tr(store.isZH, "Value", "参数值"), text: $customOptionValue)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospaced())
                        .frame(width: 150)
                    Button(tr(store.isZH, "Stage", "暂存")) {
                        let k = customOptionKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !k.isEmpty else { return }
                        draftValues[k] = customOptionValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        customOptionKey = ""
                        customOptionValue = ""
                    }
                    .buttonStyle(.bordered)
                    .disabled(customOptionKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                let customStagedKeys = draftValues.keys
                    .filter { Aria2OptionCatalog.definition(for: $0) == nil && draftValues[$0] != (store.globalOptions[$0] ?? "") }
                    .sorted()
                ForEach(customStagedKeys, id: \.self) { key in
                    LabeledContent(key) {
                        HStack(spacing: 6) {
                            Text(draftValues[key] ?? "")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Button {
                                draftValues.removeValue(forKey: key)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var trackerFilterMenu: some View {
        Menu {
            Section(tr(store.isZH, "Tracker List Source", "Tracker 列表来源")) {
                ForEach(TrackerListSource.allCases) { source in
                    Button {
                        store.trackerSourceKey = source.key
                    } label: {
                        if store.trackerSourceKey == source.key {
                            Label(source.title(zh: store.isZH), systemImage: "checkmark")
                        } else {
                            Text(source.title(zh: store.isZH))
                        }
                    }
                }
            }

            Divider()

            Section(tr(store.isZH, "Allowed Protocols", "包含协议")) {
                ForEach(TrackerProtocol.allCases) { proto in
                    Button {
                        if store.trackerProtocols.contains(proto.rawValue) {
                            if store.trackerProtocols.count > 1 {
                                store.trackerProtocols.remove(proto.rawValue)
                            }
                        } else {
                            store.trackerProtocols.insert(proto.rawValue)
                        }
                    } label: {
                        if store.trackerProtocols.contains(proto.rawValue) {
                            Label(proto.label, systemImage: "checkmark")
                        } else {
                            Text(proto.label)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .tint(.secondary)
        .help(tr(store.isZH, "Tracker Source & Protocol Filters", "选择 Tracker 来源与协议"))
    }

    @ViewBuilder
    private func advancedOptionRow(_ def: Aria2OptionDefinition) -> some View {
        if def.key == "bt-tracker" {
            LabeledContent {
                HStack(spacing: 8) {
                    Text(trackerCount > 0
                         ? tr(store.isZH, "\(trackerCount) trackers", "\(trackerCount) 条")
                         : tr(store.isZH, "None", "未配置"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button(tr(store.isZH, "Update List", "拉取最新")) { fetchTrackers() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingTrackers)
                    if trackerCount > 0 {
                        Button(tr(store.isZH, "Clear", "清空")) { draftValues["bt-tracker"] = "" }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } label: {
                optionLabel(def)
            }
        } else if def.key.hasSuffix("-limit") {
            SpeedLimitRow(
                title: store.isZH ? def.titleZH : def.titleEN,
                subtitle: store.isZH ? def.summaryZH : def.summaryEN,
                tooltip: def.key,
                zh: store.isZH,
                rawValue: stringBinding(for: def.key)
            )
        } else {
            switch def.valueKind {
            case .boolean:
                Toggle(isOn: boolBinding(for: def.key)) {
                    optionLabel(def)
                }
                .help(def.key)

            case .choice(let choices):
                LabeledContent {
                    Picker("", selection: stringBinding(for: def.key)) {
                        ForEach(choices, id: \.self) { c in
                            Text(choiceLabel(c)).tag(c)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                } label: {
                    optionLabel(def)
                }
                .help(def.key)

            case .integer:
                LabeledContent {
                    HStack(spacing: 6) {
                        TextField("", text: stringBinding(for: def.key))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .font(.callout.monospacedDigit())
                            .frame(width: 72)
                        Stepper("", value: intBinding(for: def.key, fallback: 0), in: 0...10000)
                            .labelsHidden()
                    }
                } label: {
                    optionLabel(def)
                }
                .help(def.key)

            case .text, .size:
                LabeledContent {
                    TextField("", text: stringBinding(for: def.key))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 210)
                } label: {
                    optionLabel(def)
                }
                .help(def.key)
            }
        }
    }

    private func optionLabel(_ def: Aria2OptionDefinition) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(store.isZH ? def.titleZH : def.titleEN)
                .font(.callout)
            Text(store.isZH ? def.summaryZH : def.summaryEN)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func categoryTitle(_ cat: Aria2OptionCategory) -> String {
        switch cat {
        case .general: return tr(store.isZH, "General", "通用")
        case .speedAndConnections: return tr(store.isZH, "Speed & Connections", "速度与连接")
        case .filesAndStorage: return tr(store.isZH, "Files & Storage", "文件与存储")
        case .httpAndProxy: return tr(store.isZH, "HTTP & Proxy", "HTTP 与代理")
        case .bittorrent: return "BitTorrent"
        }
    }

    private func choiceLabel(_ raw: String) -> String {
        switch raw {
        case "none": return tr(store.isZH, "None", "无")
        case "prealloc": return "prealloc"
        case "trunc": return "trunc"
        case "falloc": return "falloc"
        case "true": return tr(store.isZH, "Enabled", "开启")
        case "false": return tr(store.isZH, "Disabled", "关闭")
        case "mem": return tr(store.isZH, "In Memory", "仅内存")
        default: return raw
        }
    }

    // MARK: - Bindings & Actions

    private var trackerCount: Int {
        let raw = draftValues["bt-tracker"] ?? store.globalOptions["bt-tracker"] ?? ""
        return raw.split(separator: ",").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private func stringBinding(for key: String) -> Binding<String> {
        Binding(
            get: { draftValues[key] ?? store.globalOptions[key] ?? "" },
            set: { draftValues[key] = $0 }
        )
    }

    private func boolBinding(for key: String) -> Binding<Bool> {
        Binding(
            get: { (draftValues[key] ?? store.globalOptions[key] ?? "false").lowercased() == "true" },
            set: { draftValues[key] = $0 ? "true" : "false" }
        )
    }

    private func intBinding(for key: String, fallback: Int) -> Binding<Int> {
        Binding(
            get: { Int(draftValues[key] ?? store.globalOptions[key] ?? "") ?? fallback },
            set: { draftValues[key] = String($0) }
        )
    }

    private func reloadOptions() {
        let targetServerID = store.selectedServerID
        let snapshotBeforeReload = draftValues
        Task {
            let loaded = await store.loadGlobalOptions()
            guard loaded && store.selectedServerID == targetServerID else { return }
            if snapshotBeforeReload.isEmpty {
                draftValues = store.globalOptions
            } else {
                // Merge reloaded server values without clobbering edits made while the reload was in flight.
                for (k, serverVal) in store.globalOptions where draftValues[k] == snapshotBeforeReload[k] {
                    draftValues[k] = serverVal
                }
                for k in Array(draftValues.keys) where store.globalOptions[k] == nil && draftValues[k] == snapshotBeforeReload[k] {
                    draftValues.removeValue(forKey: k)
                }
            }
        }
    }

    private func applyChanges() {
        let delta = pendingChanges
        guard !delta.isEmpty else { return }
        let targetServerID = store.selectedServerID
        isSaving = true
        Task {
            let ok = await store.saveGlobalOptions(delta)
            if ok && store.selectedServerID == targetServerID {
                // Only sync keys that were NOT concurrently edited while the save was in flight.
                for (k, sentVal) in delta where draftValues[k] == sentVal {
                    draftValues[k] = store.globalOptions[k] ?? sentVal
                }
            }
            isSaving = false
        }
    }

    private func fetchTrackers() {
        isFetchingTrackers = true
        let source = TrackerListSource.fromKey(store.trackerSourceKey)
        let schemes = store.trackerProtocols.isEmpty ? Set(["udp", "https", "http", "ws"]) : store.trackerProtocols
        Task {
            defer { isFetchingTrackers = false }
            do {
                let list = try await TrackerListFetcher.fetch(source: source, allowedSchemes: schemes)
                draftValues["bt-tracker"] = list.joined(separator: ",")
                store.showBanner(tr(store.isZH, "Loaded \(list.count) trackers — click Save Changes", "已获取 \(list.count) 条 Tracker，点击「保存更改」生效"))
            } catch {
                store.showBanner(localizedErrorText(error, zh: store.isZH), isError: true)
            }
        }
    }
}

private struct StepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text("\(value)")
                    .font(.callout.monospacedDigit())
                    .frame(minWidth: 28, alignment: .trailing)
                Stepper("", value: $value, in: range)
                    .labelsHidden()
            }
        }
    }
}

/// Human-friendly speed limit row: converts raw aria2 byte values (`"0"`, `"10485760"`, `"500K"`)
/// into an "Unlimited" toggle or clean number + KB/s / MB/s picker.
private struct SpeedLimitRow: View {
    let title: String
    var subtitle: String? = nil
    var tooltip: String? = nil
    let zh: Bool
    @Binding var rawValue: String

    @State private var isLimited: Bool = false
    @State private var amountText: String = "10"
    @State private var unit: SpeedLimitUnit = .mbps

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if isLimited {
                    TextField("", text: Binding(
                        get: { amountText },
                        set: { newValue in
                            amountText = newValue
                            pushToRaw()
                        }
                    ))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .font(.callout.monospacedDigit())
                        .frame(width: 68)

                    Picker("", selection: Binding(
                        get: { unit },
                        set: { newUnit in
                            unit = newUnit
                            pushToRaw()
                        }
                    )) {
                        ForEach(SpeedLimitUnit.allCases) { u in
                            Text(u.label).tag(u)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 78)
                } else {
                    Text(tr(zh, "Unlimited", "不限速"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Toggle("", isOn: Binding(
                    get: { isLimited },
                    set: { limited in
                        isLimited = limited
                        if limited {
                            if amountText.isEmpty || amountText == "0" {
                                amountText = "10"
                                unit = .mbps
                            }
                            pushToRaw()
                        } else {
                            rawValue = "0"
                        }
                    }
                ))
                .labelsHidden()
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .help(tooltip ?? "")
        .onAppear { syncFromRaw(rawValue) }
        .onChange(of: rawValue) { _, newValue in
            syncFromRaw(newValue)
        }
    }

    private func syncFromRaw(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed.isEmpty || trimmed == "0" {
            isLimited = false
            return
        }
        isLimited = true
        if trimmed.hasSuffix("M"), let val = Int(trimmed.dropLast()), val > 0 {
            amountText = "\(val)"
            unit = .mbps
        } else if trimmed.hasSuffix("K"), let val = Int(trimmed.dropLast()), val > 0 {
            amountText = "\(val)"
            unit = .kbps
        } else if let bytes = Int64(trimmed), bytes > 0 {
            if bytes >= 1_048_576 && bytes % 1_048_576 == 0 {
                amountText = "\(bytes / 1_048_576)"
                unit = .mbps
            } else {
                amountText = "\(max(1, bytes / 1024))"
                unit = .kbps
            }
        }
    }

    private func pushToRaw() {
        let digits = amountText.filter(\.isNumber)
        guard let num = Int64(digits), num > 0 else {
            return
        }
        // Prevent Int64 byte overflow in aria2 / pendingChanges
        let maxAllowed: Int64 = (unit == .mbps) ? (Int64.max / 1_048_576) : (Int64.max / 1024)
        let clamped = min(num, maxAllowed)
        if clamped != num {
            amountText = "\(clamped)"
        }
        rawValue = "\(clamped)\(unit.rawValue)"
    }
}

private struct LocalDaemonSettingsTab: View {
    @Bindable var store: AppStore
    @State private var showLogsSheet: Bool = false

    var body: some View {
        Form {
            Section(tr(store.isZH, "Local aria2c Daemon", "本地 aria2c 守护进程")) {
                Toggle(tr(store.isZH, "Auto-start local aria2c when launching Aria2Flow", "启动 Aria2Flow 时自动运行本地 aria2c"), isOn: $store.autoStartLocalDaemon)
                Toggle(tr(store.isZH, "Stop local aria2c when quitting Aria2Flow", "退出 Aria2Flow 时自动停止本地 aria2c"), isOn: $store.autoStopLocalDaemonOnQuit)

                TextField(tr(store.isZH, "Custom aria2c Path (optional)", "自定义 aria2c 路径（可选）"), text: $store.customAria2cPath, prompt: Text("/opt/homebrew/bin/aria2c"))
                    .font(.body.monospaced())

                if let status = store.localDaemonStatus {
                    LabeledContent(tr(store.isZH, "Detected Binary", "检测到的程序")) {
                        HStack(spacing: 8) {
                            let isBundled = status.binaryPath?.contains(".app/Contents/") == true
                            Text(
                                isBundled
                                    ? tr(store.isZH, "Built-in aria2c (Aria2Flow.app)", "内置 aria2c 引擎（开箱即用）")
                                    : (status.binaryPath ?? tr(store.isZH, "Not installed", "未安装本地引擎"))
                            )
                                .font(.caption.monospaced())
                                .foregroundStyle(status.binaryPath == nil ? .secondary : (isBundled ? FlowPalette.success : .secondary))

                            if status.binaryPath == nil {
                                Button(tr(store.isZH, "Copy Homebrew Command", "复制安装命令")) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString("brew install aria2", forType: .string)
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    LabeledContent(tr(store.isZH, "Status", "运行状态")) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(status.isRunning ? FlowPalette.success : Color.secondary)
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

            Section(tr(store.isZH, "Logs & Configuration", "日志与配置")) {
                HStack {
                    Button(tr(store.isZH, "View Logs & aria2.conf…", "查看日志与 aria2.conf…")) {
                        showLogsSheet = true
                    }
                    if let status = store.localDaemonStatus {
                        Button(tr(store.isZH, "Open Support Folder", "打开配置目录")) {
                            NSWorkspace.shared.open(status.configFileURL.deletingLastPathComponent())
                        }
                    }
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            Task { await store.refreshLocalDaemonStatus() }
        }
        .onChange(of: store.customAria2cPath) { _, _ in
            Task { await store.refreshLocalDaemonStatus() }
        }
        .sheet(isPresented: $showLogsSheet) {
            ActivityLogSheet(store: store)
        }
    }
}

private struct UpdatesSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section(tr(store.isZH, "Software Updates", "软件更新")) {
                LabeledContent(tr(store.isZH, "Current Version", "当前版本")) {
                    Text("v\(store.updater.currentVersion)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if store.updater.isAvailable {
                    Toggle(tr(store.isZH, "Automatically check for updates", "自动检查更新"), isOn: Binding(
                        get: { store.updater.automaticallyChecksForUpdates },
                        set: { store.updater.automaticallyChecksForUpdates = $0 }
                    ))
                }

                HStack(spacing: 10) {
                    Button(tr(store.isZH, "Check for Updates…", "检查更新…")) {
                        store.updater.checkForUpdates(isZH: store.isZH)
                    }
                    .disabled(!store.updater.canCheckForUpdates)

                    if store.updater.isCheckingFallback {
                        ProgressView().controlSize(.small)
                    } else if let msg = store.updater.fallbackStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(tr(store.isZH, "Homebrew Cask", "Homebrew 安装")) {
                Text("brew upgrade --cask aria2flow")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

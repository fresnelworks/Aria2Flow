import Aria2Core
import SwiftUI

private enum ServerConfigMode: String, CaseIterable, Identifiable {
    case autoDetect
    case manual

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .autoDetect: return tr(zh, "Auto Detect", "自动检测")
        case .manual: return tr(zh, "Manual", "手动配置")
        }
    }
}

struct ServerEditorSheet: View {
    @Bindable var store: AppStore
    let context: ServerEditorContext
    @Environment(\.dismiss) private var dismiss

    @State private var configMode: ServerConfigMode = .autoDetect

    @State private var name: String = ""
    @State private var rpcURLString: String = ""
    @State private var transport: TransportPreference = .auto
    @State private var rpcSecret: String = ""
    @State private var revealSecret: Bool = false

    @State private var proxyAuthKind: ProxyAuthKind = .none
    @State private var proxyUsername: String = ""
    @State private var proxyPasswordOrToken: String = ""
    @State private var customHeaders: [HTTPHeaderPair] = []

    @State private var tlsMode: String = "systemTrust"
    @State private var pinnedFingerprint: String = ""
    @State private var defaultDownloadDir: String = ""
    @State private var localMountPath: String = ""
    @State private var isLocalManaged: Bool = false
    @State private var refreshIntervalSeconds: Double = 1.0
    @State private var timeoutSeconds: Double = 8.0
    @State private var hideMetadata: Bool = true

    @State private var isTesting: Bool = false
    @State private var testStatusText: String?
    @State private var testSucceeded: Bool = false
    @State private var lastDiagnostics: ConnectionDiagnostics?
    @State private var testTask: Task<Void, Never>?
    @State private var testGeneration: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            // Header + Auto Detect / Manual switcher
            HStack(spacing: 12) {
                Text(context.isNew
                     ? tr(store.isZH, "Add Server", "添加服务器")
                     : tr(store.isZH, "Edit Server", "编辑服务器"))
                    .font(.headline)

                Spacer()

                SlidingPillControl(
                    items: ServerConfigMode.allCases,
                    selection: $configMode,
                    title: { $0.title(zh: store.isZH) }
                )
                .frame(width: 210)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider().opacity(0.6)

            Group {
                if configMode == .autoDetect {
                    autoDetectForm
                } else {
                    manualForm
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.6)

            footerBar
        }
        .frame(width: 560, height: 520)
        .onAppear {
            loadInitialState()
        }
        .onDisappear {
            testTask?.cancel()
            testTask = nil
        }
        .onChange(of: rpcSecret) { _, _ in invalidateInFlightTest() }
        .onChange(of: proxyAuthKind) { _, _ in invalidateInFlightTest() }
        .onChange(of: proxyUsername) { _, _ in invalidateInFlightTest() }
        .onChange(of: proxyPasswordOrToken) { _, _ in invalidateInFlightTest() }
        .onChange(of: customHeaders) { _, _ in invalidateInFlightTest() }
        .onChange(of: tlsMode) { _, _ in invalidateInFlightTest() }
        .onChange(of: pinnedFingerprint) { _, _ in invalidateInFlightTest() }
        .onChange(of: transport) { _, _ in invalidateInFlightTest() }
        .onChange(of: configMode) { _, _ in invalidateInFlightTest() }
    }

    // MARK: - Auto Detect Mode (Default)

    private var autoDetectForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr(store.isZH, "Server Address", "服务器地址"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    TextField(
                        tr(store.isZH, "https://aria2.example.com/jsonrpc, wss://…, or host:6800", "https://aria2.example.com/jsonrpc、wss://… 或 host:6800"),
                        text: $rpcURLString
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5).monospaced())
                    .onChange(of: rpcURLString) { _, newValue in
                        applySmartExtraction(from: newValue)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(tr(store.isZH, "RPC Secret / Passphrase (Optional)", "RPC 密钥 / 密码（可选）"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        if revealSecret {
                            TextField(tr(store.isZH, "Leave empty if server has no secret", "如未设置密钥可留空"), text: $rpcSecret)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5).monospaced())
                        } else {
                            SecureField(tr(store.isZH, "Leave empty if server has no secret", "如未设置密钥可留空"), text: $rpcSecret)
                                .textFieldStyle(.roundedBorder)
                        }
                        QuietIconButton(
                            systemImage: revealSecret ? "eye.slash" : "eye",
                            helpText: tr(store.isZH, "Show / Hide Secret", "显示 / 隐藏密钥")
                        ) {
                            revealSecret.toggle()
                        }
                    }
                }

                // Live auto-detected parameters preview card
                FlowCard(padding: 11) {
                    HStack {
                        Text(tr(store.isZH, "AUTO-DETECTED PARAMETERS", "自动识别的参数"))
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button(tr(store.isZH, "Customize in Manual…", "手动调整…")) {
                            withAnimation(FlowMotion.smooth) {
                                configMode = .manual
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }

                    let parsed = RPCURLBuilder.parseSmartInput(rpcURLString)
                    detectedRow(
                        tr(store.isZH, "Name", "名称"),
                        name.isEmpty ? (parsed?.suggestedName ?? "—") : name
                    )
                    detectedRow(
                        tr(store.isZH, "Endpoint", "接口地址"),
                        lastDiagnostics?.resolvedRPCURL ?? parsed?.cleanRPCURL ?? "—"
                    )
                    detectedRow(
                        tr(store.isZH, "Transport", "传输协议"),
                        lastDiagnostics.map { "\($0.transport.rawValue) \(tr(store.isZH, "(verified)", "（已验证）"))" }
                            ?? tr(store.isZH, "Auto (WSS → HTTPS / WS → HTTP)", "自动探测 (WSS → HTTPS / WS → HTTP)")
                    )
                    if proxyAuthKind != .none {
                        detectedRow(
                            tr(store.isZH, "Proxy Auth", "代理认证"),
                            proxyAuthKind == .basic ? "Basic (\(proxyUsername))" : proxyAuthKind.rawValue
                        )
                    }
                    if !defaultDownloadDir.isEmpty {
                        detectedRow(tr(store.isZH, "Download Dir", "下载目录"), defaultDownloadDir)
                    }
                }
            }
            .padding(18)
        }
    }

    private func detectedRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5).monospaced())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
    }

    // MARK: - Manual Mode (Full Power-User Form)

    private var manualForm: some View {
        Form {
            Section(tr(store.isZH, "Connection", "连接设置")) {
                TextField(tr(store.isZH, "Name", "名称"), text: $name, prompt: Text("Home NAS"))
                TextField(tr(store.isZH, "RPC URL", "RPC 地址"), text: $rpcURLString, prompt: Text("https://aria2.example.com/jsonrpc"))
                    .font(.body.monospaced())
                    .onChange(of: rpcURLString) { _, newValue in
                        applySmartExtraction(from: newValue)
                    }

                Picker(tr(store.isZH, "Transport", "传输协议"), selection: $transport) {
                    Text(tr(store.isZH, "Auto", "自动")).tag(TransportPreference.auto)
                    Text("HTTP / HTTPS").tag(TransportPreference.http)
                    Text("WebSocket").tag(TransportPreference.webSocket)
                }
                .pickerStyle(.segmented)

                HStack {
                    if revealSecret {
                        TextField(tr(store.isZH, "RPC Secret (Passphrase)", "RPC 密钥 / 密码"), text: $rpcSecret)
                            .font(.body.monospaced())
                    } else {
                        SecureField(tr(store.isZH, "RPC Secret (Passphrase)", "RPC 密钥 / 密码"), text: $rpcSecret)
                    }
                    Button {
                        revealSecret.toggle()
                    } label: {
                        Image(systemName: revealSecret ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text(
                    HybridSecretStore.activeStorageKind == .keychain
                        ? tr(store.isZH, "Stored securely in macOS Keychain and sent in JSON-RPC params (special characters fully supported).", "密钥安全保存在 macOS 钥匙串中，并通过 JSON-RPC 参数传递（完整支持特殊字符）。")
                        : tr(store.isZH, "Stored locally in a private 0600 credentials file (no Keychain prompts on ad-hoc builds) and sent in JSON-RPC params.", "密钥保存在仅当前用户可读的本地 0600 凭据文件中（自签/开源版无钥匙串弹窗），并通过 JSON-RPC 参数传递。")
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(tr(store.isZH, "Reverse Proxy Authentication (Optional)", "反向代理认证（可选）")) {
                Picker(tr(store.isZH, "Proxy Auth", "代理认证方式"), selection: $proxyAuthKind) {
                    Text(tr(store.isZH, "None", "无")).tag(ProxyAuthKind.none)
                    Text("HTTP Basic Auth").tag(ProxyAuthKind.basic)
                    Text("Bearer Token").tag(ProxyAuthKind.bearer)
                    Text(tr(store.isZH, "Custom Headers", "自定义请求头")).tag(ProxyAuthKind.customHeaders)
                }

                if proxyAuthKind == .basic {
                    TextField(tr(store.isZH, "Username", "用户名"), text: $proxyUsername)
                    SecureField(tr(store.isZH, "Password", "密码"), text: $proxyPasswordOrToken)
                } else if proxyAuthKind == .bearer {
                    SecureField(tr(store.isZH, "Bearer Token", "Bearer 令牌"), text: $proxyPasswordOrToken)
                } else if proxyAuthKind == .customHeaders {
                    ForEach($customHeaders) { $header in
                        HStack(spacing: 6) {
                            TextField(tr(store.isZH, "Header Name", "请求头名称"), text: $header.name)
                                .font(.caption.monospaced())
                            TextField(tr(store.isZH, "Value", "值"), text: $header.value)
                                .font(.caption.monospaced())
                            Button {
                                customHeaders.removeAll { $0.id == header.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(FlowPalette.danger)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button {
                        customHeaders.append(HTTPHeaderPair(name: "CF-Access-Client-Id", value: ""))
                    } label: {
                        Label(tr(store.isZH, "Add Header", "添加请求头"), systemImage: "plus")
                    }
                    .font(.caption)
                }
            }

            Section(tr(store.isZH, "TLS & Download Paths", "TLS 证书与路径映射")) {
                Picker(tr(store.isZH, "TLS Certificate", "TLS 证书策略"), selection: $tlsMode) {
                    Text(tr(store.isZH, "System Trust (Recommended)", "系统默认信任（推荐）")).tag("systemTrust")
                    Text(tr(store.isZH, "Pin Leaf Cert SHA-256", "固定证书 SHA-256 指纹")).tag("pinnedSHA256")
                    Text(tr(store.isZH, "Allow Self-Signed (LAN only)", "允许自签名证书（仅局域网）")).tag("allowSelfSigned")
                }

                if tlsMode == "pinnedSHA256" {
                    TextField(tr(store.isZH, "SHA-256 Fingerprint", "SHA-256 指纹"), text: $pinnedFingerprint, prompt: Text("ab:cd:ef:..."))
                        .font(.caption.monospaced())
                }

                TextField(tr(store.isZH, "Default Server Download Dir", "服务器默认下载目录"), text: $defaultDownloadDir, prompt: Text("/mnt/pool1/media/aria2"))
                TextField(tr(store.isZH, "Local Mount Path (for Finder)", "本地挂载路径（用于在访达中打开）"), text: $localMountPath, prompt: Text("/Volumes/Media/aria2"))

                HStack {
                    Stepper(
                        tr(store.isZH, "Refresh: \(String(format: "%.1fs", refreshIntervalSeconds))", "刷新间隔：\(String(format: "%.1f秒", refreshIntervalSeconds))"),
                        value: $refreshIntervalSeconds,
                        in: 0.5...10.0,
                        step: 0.5
                    )
                    Spacer()
                    Toggle(tr(store.isZH, "Hide BT metadata rows", "隐藏磁力元数据行"), isOn: $hideMetadata)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Footer

    private var footerBar: some View {
        VStack(spacing: 8) {
            if let testStatusText {
                HStack(spacing: 6) {
                    Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    Text(testStatusText)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(testSucceeded ? FlowPalette.success : FlowPalette.danger)
            }

            HStack {
                Button {
                    runDetectionOrTest(saveOnSuccess: false)
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(configMode == .autoDetect
                             ? tr(store.isZH, "Detect & Test", "检测并测试")
                             : tr(store.isZH, "Test Connection", "测试连接"))
                    }
                }
                .disabled(isTesting || rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button(tr(store.isZH, "Cancel", "取消")) {
                    testTask?.cancel()
                    testTask = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    if configMode == .autoDetect && lastDiagnostics == nil {
                        runDetectionOrTest(saveOnSuccess: true)
                    } else {
                        let (profile, secrets) = buildDraft(using: lastDiagnostics)
                        do {
                            _ = try RPCURLBuilder.build(from: profile.rpcURLString)
                        } catch {
                            testSucceeded = false
                            testStatusText = localizedErrorText(error, zh: store.isZH)
                            return
                        }
                        if store.saveServer(profile, secrets: secrets) {
                            dismiss()
                        } else {
                            testSucceeded = false
                            testStatusText = store.bannerMessage
                                ?? tr(store.isZH, "Failed to save server configuration.", "保存服务器配置失败。")
                        }
                    }
                } label: {
                    Text(configMode == .autoDetect && lastDiagnostics == nil
                         ? tr(store.isZH, "Detect & Save", "检测并保存")
                         : tr(store.isZH, "Save", "保存"))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isTesting || rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers

    private func loadInitialState() {
        let p = context.profile
        let s = context.secrets
        name = p.name
        rpcURLString = p.rpcURLString
        transport = p.transport
        rpcSecret = s.rpcSecret
        proxyAuthKind = p.proxyAuthKind
        proxyUsername = p.proxyUsername
        proxyPasswordOrToken = s.proxyPasswordOrToken
        customHeaders = s.customHeaders
        switch p.tlsPolicy {
        case .systemTrust:
            tlsMode = "systemTrust"
        case .allowSelfSigned:
            tlsMode = "allowSelfSigned"
        case .pinnedSHA256(let fp):
            tlsMode = "pinnedSHA256"
            pinnedFingerprint = fp
        }
        defaultDownloadDir = p.defaultDownloadDir
        localMountPath = p.localMountPath
        isLocalManaged = p.isLocalManaged
        refreshIntervalSeconds = p.refreshIntervalSeconds
        timeoutSeconds = p.timeoutSeconds
        hideMetadata = p.hideMetadata

        // Default to Auto Detect for new servers (or default-transport simple profiles);
        // open in Manual if editing custom transport, proxy, TLS, mount path, or polling settings.
        let hasAdvancedConfig = !context.isNew && (
            p.transport != .auto
                || p.proxyAuthKind != .none
                || p.tlsPolicy != .systemTrust
                || !p.localMountPath.isEmpty
                || p.refreshIntervalSeconds != 1.0
                || !p.hideMetadata
        )
        configMode = hasAdvancedConfig ? .manual : .autoDetect
    }

    private func invalidateInFlightTest() {
        testGeneration += 1
        if testTask != nil {
            testTask?.cancel()
            testTask = nil
            isTesting = false
        }
        lastDiagnostics = nil
        testStatusText = nil
    }

    private func applySmartExtraction(from raw: String) {
        // Ignore programmatic URL fill triggered by successful Detect & Test
        if let resolved = lastDiagnostics?.resolvedRPCURL, raw == resolved {
            return
        }
        invalidateInFlightTest()
        guard let parsed = RPCURLBuilder.parseSmartInput(raw) else { return }

        // In Manual mode (or whenever pasting remote credentials without a scheme), keep the explicit
        // cleaned HTTPS/WSS endpoint so RPCURLBuilder.build never silently downgrades to plaintext HTTP.
        let hostLower = parsed.suggestedName.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let isLoopback = hostLower == "localhost" || hostLower == "127.0.0.1" || hostLower == "::1"
        let replacementURL = (configMode == .autoDetect && isLoopback) ? parsed.cleanAddress : parsed.cleanRPCURL

        if let secret = parsed.extractedRPCSecret {
            rpcSecret = secret
            rpcURLString = replacementURL
        } else if let user = parsed.extractedBasicUsername {
            proxyAuthKind = .basic
            proxyUsername = user
            if let pass = parsed.extractedBasicPassword {
                proxyPasswordOrToken = pass
            }
            rpcURLString = replacementURL
        }
    }

    private func buildDraft(using diag: ConnectionDiagnostics? = nil) -> (ServerProfile, ServerSecrets) {
        let policy: TLSPolicy
        switch tlsMode {
        case "allowSelfSigned":
            policy = .allowSelfSigned
        case "pinnedSHA256":
            policy = .pinnedSHA256(pinnedFingerprint.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            policy = .systemTrust
        }

        var rawURL = rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        var effectiveSecret = rpcSecret
        var effectiveProxyKind = proxyAuthKind
        var effectiveProxyUser = proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        var effectiveProxyPass = proxyPasswordOrToken

        if let parsed = RPCURLBuilder.parseSmartInput(rawURL) {
            let hostLower = parsed.suggestedName.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let isLoopback = hostLower == "localhost" || hostLower == "127.0.0.1" || hostLower == "::1"
            let replacementURL = (configMode == .autoDetect && isLoopback) ? parsed.cleanAddress : parsed.cleanRPCURL
            if let extracted = parsed.extractedRPCSecret {
                if effectiveSecret.isEmpty { effectiveSecret = extracted }
                rawURL = replacementURL
            } else if let user = parsed.extractedBasicUsername {
                if effectiveProxyKind == .none {
                    effectiveProxyKind = .basic
                    effectiveProxyUser = user
                    if let pass = parsed.extractedBasicPassword {
                        effectiveProxyPass = pass
                    }
                }
                rawURL = replacementURL
            } else if !parsed.hadExplicitScheme {
                // If user entered a bare remote host alongside credentials in separate fields
                // (or in Manual mode), default to HTTPS rather than letting RPCURLBuilder default to HTTP.
                let hasCredentials = !effectiveSecret.isEmpty
                    || effectiveProxyKind != .none
                    || !effectiveProxyPass.isEmpty
                    || !customHeaders.isEmpty
                if !isLoopback && (hasCredentials || configMode == .manual) {
                    rawURL = parsed.cleanRPCURL
                }
            }
        }

        let effectiveURL = diag?.resolvedRPCURL ?? rawURL
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = (try? RPCURLBuilder.build(from: effectiveURL).httpURL.host) ?? "Aria2 Server"

        let effectiveDir = defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (diag?.detectedDownloadDir ?? "")
            : defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines)

        let effectiveTransport: TransportPreference = (configMode == .autoDetect && context.isNew) ? .auto : transport

        let profile = ServerProfile(
            id: context.profile.id,
            name: trimmedName.isEmpty ? fallbackName : trimmedName,
            rpcURLString: effectiveURL,
            transport: effectiveTransport,
            proxyAuthKind: effectiveProxyKind,
            proxyUsername: effectiveProxyUser,
            tlsPolicy: policy,
            defaultDownloadDir: effectiveDir,
            localMountPath: localMountPath.trimmingCharacters(in: .whitespacesAndNewlines),
            isLocalManaged: isLocalManaged,
            refreshIntervalSeconds: refreshIntervalSeconds,
            timeoutSeconds: timeoutSeconds,
            waitingLimit: context.profile.waitingLimit,
            stoppedLimit: context.profile.stoppedLimit,
            hideMetadata: hideMetadata
        )

        let secrets = ServerSecrets(
            rpcSecret: effectiveSecret,
            proxyPasswordOrToken: effectiveProxyPass,
            customHeaders: customHeaders.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        )

        return (profile, secrets)
    }

    private func runDetectionOrTest(saveOnSuccess: Bool) {
        testTask?.cancel()
        testGeneration += 1
        let gen = testGeneration
        isTesting = true
        testStatusText = nil
        let rawAddr = rpcURLString
        let (draftProfile, draftSecrets) = buildDraft()
        let isAuto = (configMode == .autoDetect)

        testTask = Task {
            defer {
                if testGeneration == gen {
                    isTesting = false
                    testTask = nil
                }
            }
            do {
                let diag: ConnectionDiagnostics
                if isAuto {
                    diag = try await store.autoDetectServerConnection(
                        rawAddress: rawAddr,
                        profile: draftProfile,
                        secrets: draftSecrets
                    )
                } else {
                    diag = try await store.testServerConnection(
                        profile: draftProfile,
                        secrets: draftSecrets
                    )
                }

                guard !Task.isCancelled, testGeneration == gen else { return }

                lastDiagnostics = diag
                if let resolved = diag.resolvedRPCURL {
                    rpcURLString = resolved
                }
                if let dir = diag.detectedDownloadDir, defaultDownloadDir.isEmpty {
                    defaultDownloadDir = dir
                }
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let host = try? RPCURLBuilder.build(from: rpcURLString).httpURL.host {
                    name = host
                }

                testSucceeded = true
                let fallbackNote: String
                if diag.fellBackFromWebSocket {
                    let httpLabel = diag.transport.isSecure ? "HTTPS" : "HTTP"
                    let wsLabel = diag.transport.isSecure ? "WSS" : "WS"
                    fallbackNote = tr(
                        store.isZH,
                        " (\(wsLabel) unavailable; auto-fell back to \(httpLabel))",
                        "（WebSocket 不可用，已自动回退至 \(httpLabel)）"
                    )
                } else {
                    fallbackNote = ""
                }
                testStatusText = tr(
                    store.isZH,
                    "Connected via \(diag.transport.rawValue) · aria2 \(diag.version) · \(diag.latencyMs) ms\(fallbackNote)",
                    "已通过 \(diag.transport.rawValue) 连接 · aria2 \(diag.version) · \(diag.latencyMs) ms\(fallbackNote)"
                )

                if saveOnSuccess {
                    // Merge diagnostics into the frozen tested draft (never mix with concurrently-edited inputs).
                    var finalProfile = draftProfile
                    if let resolved = diag.resolvedRPCURL {
                        finalProfile.rpcURLString = resolved
                    }
                    if finalProfile.defaultDownloadDir.isEmpty, let dir = diag.detectedDownloadDir {
                        finalProfile.defaultDownloadDir = dir
                    }
                    if finalProfile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let host = try? RPCURLBuilder.build(from: finalProfile.rpcURLString).httpURL.host {
                        finalProfile.name = host
                    }
                    if store.saveServer(finalProfile, secrets: draftSecrets) {
                        dismiss()
                    } else {
                        testSucceeded = false
                        testStatusText = store.bannerMessage
                            ?? tr(store.isZH, "Failed to save server configuration.", "保存服务器配置失败。")
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, testGeneration == gen else { return }
                testSucceeded = false
                testStatusText = localizedErrorText(error, zh: store.isZH)
            }
        }
    }
}

import Aria2Core
import SwiftUI

struct ServerEditorSheet: View {
    @Bindable var store: AppStore
    let context: ServerEditorContext
    @Environment(\.dismiss) private var dismiss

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

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(context.isNew
                     ? tr(store.isZH, "Add Aria2 Server", "添加 Aria2 服务器")
                     : tr(store.isZH, "Edit Server", "编辑服务器"))
                    .font(.headline)
                Spacer()
            }
            .padding()

            Divider()

            Form {
                Section(tr(store.isZH, "Connection", "连接设置")) {
                    TextField(tr(store.isZH, "Name", "名称"), text: $name, prompt: Text("Home NAS"))
                    TextField(tr(store.isZH, "RPC URL", "RPC 地址"), text: $rpcURLString, prompt: Text("https://aria2.example.com/jsonrpc"))
                        .font(.body.monospaced())

                    Picker(tr(store.isZH, "Transport", "传输协议"), selection: $transport) {
                        ForEach(TransportPreference.allCases, id: \.self) { pref in
                            Text(store.isZH ? pref.labelZH : pref.labelEN).tag(pref)
                        }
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
                        }
                        .buttonStyle(.borderless)
                    }

                    Text(tr(store.isZH, "Stored securely in macOS Keychain and sent in JSON-RPC params (special characters fully supported).", "密钥安全保存在 macOS 钥匙串中，并通过 JSON-RPC 参数传递（完整支持特殊字符）。"))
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
                                TextField("Header Name", text: $header.name)
                                    .font(.caption.monospaced())
                                TextField("Value", text: $header.value)
                                    .font(.caption.monospaced())
                                Button {
                                    customHeaders.removeAll { $0.id == header.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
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
                        TextField("SHA-256 Fingerprint", text: $pinnedFingerprint, prompt: Text("ab:cd:ef:..."))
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

            Divider()

            VStack(spacing: 8) {
                if let testStatusText {
                    HStack(spacing: 6) {
                        Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        Text(testStatusText)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                    }
                    .foregroundStyle(testSucceeded ? .green : .red)
                }

                HStack {
                    Button {
                        runConnectionTest()
                    } label: {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tr(store.isZH, "Test Connection", "测试连接"))
                        }
                    }
                    .disabled(isTesting || rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer()

                    Button(tr(store.isZH, "Cancel", "取消")) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(tr(store.isZH, "Save", "保存")) {
                        let (profile, secrets) = buildDraft()
                        store.saveServer(profile, secrets: secrets)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
        }
        .frame(width: 580, height: 600)
        .onAppear {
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
        }
    }

    private func buildDraft() -> (ServerProfile, ServerSecrets) {
        let policy: TLSPolicy
        switch tlsMode {
        case "allowSelfSigned":
            policy = .allowSelfSigned
        case "pinnedSHA256":
            policy = .pinnedSHA256(pinnedFingerprint.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            policy = .systemTrust
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = (try? RPCURLBuilder.build(from: rpcURLString).httpURL.host) ?? "Aria2 Server"

        let profile = ServerProfile(
            id: context.profile.id,
            name: trimmedName.isEmpty ? fallbackName : trimmedName,
            rpcURLString: rpcURLString.trimmingCharacters(in: .whitespacesAndNewlines),
            transport: transport,
            proxyAuthKind: proxyAuthKind,
            proxyUsername: proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            tlsPolicy: policy,
            defaultDownloadDir: defaultDownloadDir.trimmingCharacters(in: .whitespacesAndNewlines),
            localMountPath: localMountPath.trimmingCharacters(in: .whitespacesAndNewlines),
            isLocalManaged: isLocalManaged,
            refreshIntervalSeconds: refreshIntervalSeconds,
            timeoutSeconds: timeoutSeconds,
            waitingLimit: context.profile.waitingLimit,
            stoppedLimit: context.profile.stoppedLimit,
            hideMetadata: hideMetadata
        )

        let secrets = ServerSecrets(
            rpcSecret: rpcSecret,
            proxyPasswordOrToken: proxyPasswordOrToken,
            customHeaders: customHeaders.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        )

        return (profile, secrets)
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusText = nil
        let (profile, secrets) = buildDraft()
        Task {
            do {
                let diag = try await store.testServerConnection(profile: profile, secrets: secrets)
                testSucceeded = true
                let fallbackNote = diag.fellBackFromWebSocket
                    ? tr(store.isZH, " (WSS unavailable; auto-fell back to HTTPS)", "（WebSocket 不可用，已自动回退至 HTTPS）")
                    : ""
                testStatusText = tr(
                    store.isZH,
                    "Connected via \(diag.transport.rawValue) · aria2 \(diag.version) · \(diag.latencyMs) ms\(fallbackNote)",
                    "已通过 \(diag.transport.rawValue) 连接 · aria2 \(diag.version) · \(diag.latencyMs) ms\(fallbackNote)"
                )
            } catch {
                testSucceeded = false
                testStatusText = error.localizedDescription
            }
            isTesting = false
        }
    }
}

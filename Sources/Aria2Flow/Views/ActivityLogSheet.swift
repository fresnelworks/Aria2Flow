import Aria2Core
import SwiftUI

private enum ActivityLogTab: String, CaseIterable, Identifiable {
    case rpc
    case daemonLog
    case daemonConfig

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .rpc: return tr(zh, "RPC Activity", "RPC 活动")
        case .daemonLog: return "aria2c.log"
        case .daemonConfig: return "aria2.conf"
        }
    }
}

struct ActivityLogSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var tab: ActivityLogTab = .rpc
    @State private var rpcEntries: [RPCLogEntry] = []
    @State private var daemonLogText: String = ""
    @State private var daemonConfigText: String = ""

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(tr(store.isZH, "Activity & Logs", "活动与日志"))
                    .font(.headline)

                Spacer()

                SlidingPillControl(
                    items: ActivityLogTab.allCases,
                    selection: $tab,
                    title: { $0.title(zh: store.isZH) }
                )
                .frame(width: 280)

                QuietIconButton(
                    systemImage: "arrow.clockwise",
                    helpText: tr(store.isZH, "Refresh", "刷新")
                ) {
                    reload()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.6)

            Group {
                switch tab {
                case .rpc:
                    rpcLogView
                case .daemonLog:
                    monospacedLogView(
                        text: daemonLogText,
                        emptyText: tr(store.isZH, "No local aria2c log entries yet.", "本地 aria2c 暂无日志记录。")
                    )
                case .daemonConfig:
                    monospacedLogView(
                        text: daemonConfigText,
                        emptyText: tr(store.isZH, "aria2.conf will be created when local aria2c starts.", "首次启动本地 aria2c 时将自动生成 aria2.conf。")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.6)

            HStack(spacing: 10) {
                if tab == .rpc {
                    Button(tr(store.isZH, "Clear RPC Log", "清空记录")) {
                        RPCActivityLogger.shared.clear()
                        rpcEntries = []
                    }
                    .buttonStyle(.bordered)
                    .disabled(rpcEntries.isEmpty)
                } else if tab == .daemonLog {
                    Button(tr(store.isZH, "Clear Log", "清空日志")) {
                        Task {
                            await store.clearLocalDaemonLog()
                            daemonLogText = ""
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(daemonLogText.isEmpty)
                }

                if tab != .rpc, let status = store.localDaemonStatus {
                    Button(tr(store.isZH, "Reveal in Finder", "在访达中显示")) {
                        let target = tab == .daemonLog ? status.logFileURL : status.configFileURL
                        if FileManager.default.fileExists(atPath: target.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([target])
                        } else {
                            NSWorkspace.shared.open(target.deletingLastPathComponent())
                        }
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                Button(tr(store.isZH, "Done", "完成")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 640, height: 440)
        .onAppear {
            reload()
        }
        .onChange(of: tab) { _, _ in
            reload()
        }
    }

    @ViewBuilder
    private var rpcLogView: some View {
        if rpcEntries.isEmpty {
            VStack(spacing: 6) {
                Text(tr(store.isZH, "No RPC activity recorded yet", "暂无 RPC 活动记录"))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(tr(store.isZH, "Actions such as adding downloads, changing options, or connection errors appear here. Secrets are automatically redacted.", "添加任务、修改选项或连接错误会记录在此处，密钥会自动脱敏隐藏。"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(rpcEntries.reversed()) { entry in
                HStack(alignment: .top, spacing: 10) {
                    Text(Self.timeFormatter.string(from: entry.timestamp))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .frame(width: 58, alignment: .leading)

                    Circle()
                        .fill(entry.isError ? FlowPalette.danger : FlowPalette.success)
                        .frame(width: 6, height: 6)
                        .padding(.top, 5)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.method)
                            .font(.system(size: 11.5, weight: .semibold).monospaced())
                            .foregroundStyle(entry.isError ? FlowPalette.danger : .primary)
                        Text(entry.summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private func monospacedLogView(text: String, emptyText: String) -> some View {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(emptyText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                Text(text)
                    .font(.system(size: 11.5).monospaced())
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        }
    }

    private func reload() {
        rpcEntries = RPCActivityLogger.shared.entries()
        Task {
            await store.refreshLocalDaemonStatus()
            daemonLogText = await store.readLocalDaemonLog()
            daemonConfigText = await store.readLocalDaemonConfig()
        }
    }
}

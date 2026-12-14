import Aria2Core
import SwiftUI

struct SidebarView: View {
    @Bindable var store: AppStore

    var body: some View {
        List {
            Section(tr(store.isZH, "Downloads", "下载视图")) {
                ForEach(DownloadFilter.allCases) { filter in
                    Button {
                        store.selectedFilter = filter
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: filter.systemImage)
                                .foregroundStyle(color(for: filter))
                                .frame(width: 16)
                            Text(filter.title(zh: store.isZH))
                                .lineLimit(1)
                            Spacer()
                            let count = store.count(for: filter)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(
                            store.selectedFilter == filter
                                ? Color.accentColor.opacity(0.16)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                }
            }

            Section(tr(store.isZH, "Servers", "服务器")) {
                ForEach(store.profiles) { profile in
                    let isSelected = profile.id == store.selectedServerID
                    Button {
                        store.selectServer(profile.id)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(serverDotColor(isSelected: isSelected))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name)
                                    .font(.callout.weight(isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                HStack(spacing: 4) {
                                    Text(serverSubtitle(profile: profile, isSelected: isSelected))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                    .contextMenu {
                        Button(tr(store.isZH, "Edit Server…", "编辑服务器…")) {
                            store.openEditServerEditor(profile)
                        }
                        if store.profiles.count > 1 {
                            Divider()
                            Button(tr(store.isZH, "Delete Server", "删除服务器"), role: .destructive) {
                                store.deleteServer(profile)
                            }
                        }
                    }
                }

                Button {
                    store.openNewServerEditor()
                } label: {
                    Label(tr(store.isZH, "Add Server…", "添加服务器…"), systemImage: "plus.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 190, idealWidth: 215, maxWidth: 260)
    }

    private func color(for filter: DownloadFilter) -> Color {
        switch filter {
        case .all: return .accentColor
        case .downloading: return .blue
        case .waiting: return .orange
        case .completed: return .green
        case .failed: return .red
        }
    }

    private func serverDotColor(isSelected: Bool) -> Color {
        guard isSelected else { return .secondary.opacity(0.4) }
        switch store.connectionState {
        case .connected: return .green
        case .connecting: return .orange
        case .error: return .red
        case .disconnected: return .secondary
        }
    }

    private func serverSubtitle(profile: ServerProfile, isSelected: Bool) -> String {
        if isSelected {
            switch store.connectionState {
            case .connected(let transport, _):
                if store.globalStat.downloadSpeed > 0 {
                    return "\(transport.rawValue) · ↓ \(ByteFormatting.compactSpeed(store.globalStat.downloadSpeed))"
                }
                return "\(transport.rawValue) · \(tr(store.isZH, "Idle", "空闲"))"
            case .connecting:
                return tr(store.isZH, "Connecting…", "连接中…")
            case .error:
                return tr(store.isZH, "Connection Error", "连接异常")
            case .disconnected:
                return tr(store.isZH, "Offline", "未连接")
            }
        }
        if let endpoints = try? RPCURLBuilder.build(from: profile.rpcURLString) {
            return endpoints.isSecure ? "HTTPS / WSS" : "HTTP / WS"
        }
        return profile.rpcURLString
    }
}

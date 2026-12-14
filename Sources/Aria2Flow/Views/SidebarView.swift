import Aria2Core
import SwiftUI

struct SidebarView: View {
    @Bindable var store: AppStore
    @Namespace private var filterNS
    @Namespace private var serverNS
    @State private var hoveredFilter: DownloadFilter?
    @State private var hoveredServerID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Downloads filter group — strictly monochrome icons, crisp sliding highlight
                VStack(alignment: .leading, spacing: 2) {
                    sectionHeader(tr(store.isZH, "LIBRARY", "下载视图"))

                    ForEach(DownloadFilter.allCases) { filter in
                        let isSelected = store.selectedFilter == filter
                        let isHovered = hoveredFilter == filter
                        let count = store.count(for: filter)

                        Button {
                            withAnimation(FlowMotion.snappy) {
                                store.selectedFilter = filter
                            }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: symbolName(for: filter))
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .frame(width: 18, alignment: .center)

                                Text(filter.title(zh: store.isZH))
                                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(isSelected ? .primary : .tertiary)
                                        .contentTransition(.numericText())
                                        .animation(FlowMotion.snappy, value: count)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.09))
                                        .matchedGeometryEffect(id: "sidebar-filter", in: filterNS)
                                } else if isHovered {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.045))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(FlowMotion.gentle) {
                                hoveredFilter = hovering ? filter : (hoveredFilter == filter ? nil : hoveredFilter)
                            }
                        }
                    }
                }

                // Servers group — quiet neutral styling with one subtle live connection dot
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        sectionHeader(tr(store.isZH, "SERVERS", "服务器"))
                        Spacer()
                        QuietIconButton(
                            systemImage: "plus",
                            helpText: tr(store.isZH, "Add Server (⌘⇧N)", "添加服务器 (⌘⇧N)")
                        ) {
                            store.openNewServerEditor()
                        }
                    }
                    .padding(.trailing, 2)

                    ForEach(store.profiles) { profile in
                        let isSelected = profile.id == store.selectedServerID
                        let isHovered = hoveredServerID == profile.id

                        Button {
                            withAnimation(FlowMotion.snappy) {
                                store.selectServer(profile.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                PulseDot(
                                    color: serverDotColor(isSelected: isSelected),
                                    isPulsing: isSelected && isActivelyTransferring,
                                    size: 6.5
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)

                                    Text(serverSubtitle(profile: profile, isSelected: isSelected))
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                if isSelected || isHovered {
                                    Button {
                                        store.openEditServerEditor(profile)
                                    } label: {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 22, height: 22)
                                    }
                                    .buttonStyle(.plain)
                                    .transition(.opacity)
                                    .help(tr(store.isZH, "Configure Server", "配置服务器"))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.09))
                                        .matchedGeometryEffect(id: "sidebar-server", in: serverNS)
                                } else if isHovered {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.045))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(FlowMotion.gentle) {
                                hoveredServerID = hovering ? profile.id : (hoveredServerID == profile.id ? nil : hoveredServerID)
                            }
                        }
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
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 205, idealWidth: 225, maxWidth: 265)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }

    private func symbolName(for filter: DownloadFilter) -> String {
        switch filter {
        case .all: return "tray"
        case .downloading: return "arrow.down.circle"
        case .waiting: return "clock"
        case .completed: return "checkmark.circle"
        case .failed: return "exclamationmark.circle"
        }
    }

    private var isActivelyTransferring: Bool {
        if case .connected = store.connectionState {
            return store.globalStat.downloadSpeed > 0 || store.globalStat.uploadSpeed > 0
        }
        return false
    }

    private func serverDotColor(isSelected: Bool) -> Color {
        guard isSelected else { return .secondary.opacity(0.35) }
        switch store.connectionState {
        case .connected: return FlowPalette.success
        case .connecting: return FlowPalette.warning
        case .error: return FlowPalette.danger
        case .disconnected: return .secondary.opacity(0.4)
        }
    }

    private func serverSubtitle(profile: ServerProfile, isSelected: Bool) -> String {
        if isSelected {
            switch store.connectionState {
            case .connected(let transport, _):
                if store.globalStat.downloadSpeed > 0 {
                    return "\(transport.rawValue) · \(ByteFormatting.compactSpeed(store.globalStat.downloadSpeed))"
                }
                return "\(transport.rawValue) · \(tr(store.isZH, "Connected", "已连接"))"
            case .connecting:
                return tr(store.isZH, "Connecting…", "连接中…")
            case .error:
                return tr(store.isZH, "Disconnected", "连接失败")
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

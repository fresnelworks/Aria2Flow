import Aria2Core
import SwiftUI

struct SidebarView: View {
    @Bindable var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Downloads filter group — strictly monochrome icons, exact 1:1 hover/click geometry
                VStack(alignment: .leading, spacing: 2) {
                    sectionHeader(tr(store.isZH, "LIBRARY", "下载视图"))

                    ForEach(DownloadFilter.allCases) { filter in
                        SidebarFilterRow(
                            title: filter.title(zh: store.isZH),
                            systemImage: symbolName(for: filter),
                            count: store.count(for: filter),
                            isSelected: store.selectedFilter == filter
                        ) {
                            withAnimation(FlowMotion.snappy) {
                                store.selectedFilter = filter
                            }
                        }
                    }
                }

                // Servers group — quiet neutral styling with one subtle live connection dot
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        sectionHeader(tr(store.isZH, "SERVERS", "服务器"))
                        Spacer()
                        Button {
                            store.openNewServerEditor()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(tr(store.isZH, "Add Server (⌘⇧N)", "添加服务器 (⌘⇧N)"))
                    }
                    .padding(.trailing, 2)

                    ForEach(store.profiles) { profile in
                        let isSelected = profile.id == store.selectedServerID
                        SidebarServerRow(
                            name: profile.name,
                            subtitle: serverSubtitle(profile: profile, isSelected: isSelected),
                            dotColor: serverDotColor(isSelected: isSelected),
                            isPulsing: isSelected && isActivelyTransferring,
                            isSelected: isSelected,
                            configureHelp: tr(store.isZH, "Configure Server", "配置服务器"),
                            onSelect: {
                                withAnimation(FlowMotion.snappy) {
                                    store.selectServer(profile.id)
                                }
                            },
                            onConfigure: {
                                store.openEditServerEditor(profile)
                            }
                        )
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

private struct SidebarFilterRow: View {
    let title: String
    let systemImage: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false
    private let rowShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 18, alignment: .center)

                Text(title)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Color.primary.opacity(isSelected ? 0.11 : (isHovered ? 0.055 : 0.0)),
                in: rowShape
            )
            .contentShape(rowShape)
        }
        .buttonStyle(.plain)
        .contentShape(rowShape)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct SidebarServerRow: View {
    let name: String
    let subtitle: String
    let dotColor: Color
    let isPulsing: Bool
    let isSelected: Bool
    let configureHelp: String
    let onSelect: () -> Void
    let onConfigure: () -> Void

    @State private var isHovered = false
    @State private var isConfigHovered = false
    private let rowShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    PulseDot(color: dotColor, isPulsing: isPulsing, size: 6.5)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)

                        Text(subtitle)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSelected || isHovered {
                Button(action: onConfigure) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5))
                        .foregroundStyle(isConfigHovered ? .primary : .secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            isConfigHovered ? Color.primary.opacity(0.10) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.10)) {
                        isConfigHovered = hovering
                    }
                }
                .help(configureHelp)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            Color.primary.opacity(isSelected ? 0.11 : (isHovered ? 0.055 : 0.0)),
            in: rowShape
        )
        .contentShape(rowShape)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

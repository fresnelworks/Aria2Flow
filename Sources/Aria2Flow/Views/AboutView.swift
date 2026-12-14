import Aria2Core
import SwiftUI

struct AboutView: View {
    let zh: Bool

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    private var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private let repoURL = URL(string: "https://github.com/natelindev/Aria2Flow")!
    private let releasesURL = URL(string: "https://github.com/natelindev/Aria2Flow/releases")!
    private let issuesURL = URL(string: "https://github.com/natelindev/Aria2Flow/issues")!
    private let licenseURL = URL(string: "https://github.com/natelindev/Aria2Flow/blob/main/LICENSE")!

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                AppIconMarkView(size: 74)

                VStack(spacing: 4) {
                    Text("Aria2Flow")
                        .font(.system(size: 20, weight: .bold))

                    Text(tr(zh, "Version \(appVersion) (\(appBuild))", "版本 \(appVersion) (\(appBuild))"))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text(tr(
                    zh,
                    "Modern native macOS client for local and remote HTTPS/WSS aria2 servers.",
                    "现代化的原生 macOS aria2 客户端，支持本地与远程 HTTPS/WSS 服务器。"
                ))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
            }

            VStack(spacing: 6) {
                aboutLinkRow(
                    title: tr(zh, "GitHub Repository", "GitHub 开源仓库"),
                    subtitle: "github.com/natelindev/Aria2Flow",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    url: repoURL
                )
                aboutLinkRow(
                    title: tr(zh, "Releases & Updates", "发布版本与更新日志"),
                    subtitle: tr(zh, "Universal (Apple Silicon & Intel)", "通用二进制（Apple Silicon & Intel）"),
                    systemImage: "arrow.down.circle",
                    url: releasesURL
                )
                aboutLinkRow(
                    title: tr(zh, "Report an Issue", "反馈问题与建议"),
                    subtitle: "github.com/natelindev/Aria2Flow/issues",
                    systemImage: "exclamationmark.bubble",
                    url: issuesURL
                )
            }

            Divider().opacity(0.5)

            VStack(spacing: 6) {
                Button {
                    NSWorkspace.shared.open(licenseURL)
                } label: {
                    Text(tr(zh, "Licensed under GNU GPL v3.0", "基于 GNU GPL v3.0 开源协议"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FlowPalette.accent)
                }
                .buttonStyle(.plain)

                Text(tr(
                    zh,
                    "Built with Swift 6, SwiftUI, Sparkle 2, and aria2.",
                    "使用 Swift 6、SwiftUI、Sparkle 2 与 aria2 构建。"
                ))
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)

                Text("Copyright © 2026 Aria2Flow Contributors")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(width: 360)
    }

    private func aboutLinkRow(title: String, subtitle: String, systemImage: String, url: URL) -> some View {
        AboutLinkRowButton(title: title, subtitle: subtitle, systemImage: systemImage, url: url)
    }
}

private struct AboutLinkRowButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let url: URL
    @State private var isHovered = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isHovered ? FlowPalette.hoverFill : FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(FlowPalette.hairline, lineWidth: 0.65)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

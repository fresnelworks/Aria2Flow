import Aria2Core
import FresnelKit
import SwiftUI

struct AboutView: View {
    let zh: Bool

    private let homepageURL = URL(string: "https://fresnelworks.com/aria2flow")!
    private let repoURL = URL(string: "https://github.com/fresnelworks/Aria2Flow")!
    private let issuesURL = URL(string: "https://github.com/fresnelworks/Aria2Flow/issues")!
    private let licenseURL = URL(string: "https://github.com/fresnelworks/Aria2Flow/blob/main/LICENSE")!

    var body: some View {
        FresnelAboutWindowView(
            product: .aria2flow,
            isChinese: zh,
            licenseSummary: tr(zh, "Open Source · GPL v3.0", "开源免费 · GPL v3.0"),
            licenseFootnote: tr(zh, "Licensed under GNU GPL v3.0", "基于 GNU GPL v3.0 开源协议"),
            licenseFootnoteURL: licenseURL,
            links: [
                FresnelAboutLink(
                    title: tr(zh, "Product Page", "产品主页"),
                    subtitle: "fresnelworks.com/aria2flow",
                    systemImage: "globe",
                    url: homepageURL
                ),
                FresnelAboutLink(
                    title: tr(zh, "GitHub Repository", "GitHub 开源仓库"),
                    subtitle: "github.com/fresnelworks/Aria2Flow",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    url: repoURL
                ),
                FresnelAboutLink(
                    title: tr(zh, "Report an Issue", "反馈问题与建议"),
                    subtitle: "github.com/fresnelworks/Aria2Flow/issues",
                    systemImage: "exclamationmark.bubble",
                    url: issuesURL
                )
            ],
            copyrightText: "Copyright © 2026 FresnelWorks & Contributors"
        )
    }
}

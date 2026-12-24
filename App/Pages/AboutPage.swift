import SwiftUI

// 关于页（批次5骨架，batch16-d 接许可证目录）：上游逐项
// （名称/来源仓/许可证/随包全文/在线全文）+ 整体 AGPL +
// 微博·X 上游文档 + 非官方声明，结构沿旧仓 AboutAndUpdate，
// Bundle ID 与在线链接换 Swifth。入口：「我的」设置区「关于」
// （HomePage.MyPage）。随包文本读不到如实标注并给在线链接，
// 不空白冒充。分置规则见仓根 NOTICE.md：包根 LICENSE 是
// 微博 GPL-3.0，整体 AGPL 全文读知乎 framework 同一份文本。

struct AboutPage: View {
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "swift")
                        .font(.system(size: 44))
                        .frame(width: 84, height: 84)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                        .accessibilityLabel("Swifth")
                    Text("Swifth")
                        .font(.title2.bold())
                    Text("贴吧 / 知乎 / 微博 / X 四合一")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("版本 \(versionText)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            Section("上游软件") {
                ForEach(UpstreamCatalog.projects) { project in
                    NavigationLink {
                        BundledTextPage(
                            title: project.name,
                            subtitle: "\(project.repoLabel) · \(project.licenseName)",
                            text: project.licenseText(),
                            onlineURL: project.licenseURL)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name)
                            Text("\(project.repoLabel) · \(project.licenseName)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("整体许可证") {
                NavigationLink {
                    BundledTextPage(
                        title: "AGPL-3.0",
                        subtitle: "Swifth 整体许可证",
                        text: UpstreamCatalog.overallLicenseText,
                        onlineURL: URL(string: "https://github.com/Cici0225/Swifth/blob/main/LICENSE")!)
                } label: {
                    LabeledContent("整体", value: "AGPL-3.0")
                }
                Text("Swifth 整体按 AGPL-3.0 分发（知乎++ 为 AGPL，合并作品从其条款）；各上游模块保留原项目版权与许可证。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("微博 / X（Tidemeld）文档") {
                NavigationLink {
                    BundledTextPage(
                        title: "隐私政策",
                        subtitle: "Tidemeld 上游文档，非 Swifth 全 App 隐私政策",
                        text: UpstreamCatalog.weiboPrivacyText,
                        onlineURL: URL(string: "https://github.com/leonfox28/tidemeld/blob/main/docs/PRIVACY.md")!)
                } label: {
                    Text("隐私政策")
                }
                NavigationLink {
                    BundledTextPage(
                        title: "使用条款",
                        subtitle: "Tidemeld 上游文档，非 Swifth 全 App 使用条款",
                        text: UpstreamCatalog.weiboTermsText,
                        onlineURL: URL(string: "https://github.com/leonfox28/tidemeld/blob/main/docs/TERMS.md")!)
                } label: {
                    Text("使用条款")
                }
            }

            Section("说明") {
                LabeledContent("Bundle ID", value: "com.cici0225.swifth")
                Text("新 Bundle ID，四平台需重新登录，旧 Swift 数据不迁移。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("贴吧 / 知乎 / 微博 / X 均为第三方非官方客户端，与各平台运营方无关联；使用可能触发平台风控，风险自担。发布功能已砍掉。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 随包全文页：标题 + 来源标注 + 等宽滚动全文 + 在线链接兜底。
private struct BundledTextPage: View {
    let title: String
    let subtitle: String
    let text: String?
    let onlineURL: URL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let text, !text.isEmpty {
                    Text(text)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                } else {
                    Text("随包文本缺失，请用下方在线链接查看全文。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Link("在线查看全文", destination: onlineURL)
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 上游目录（改写自旧仓 UpstreamCatalog，batch16-d 落地）

private struct UpstreamProject: Identifiable, Sendable {
    let id: String
    let name: String
    let repoLabel: String
    let repoURL: URL
    let licenseName: String
    let licenseURL: URL
    /// 随包许可证全文（读不到为 nil，详情页如实标注并给链接）。
    let licenseText: @Sendable () -> String?
}

private enum UpstreamCatalog {
    /// 读 framework / 主包内随包分发的许可证文本。
    private static func bundledText(
        bundleIdentifier: String?, resource: String, ext: String?,
        subdirectory: String? = nil
    ) -> String? {
        let bundle = bundleIdentifier.flatMap { Bundle(identifier: $0) }
            ?? Bundle.main
        let url = bundle.url(
            forResource: resource, withExtension: ext,
            subdirectory: subdirectory)
            ?? bundle.url(forResource: resource, withExtension: ext)
            ?? Bundle.main.url(forResource: resource, withExtension: ext)
        return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    static let projects: [UpstreamProject] = [
        .init(
            id: "tiebapure", name: "TiebaPure-iOS（贴吧）",
            repoLabel: "infinityf4p/TiebaPure-iOS",
            repoURL: URL(string: "https://github.com/infinityf4p/TiebaPure-iOS")!,
            licenseName: "GPL-3.0",
            licenseURL: URL(string: "https://github.com/infinityf4p/TiebaPure-iOS/blob/main/LICENSE")!,
            licenseText: {
                bundledText(bundleIdentifier: "com.cici0225.swifth.tieba",
                            resource: "LICENSE", ext: nil)
            }),
        .init(
            id: "zhihu-plus-plus-ios", name: "知乎++ zhihu-plus-plus-IOS（知乎）",
            repoLabel: "LumosBW/zhihu-plus-plus-IOS",
            repoURL: URL(string: "https://github.com/LumosBW/zhihu-plus-plus-IOS")!,
            licenseName: "AGPL-3.0",
            licenseURL: URL(string: "https://github.com/LumosBW/zhihu-plus-plus-IOS/blob/main/LICENSE")!,
            licenseText: {
                bundledText(bundleIdentifier: "com.cici0225.swifth.zhihu",
                            resource: "LICENSE", ext: nil)
            }),
        .init(
            id: "zhihu-plus-plus-android", name: "Zhihu++（Android 原项目）",
            repoLabel: "zly2006/zhihu-plus-plus",
            repoURL: URL(string: "https://github.com/zly2006/zhihu-plus-plus")!,
            licenseName: "AGPL-3.0",
            licenseURL: URL(string: "https://github.com/zly2006/zhihu-plus-plus/blob/master/LICENSE")!,
            licenseText: {
                // 与 iOS 版同为 AGPL-3.0 全文，随知乎模块分发。
                bundledText(bundleIdentifier: "com.cici0225.swifth.zhihu",
                            resource: "LICENSE", ext: nil)
            }),
        .init(
            id: "tidemeld", name: "Tidemeld 叠澜（微博 / X）",
            repoLabel: "leonfox28/tidemeld",
            repoURL: URL(string: "https://github.com/leonfox28/tidemeld")!,
            licenseName: "GPL-3.0",
            licenseURL: URL(string: "https://github.com/leonfox28/tidemeld/blob/main/LICENSE")!,
            licenseText: {
                // 主包根 LICENSE 即微博 GPL-3.0（分置规则，见 NOTICE）。
                bundledText(bundleIdentifier: nil,
                            resource: "LICENSE", ext: nil)
            }),
        .init(
            id: "swift-protobuf", name: "SwiftProtobuf 1.38.1",
            repoLabel: "apple/swift-protobuf",
            repoURL: URL(string: "https://github.com/apple/swift-protobuf")!,
            licenseName: "Apache-2.0",
            licenseURL: URL(string: "https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt")!,
            licenseText: {
                bundledText(bundleIdentifier: "com.cici0225.swifth.tieba",
                            resource: "SwiftProtobuf-Apache-2.0", ext: "txt",
                            subdirectory: "LICENSES")
            }),
    ]

    /// 整体许可证 AGPL-3.0 全文（与知乎模块随包文本同一份，
    /// 与仓根 LICENSE 逐字节相同）。
    static var overallLicenseText: String? {
        bundledText(bundleIdentifier: "com.cici0225.swifth.zhihu",
                    resource: "LICENSE", ext: nil)
    }

    /// 微博 / X（Tidemeld）隐私政策与使用条款：包根随包文档。
    /// 标注为上游文档，不冒充 Swifth 全 App 隐私政策。
    static var weiboPrivacyText: String? {
        bundledText(bundleIdentifier: nil, resource: "PRIVACY", ext: "md")
    }
    static var weiboTermsText: String? {
        bundledText(bundleIdentifier: nil, resource: "TERMS", ext: "md")
    }
}

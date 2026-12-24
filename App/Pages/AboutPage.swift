import SwiftUI

// 关于页（批次5补齐，骨架与批次1-4 均无）：原生液态玻璃，
// 上游/许可证逐项列明。LICENSE 全文随各平台 Core 迁入后
// 再补包内全文入口（见 docs/MIGRATION-5.md 清单），
// 现阶段如实标注待迁入，不冒充已随包。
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
                    // 图标占位：Icon Composer 定稿（App/AppIcon.icon）
                    // 入仓前为系统符号占位，不冒充定稿图标。
                    Image(systemName: "swift")
                        .font(.system(size: 44))
                        .frame(width: 84, height: 84)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                        .accessibilityLabel("Swifth 图标占位")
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

            Section("现状") {
                LabeledContent("Bundle ID", value: "com.cici0225.swifth")
                Text("新 Bundle ID，四平台需重新登录，旧 Swift 数据不迁移。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("统一层与四平台接口已落地，各平台 Core 内部实现待逐文件迁入；迁入前数据链路如实占位。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("上游与许可证") {
                upstreamRow(
                    name: "TiebaPure（贴吧）",
                    detail: "许可证随贴吧 Core 迁入 TiebaModule"
                )
                upstreamRow(
                    name: "ZhihuPlusPlus（知乎）",
                    detail: "许可证随知乎 Core 迁入 ZhihuModule"
                )
                upstreamRow(
                    name: "Tidemeld（微博 / X）",
                    detail: "许可证与 PRIVACY/TERMS 随微博 Core 入 App 包根"
                )
                upstreamRow(
                    name: "SwiftProtobuf 1.38.1",
                    detail: "Apache-2.0，SPM 依赖"
                )
                LabeledContent("整体", value: "AGPL-3.0")
            }

            Section {
                Text("对照 Cici0225/Swift 逐行核对重写，控件尽可能用 Swift 6 原生液态玻璃（iOS 26）。发布功能已砍掉。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func upstreamRow(name: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

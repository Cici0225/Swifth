import SwiftUI

// 非信息流列表统一行组件（批次6收编）：吧列表 / 消息通知等
// 同一套行布局，平台页只做字段映射，不自绘行 UI。
// 信息流卡片仍唯一 UnifiedCard，详情唯一 UnifiedDetailView，
// 本组件不替代二者。原生液态玻璃 glassEffect，无自绘模拟。

struct UnifiedListRow: View {
    var author: UnifiedAuthor? = nil
    let title: String
    var subtitle: String? = nil
    var badge: String? = nil
    var subtitleLineLimit: Int = 1

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let author {
                UnifiedAvatarView(author: author, size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(subtitleLineLimit)
                }
            }
            Spacer()
            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: .capsule)
            }
        }
    }
}

import SwiftUI

// 统一作者页骨架（归账号/卡片类管理）：对照 Swift/App/UnifiedAuthor.swift。
// 数据经 provider 注入，批次2-4 接入各平台作者流。

struct UnifiedAuthorPage: View {
    let platform: UnifiedPlatform
    let author: UnifiedAuthor
    @State var model: UnifiedFeedModel

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                UnifiedAvatarView(author: author, size: 72)
                Text(author.name).font(.title3.weight(.bold))
                if let handle = author.handle {
                    Text(handle).font(.footnote).foregroundStyle(.secondary)
                }
                Button(authorBadge) {}
                    .buttonStyle(.glassProminent)
                    .font(.footnote)
            }
            .padding(.vertical, 16)
            UnifiedFeedView(model: model)
        }
        .navigationTitle(author.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var authorBadge: String {
        author.badgeText ?? platform.rawValue
    }
}

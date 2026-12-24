import SwiftUI

// 统一话题/来源页骨架：对照 Swift/App/UnifiedTopic.swift。

struct UnifiedTopicPage: View {
    let platform: UnifiedPlatform
    let source: UnifiedSourceRef
    @State var model: UnifiedFeedModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AsyncImage(url: source.avatarURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading) {
                    Text(source.name).font(.headline)
                    Text(platform.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            UnifiedFeedView(model: model)
        }
        .navigationTitle(source.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

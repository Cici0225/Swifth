import SwiftUI

// 图片类唯一实现：统一加载/占位/敏感遮罩/全屏浏览。
// 对照 Swift/App/UnifiedImage.swift；不引入第三方图片库，
// 缓存走 URLSession/AsyncImage 系统管线，质量档位由适配器选 URL。

struct UnifiedImageView: View {
    let media: UnifiedMedia
    var cornerRadius: CGFloat = 12
    @State private var revealed = false
    @State private var fullScreen = false

    var body: some View {
        ZStack {
            AsyncImage(url: media.displayURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    placeholder(systemImage: "photo.badge.exclamationmark")
                default:
                    placeholder(systemImage: "photo")
                }
            }
            if media.isSensitive && !revealed {
                Rectangle().fill(.ultraThinMaterial)
                Button("敏感内容，点按显示") { revealed = true }
                    .buttonStyle(.glass)
                    .font(.footnote)
            }
            if media.kind == .video {
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .onTapGesture { if !media.isSensitive || revealed { fullScreen = true } }
        .fullScreenCover(isPresented: $fullScreen) {
            UnifiedImageBrowser(media: [media], initialIndex: 0)
        }
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            Color.secondary.opacity(0.12)
            Image(systemName: systemImage).foregroundStyle(.secondary)
        }
    }
}

struct UnifiedMediaGrid: View {
    let media: [UnifiedMedia]
    var body: some View {
        if media.count == 1, let first = media.first {
            UnifiedImageView(media: first)
                .aspectRatio(first.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(media) { item in
                    UnifiedImageView(media: item, cornerRadius: 8)
                        .aspectRatio(1, contentMode: .fill)
                        .clipped()
                }
            }
        }
    }
}

struct UnifiedImageBrowser: View {
    let media: [UnifiedMedia]
    @State var initialIndex: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TabView(selection: $initialIndex) {
                ForEach(Array(media.enumerated()), id: \.element.id) { index, item in
                    AsyncImage(url: item.url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", systemImage: "xmark.circle.fill") { dismiss() }
                }
            }
        }
    }
}

struct UnifiedAvatarView: View {
    let author: UnifiedAuthor
    var size: CGFloat = 40
    var body: some View {
        AsyncImage(url: author.avatarURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Text(String(author.name.prefix(1)))
                        .font(.headline).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

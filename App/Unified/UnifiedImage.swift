import AVKit
import Photos
import SwiftUI
import UIKit

// 图片类唯一实现：统一加载/占位/敏感遮罩/全屏浏览。
// batch16-b（反馈8 视频）：新增 UnifiedVideoView 统一播放器。
// 此前除知乎详情独有区外全平台无播放器：微博/X 视频点开进
// 看图浏览器对 mp4 AsyncImage 无限转圈，贴吧视频块标成
// image 块同病，知乎卡片视频点开只看封面。现媒体网格/
// 正文块/看图浏览器里 kind=.video 一律走播放器：封面点按
// 才解析 videoRef 播放（direct 直链 / 知乎 play_info），
// 无可播地址或解析失败如实报错可重试，不删功能不假装。
// 对照 Swift/App/UnifiedImage.swift；不引入第三方图片库，
// 缓存走 URLSession/AsyncImage 系统管线，质量档位由适配器选 URL。

struct UnifiedImageView: View {
    let media: UnifiedMedia
    var cornerRadius: CGFloat = 12
    /// batch16-c：详情置顶 pager 自行接管点按（整组浏览），
    /// 关掉单图自带浏览器；卡片/网格保持默认点开。
    var opensBrowser: Bool = true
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
        .onTapGesture {
            // 视频不进看图浏览器（mp4 无法 AsyncImage）；
            // 播放入口是 UnifiedVideoView，网格已分流。
            if opensBrowser, media.kind != .video,
               !media.isSensitive || revealed {
                fullScreen = true
            }
        }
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
            cell(first, cornerRadius: 12)
                .aspectRatio(first.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(media) { item in
                    cell(item, cornerRadius: 8)
                        .aspectRatio(1, contentMode: .fill)
                        .clipped()
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ item: UnifiedMedia, cornerRadius: CGFloat) -> some View {
        if item.kind == .video {
            UnifiedVideoView(media: item, cornerRadius: cornerRadius)
        } else {
            UnifiedImageView(media: item, cornerRadius: cornerRadius)
        }
    }
}

/// 统一视频播放器（反馈8）：封面 + 点按解析播放。
/// videoRef 优先取显式参数（正文块），其次 media.videoRef；
/// 都缺失时如实提示地址不可用。敏感视频先遮罩点显。
/// 播放失败（解析抛错）显示错误+重试，不无限转圈。
struct UnifiedVideoView: View {
    var media: UnifiedMedia? = nil
    var videoRef: String? = nil
    var platform: UnifiedPlatform? = nil
    var cornerRadius: CGFloat = 12

    @State private var player: AVPlayer?
    @State private var isResolving = false
    @State private var errorMessage: String?
    @State private var revealed = false

    private var effectiveRef: String? { videoRef ?? media?.videoRef }
    private var coverURL: URL? {
        if let thumb = media?.thumbnailURL { return thumb }
        // batch17：无封面时 url 可能是 mp4 直链，不当图片加载。
        guard let url = media?.url,
              !["mp4", "m3u8", "mov"].contains(url.pathExtension.lowercased())
        else { return nil }
        return url
    }
    private var isSensitive: Bool { media?.isSensitive == true && !revealed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    cover
                    if isSensitive {
                        Rectangle().fill(.ultraThinMaterial)
                        Button("敏感内容，点按显示") { revealed = true }
                            .buttonStyle(.glass)
                            .font(.footnote)
                    } else {
                        Button {
                            Task { await play() }
                        } label: {
                            ZStack {
                                Color.clear
                                if isResolving {
                                    ProgressView()
                                        .controlSize(.large)
                                } else {
                                    Image(systemName: "play.circle.fill")
                                        .font(.largeTitle)
                                        .foregroundStyle(.white)
                                        .shadow(radius: 4)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isResolving)
                        .accessibilityLabel("播放视频")
                    }
                    if let duration = media?.durationSeconds, duration > 0,
                       player == nil {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                Text(Self.durationText(duration))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.55),
                                                in: Capsule())
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .aspectRatio(media?.aspectRatio ?? 16.0 / 9.0,
                         contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            if let errorMessage {
                HStack(spacing: 12) {
                    Text(errorMessage)
                        .font(.footnote).foregroundStyle(.red)
                    Button("重试") { Task { await play() } }
                        .font(.footnote)
                }
            }
        }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder
    private var cover: some View {
        if let coverURL {
            AsyncImage(url: coverURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.12)
                }
            }
        } else {
            Color.secondary.opacity(0.12)
        }
    }

    private func play() async {
        guard !isResolving else { return }
        guard let ref = effectiveRef else {
            errorMessage = "视频地址不可用"
            return
        }
        isResolving = true
        defer { isResolving = false }
        do {
            // direct 直链走协议默认实现；zhihu ref 需知乎
            // Provider 走 play_info，按 ref 前缀选平台。
            let resolvedPlatform = platform
                ?? (ref.hasPrefix("zhihu|") ? .zhihu : .weibo)
            let url = try await UnifiedProviderRegistry
                .provider(for: resolvedPlatform)
                .resolveVideoURL(ref: ref)
            let player = AVPlayer(url: url)
            self.player = player
            errorMessage = nil
            player.play()
        } catch {
            errorMessage = "视频播放失败：\(error.localizedDescription)"
        }
    }

    static func durationText(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let rest = seconds % 60
        return String(format: "%d:%02d", minutes, rest)
    }
}

struct UnifiedImageBrowser: View {
    let media: [UnifiedMedia]
    @State var initialIndex: Int
    @Environment(\.dismiss) private var dismiss
    @State private var saveMessage: String?

    var body: some View {
        NavigationStack {
            TabView(selection: $initialIndex) {
                ForEach(Array(media.enumerated()), id: \.element.id) { index, item in
                    if item.kind == .video {
                        // batch16-b：浏览器内视频走播放器，
                        // 不再对 mp4 AsyncImage 无限转圈。
                        UnifiedVideoView(media: item)
                            .padding(.horizontal, 8)
                            .tag(index)
                    } else {
                        AsyncImage(url: item.url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else if phase.error != nil {
                                ContentUnavailableView(
                                    "图片加载失败",
                                    systemImage: "photo.badge.exclamationmark")
                            } else {
                                ProgressView()
                            }
                        }
                        .tag(index)
                        // batch16-c：全屏长按只出「保存原图」一项，
                        // 不带分享/拷贝等系统杂项。
                        .contextMenu {
                            Button("保存原图", systemImage: "square.and.arrow.down") {
                                Task { await saveOriginal(item) }
                            }
                        }
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .always : .never))
            .overlay(alignment: .bottom) {
                if let saveMessage {
                    Text(saveMessage).font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 24)
                }
            }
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

extension UnifiedImageBrowser {
    /// 保存原图：下原图 URL（非缩略图）写相册；失败如实提示。
    fileprivate func saveOriginal(_ item: UnifiedMedia) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: item.url)
            guard let image = UIImage(data: data) else {
                saveMessage = "原图解析失败"
                return
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveMessage = "未获得相册权限"
                return
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            saveMessage = "已保存原图"
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

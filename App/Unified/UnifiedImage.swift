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
    /// batch18（反馈5）：网格外角圆角（内角直角），nil 时四角同半径。
    var cornerRadii: RectangleCornerRadii? = nil
    var opensBrowser: Bool = true
    /// batch18（反馈5）：网格点按打开整组浏览并定位本张。
    var browserMedia: [UnifiedMedia]? = nil
    var browserIndex: Int = 0
    @State private var revealed = false
    @State private var fullScreen = false

    var body: some View {
        // batch18（反馈11）：占位色定框、图片走 overlay 不参与
        // 定尺寸，contentShape 锁死热区，溢出不再盖住正文。
        Color.secondary.opacity(0.12)
            .overlay {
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
            }
            .overlay {
                if media.isSensitive && !revealed {
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        Button("敏感内容，点按显示") { revealed = true }
                            .buttonStyle(.glass)
                            .font(.footnote)
                    }
                } else if media.kind == .video {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                }
            }
            .clipShape(UnevenRoundedRectangle(
                cornerRadii: cornerRadii ?? .init(
                    topLeading: cornerRadius, bottomLeading: cornerRadius,
                    bottomTrailing: cornerRadius, topTrailing: cornerRadius)))
            .contentShape(UnevenRoundedRectangle(
                cornerRadii: cornerRadii ?? .init(
                    topLeading: cornerRadius, bottomLeading: cornerRadius,
                    bottomTrailing: cornerRadius, topTrailing: cornerRadius)))
            .onTapGesture {
                if opensBrowser, media.kind != .video,
                   !media.isSensitive || revealed {
                    fullScreen = true
                }
            }
            .fullScreenCover(isPresented: $fullScreen) {
                UnifiedImageBrowser(media: browserMedia ?? [media],
                                    initialIndex: browserIndex)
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
        // batch18（反馈5）：固定方格。恒 3 列基准等宽，
        // 1-2 图同格左对齐（空位占位不渲染），4 图 2x2，
        // 5-6 图 2 行，7-9 图 3x3，9+ 第9格叠 +n；
        // 间隙 4pt，仅外角圆角。点按整组浏览定位本张。
        let shown = Array(media.prefix(9))
        let columns = media.count == 4 ? 2 : 3
        let rows = max(1, Int(ceil(Double(shown.count) / Double(columns))))
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { col in
                        let index = row * columns + col
                        if col < columns, index < shown.count {
                            cellView(shown[index], index: index,
                                     rows: rows, columns: columns,
                                     row: row, col: col)
                                .aspectRatio(1, contentMode: .fit)
                        } else {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cellView(_ item: UnifiedMedia, index: Int,
                          rows: Int, columns: Int,
                          row: Int, col: Int) -> some View {
        let radii = RectangleCornerRadii(
            topLeading: row == 0 && col == 0 ? 12 : 2,
            bottomLeading: row == rows - 1 && col == 0 ? 12 : 2,
            bottomTrailing: row == rows - 1 && col == columns - 1 ? 12 : 2,
            topTrailing: row == 0 && col == columns - 1 ? 12 : 2)
        ZStack {
            if item.kind == .video {
                UnifiedVideoView(media: item, cornerRadius: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                UnifiedImageView(media: item, cornerRadii: radii,
                                 browserMedia: media, browserIndex: index)
            }
            if index == 8, media.count > 9 {
                Color.black.opacity(0.45)
                    .allowsHitTesting(false)
                Text("+\(media.count - 9)")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(UnevenRoundedRectangle(cornerRadii: radii))
        .contentShape(UnevenRoundedRectangle(cornerRadii: radii))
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
    /// batch18（反馈7）：长按浮层保存钮位置（手指处、边缘钳制）。
    @State private var saveOverlay: (item: UnifiedMedia, point: CGPoint)?

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    Color.black.ignoresSafeArea()
                    TabView(selection: $initialIndex) {
                        ForEach(Array(media.enumerated()), id: \.element.id) { index, item in
                            if item.kind == .video {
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
                                .frame(maxWidth: .infinity,
                                       maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .tag(index)
                                // 反馈8 单击退出；浮层开时先收浮层。
                                .onTapGesture {
                                    if saveOverlay != nil {
                                        saveOverlay = nil
                                    } else {
                                        dismiss()
                                    }
                                }
                                // 反馈7 长按拿坐标，保存钮出在手指处。
                                // 系统 contextMenu 不给触点，故用
                                // LongPress+Drag 组合手势（无原生等价）。
                                .gesture(
                                    LongPressGesture(minimumDuration: 0.45)
                                        .sequenced(before: DragGesture(minimumDistance: 0))
                                        .onEnded { value in
                                            guard case .second(true, let drag) = value,
                                                  let location = drag?.location
                                            else { return }
                                            UIImpactFeedbackGenerator(style: .medium)
                                                .impactOccurred()
                                            saveOverlay = (item, clamped(
                                                location, in: geo.size))
                                        })
                            }
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .always : .never))
                    if let saveOverlay {
                        Button {
                            let item = saveOverlay.item
                            self.saveOverlay = nil
                            Task { await saveOriginal(item) }
                        } label: {
                            Label("保存原图", systemImage: "square.and.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 148, height: 44)
                        }
                        .buttonStyle(.glass)
                        .position(saveOverlay.point)
                    }
                }
            }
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

    /// 浮层中心钳制：不越界、避开上下工具栏/页码区约 60pt。
    private func clamped(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 82), max(size.width - 82, 82)),
            y: min(max(point.y, 82), max(size.height - 82, 82)))
    }
}

struct UnifiedAvatarView: View {
    let author: UnifiedAuthor
    var size: CGFloat = 40
    var body: some View {
        Color.secondary.opacity(0.15)
            .overlay {
                AsyncImage(url: author.avatarURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Text(String(author.name.prefix(1)))
                            .font(.headline).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .contentShape(Circle())
    }
}

extension UnifiedImageBrowser {
    /// 保存原图：下原图 URL（非缩略图）写相册；失败如实提示。
    @discardableResult func saveOriginal(_ item: UnifiedMedia) async -> String {
        do {
            let (data, _) = try await URLSession.shared.data(from: item.url)
            guard let image = UIImage(data: data) else {
                saveMessage = "原图解析失败"
                return saveMessage!
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveMessage = "未获得相册权限"
                return saveMessage!
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            saveMessage = "已保存原图"
            return saveMessage!
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
            return saveMessage!
        }
    }
}

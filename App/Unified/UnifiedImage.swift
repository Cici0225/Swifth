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
// batch25 起走统一图片管线 UnifiedImagePipeline（三级缓存
// 双档，见 UnifiedImageCache.swift），适配器选 URL 档位不变。

struct UnifiedImageView: View {
    let media: UnifiedMedia
    var cornerRadius: CGFloat = 12
    /// batch18（反馈5）：网格外角圆角（内角直角），nil 时四角同半径。
    var cornerRadii: RectangleCornerRadii? = nil
    var opensBrowser: Bool = true
    /// batch18（反馈5）：网格点按打开整组浏览并定位本张。
    var browserMedia: [UnifiedMedia]? = nil
    var browserIndex: Int = 0
    /// batch35（反馈3）：单图无真宽高时框是 4:3 猜测，
    /// fill 会放大裁边（比例错乱）；改 fit 全图显示，
    /// 框高恒定不跳。有真比例/多图格仍 fill 铺满。
    var fitsWhenAspectUnknown = false
    /// batch54（反馈1）：图到真实尺寸回报网格，
    /// 无宽高单图据此校正框比例一次。
    var onLoadedSize: ((CGSize) -> Void)? = nil
    @State private var revealed = false
    /// batch33（反馈5）：显示敏感内容开关，默认关。
    @AppStorage(UnifiedFeedSettings.showSensitiveContentKey)
    private var showSensitiveContent = false
    private var sensitiveRevealed: Bool {
        revealed || showSensitiveContent
    }
    @State private var fullScreen = false
    /// batch53（反馈1）：比例未知图到后判定超长
    /// （高>2.5×宽，如知乎长截图无宽高数据）。
    @State private var loadedIsLong = false
    private var isLong: Bool { media.isLongImage || loadedIsLong }
    /// batch27（反馈8）：每格独立 Zoom 命名空间，源/目标
    /// 同 id（media.id）配对。batch25 曾去掉信息流每格
    /// 转场源，全屏退化系统上浮/下沉；现恢复原生 Zoom，
    /// 残影根因（热评撑高/逐批重排）已在 batch25/26 修。
    @Namespace private var zoomNamespace

    var body: some View {
        // batch18（反馈11）：占位色定框、图片走 overlay 不参与
        // 定尺寸，contentShape 锁死热区，溢出不再盖住正文。
        Color.secondary.opacity(0.12)
            .overlay {
                // batch25：thumb 档三级缓存，内存命中首帧直显。
                // batch53（反馈1）：超长图满宽 fill 顶部
                // 裁切（此前比例未知走 fit，整图缩成细线）；
                // 普通比例未知图仍 fit 不裁边（batch35）。
                UnifiedCachedImage(
                    url: media.displayURL, tier: .thumb,
                    contentMode: isLong ? .fill
                        : (fitsWhenAspectUnknown
                            && media.aspectRatio == nil
                            ? .fit : .fill),
                    placeholderSystemImage: "photo.badge.exclamationmark",
                    alignment: isLong ? .top : .center,
                    onImageSize: { size in
                        if size.width > 0,
                           size.height > size.width * 2.5 {
                            loadedIsLong = true
                        }
                        onLoadedSize?(size)
                    })
            }
            .overlay {
                if media.isSensitive && !sensitiveRevealed {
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
                } else if isLong {
                    // batch53（反馈1）：长图标记右下角。
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("长图")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.55),
                                            in: Capsule())
                                .padding(8)
                        }
                    }
                    .allowsHitTesting(false)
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
            .matchedTransitionSource(id: media.id, in: zoomNamespace)
            .onTapGesture {
                if opensBrowser, media.kind != .video,
                   !media.isSensitive || sensitiveRevealed {
                    fullScreen = true
                }
            }
            .fullScreenCover(isPresented: $fullScreen) {
                UnifiedImageBrowser(media: browserMedia ?? [media],
                                    initialIndex: browserIndex)
                    .navigationTransition(.zoom(
                        sourceID: media.id, in: zoomNamespace))
            }
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            Color.secondary.opacity(0.12)
            Image(systemName: systemImage).foregroundStyle(.secondary)
        }
    }
}

/// batch23（Gemini 多图参数）：按容器宽 W 公式计算每格
/// rect，间距恒 4pt，不硬编码屏宽。W=362（402 屏宽 −
/// 卡边距 7×2 − 卡内 13×2）时：2 列格 179、3 列格 118。
/// 1 图通栏高按原比例钳制 0.75–1.75，方图封顶 340、
/// 竖图封顶 450；2 图 2 列方格；3 图左主图 + 右双拼；
/// 4 图 2x2；5 图上 3 下 2（下行同高铺满）；6 图 3x2；
/// 7–9 图 3x3 左对齐；调用方封顶 9 格，第 9 格叠 +n。
/// 单视频同 1 图规则通栏钳制（封面填满格裁切）。
enum UnifiedMediaGridGeometry {
    static let spacing: CGFloat = 4

    static func rects(count: Int, width: CGFloat,
                      singleAspect: Double?) -> [CGRect] {
        let g = spacing
        let cell2 = (width - g) / 2
        let cell3 = (width - 2 * g) / 3
        switch count {
        case 1:
            // batch54（反馈1）：普通竖图真实比例锁框
            // +高封顶 450，封顶后收窄居中不裁边
            // （此前比例钳 0.75 后 fill 大幅裁切、
            // 占大半屏）；超长图（高宽比>2.5）才
            // 满宽高 450 顶部裁切+长图标记；宽图
            // 钳制不变。
            let raw = singleAspect ?? 4.0 / 3.0
            if raw < 0.4 {
                return [CGRect(x: 0, y: 0, width: width,
                               height: min(width * 1.25, 450))]
            }
            let ratio = min(max(raw, 0.4), 1.75)
            let cap: CGFloat = ratio < 0.9 ? 450 : 340
            let height = min(width / CGFloat(ratio), cap)
            let cellWidth = min(width, height * CGFloat(ratio))
            return [CGRect(x: (width - cellWidth) / 2, y: 0,
                           width: cellWidth, height: height)]
        case 2:
            return [CGRect(x: 0, y: 0, width: cell2, height: cell2),
                    CGRect(x: cell2 + g, y: 0, width: cell2, height: cell2)]
        case 3:
            // W=362 时右宽 119.3、左宽/总高 238.7、右高 117.3，
            // 与参数 239x238 + 119x117 的取整差 <1pt。
            let rightWidth = (width - g) / 3
            let leftWidth = width - g - rightWidth
            let rightHeight = (leftWidth - g) / 2
            return [CGRect(x: 0, y: 0, width: leftWidth, height: leftWidth),
                    CGRect(x: leftWidth + g, y: 0,
                           width: rightWidth, height: rightHeight),
                    CGRect(x: leftWidth + g, y: rightHeight + g,
                           width: rightWidth, height: rightHeight)]
        case 4:
            return (0..<4).map { index in
                CGRect(x: CGFloat(index % 2) * (cell2 + g),
                       y: CGFloat(index / 2) * (cell2 + g),
                       width: cell2, height: cell2)
            }
        case 5:
            var result = (0..<3).map { index in
                CGRect(x: CGFloat(index) * (cell3 + g), y: 0,
                       width: cell3, height: cell3)
            }
            result += (0..<2).map { index in
                CGRect(x: CGFloat(index) * (cell2 + g), y: cell3 + g,
                       width: cell2, height: cell3)
            }
            return result
        default:
            // 6 图 3x2、7–9 图 3x3，不满行左对齐。
            return (0..<count).map { index in
                CGRect(x: CGFloat(index % 3) * (cell3 + g),
                       y: CGFloat(index / 3) * (cell3 + g),
                       width: cell3, height: cell3)
            }
        }
    }

    static func height(count: Int, width: CGFloat,
                       singleAspect: Double?) -> CGFloat {
        rects(count: count, width: width, singleAspect: singleAspect)
            .map(\.maxY).max() ?? 0
    }
}

/// 原生 Layout 承载公式排版：宽度取容器提案，高度由公式
/// 定死，异步加载图片不改卡高（batch20 残影防线不破）。
struct UnifiedMediaGridLayout: Layout {
    let count: Int
    let singleAspect: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let width = resolvedWidth(proposal)
        return CGSize(
            width: width,
            height: UnifiedMediaGridGeometry.height(
                count: count, width: width, singleAspect: singleAspect))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        let rects = UnifiedMediaGridGeometry.rects(
            count: count, width: bounds.width, singleAspect: singleAspect)
        for (index, subview) in subviews.enumerated() {
            guard index < rects.count else { continue }
            let rect = rects[index]
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX,
                            y: bounds.minY + rect.minY),
                proposal: ProposedViewSize(width: rect.width,
                                           height: rect.height))
        }
    }

    private func resolvedWidth(_ proposal: ProposedViewSize) -> CGFloat {
        if let width = proposal.width, width.isFinite, width > 0 {
            return width
        }
        return 362
    }
}

struct UnifiedMediaGrid: View {
    let media: [UnifiedMedia]
    /// batch54（反馈1）：无宽高单图图到后真实比例，
    /// 校正框一次（知乎图普遍无宽高，此前 4:3 猜框
    /// fit/fill 比例全错）；内存缓存命中首帧即用。
    @State private var loadedSingleAspect: Double?

    private var singleAspect: Double? {
        guard media.count == 1 else { return nil }
        if let aspect = media[0].aspectRatio { return aspect }
        if let loadedSingleAspect { return loadedSingleAspect }
        if let cached = UnifiedImagePipeline.shared
            .memoryImage(url: media[0].displayURL, tier: .thumb),
           cached.size.height > 0 {
            return Double(cached.size.width / cached.size.height)
        }
        return nil
    }

    var body: some View {
        // batch23：Gemini 参数公式排版（见 Geometry 注释），
        // 间距 4pt，外角圆角 12、内角 2，点按整组浏览定位本张。
        let shown = Array(media.prefix(9))
        UnifiedMediaGridLayout(
            count: shown.count,
            singleAspect: singleAspect
        ) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                cellView(item, index: index, count: shown.count)
            }
        }
    }

    @ViewBuilder
    private func cellView(_ item: UnifiedMedia, index: Int,
                          count: Int) -> some View {
        let radii = cornerRadii(index: index, count: count)
        ZStack {
            if item.kind == .video {
                UnifiedVideoView(media: item, cornerRadius: 2,
                                 fillsFrame: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                UnifiedImageView(
                    media: item, cornerRadii: radii,
                    browserMedia: media, browserIndex: index,
                    fitsWhenAspectUnknown: count == 1
                        && singleAspect == nil,
                    onLoadedSize: { size in
                        guard count == 1,
                              item.aspectRatio == nil,
                              loadedSingleAspect == nil,
                              size.width > 0, size.height > 0
                        else { return }
                        withAnimation(.smooth(duration: 0.25)) {
                            loadedSingleAspect = Double(
                                size.width / size.height)
                        }
                    })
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

    /// 外角 12、内角 2：以名义宽 362 的 rect 判定贴边，
    /// 贴边格局与实际容器宽无关。
    private func cornerRadii(index: Int, count: Int) -> RectangleCornerRadii {
        let width: CGFloat = 362
        let rects = UnifiedMediaGridGeometry.rects(
            count: count, width: width, singleAspect: nil)
        guard index < rects.count else {
            return RectangleCornerRadii(
                topLeading: 2, bottomLeading: 2,
                bottomTrailing: 2, topTrailing: 2)
        }
        let rect = rects[index]
        let totalHeight = rects.map(\.maxY).max() ?? 0
        let eps: CGFloat = 0.5
        return RectangleCornerRadii(
            topLeading: rect.minX < eps && rect.minY < eps ? 12 : 2,
            bottomLeading: rect.minX < eps
                && rect.maxY > totalHeight - eps ? 12 : 2,
            bottomTrailing: rect.maxX > width - eps
                && rect.maxY > totalHeight - eps ? 12 : 2,
            topTrailing: rect.maxX > width - eps
                && rect.minY < eps ? 12 : 2)
    }
}

/// 统一视频播放器（反馈8）：封面 + 点按解析播放。
/// videoRef 优先取显式参数（正文块），其次 media.videoRef；
/// 都缺失时如实提示地址不可用。敏感视频先遮罩点显。
/// 播放失败（解析抛错）显示错误+重试，不无限转圈。
/// batch36 补充：保存视频到相册（原生相册 addOnly 权限）。
/// 解析真播放地址后下载到临时文件再写相册；HLS(m3u8)
/// 不是单文件无法直存，如实报错不假成功。
enum UnifiedVideoSaver {
    /// 解析真播放地址（保存/SenPlayer 共用）。
    static func resolvedURL(media: UnifiedMedia?,
                            videoRef: String?,
                            platform: UnifiedPlatform?)
        async throws -> URL
    {
        let ref = videoRef ?? media?.videoRef
        if let ref {
            let resolvedPlatform = platform
                ?? (ref.hasPrefix("zhihu|") ? .zhihu : .weibo)
            return try await UnifiedProviderRegistry
                .provider(for: resolvedPlatform)
                .resolveVideoURL(ref: ref)
        }
        if let media,
           ["mp4", "mov", "m3u8"].contains(
            media.url.pathExtension.lowercased()) {
            return media.url
        }
        throw UnifiedError.unsupported("视频地址不可用")
    }

    /// batch41（反馈3）：SenPlayer scheme 真机装了
    /// 也不生效，改提取真播放直链复制到剪贴板，
    /// 用户粘到播放器自己打开；成功提示已复制。
    @MainActor
    static func copyDirectLink(media: UnifiedMedia?,
                               videoRef: String?,
                               platform: UnifiedPlatform?)
        async -> String
    {
        do {
            let url = try await resolvedURL(
                media: media, videoRef: videoRef, platform: platform)
            UIPasteboard.general.string = url.absoluteString
            return "已复制直链"
        } catch {
            return "直链提取失败：\(error.localizedDescription)"
        }
    }

    static func save(media: UnifiedMedia?,
                     videoRef: String?,
                     platform: UnifiedPlatform?) async -> String {
        let ref = videoRef ?? media?.videoRef
        let url: URL
        if let ref {
            let resolvedPlatform = platform
                ?? (ref.hasPrefix("zhihu|") ? .zhihu : .weibo)
            do {
                url = try await UnifiedProviderRegistry
                    .provider(for: resolvedPlatform)
                    .resolveVideoURL(ref: ref)
            } catch {
                return "视频地址解析失败：\(error.localizedDescription)"
            }
        } else if let media,
                  ["mp4", "mov"].contains(
                    media.url.pathExtension.lowercased()) {
            url = media.url
        } else {
            return "视频地址不可用，无法保存"
        }
        if url.pathExtension.lowercased() == "m3u8"
            || url.absoluteString.contains(".m3u8") {
            return "该视频为流媒体(m3u8)，暂不支持保存到相册"
        }
        do {
            let (tempURL, response) = try await URLSession.shared
                .download(from: url)
            let ext = url.pathExtension.isEmpty
                ? "mp4" : url.pathExtension
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "swifth-video-\(UUID().uuidString).\(ext)")
            try FileManager.default.moveItem(at: tempURL, to: fileURL)
            defer { try? FileManager.default.removeItem(at: fileURL) }
            _ = response
            let status = await PHPhotoLibrary
                .requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                return "未获得相册权限"
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(
                    atFileURL: fileURL)
            }
            return "已保存视频到相册"
        } catch {
            return "保存失败：\(error.localizedDescription)"
        }
    }
}

struct UnifiedVideoView: View {
    var media: UnifiedMedia? = nil
    var videoRef: String? = nil
    var platform: UnifiedPlatform? = nil
    var cornerRadius: CGFloat = 12
    /// batch23：网格格内填满裁切（封面同图片规则），
    /// 不再按视频原比例在格内 fit 留空；格外（详情正文/
    /// 全屏）保持原比例。错误提示改叠层，不撑高格子。
    var fillsFrame: Bool = false
    /// batch54（反馈4）：纯音频（X Space）——系统
    /// VideoPlayer 对音频流不显进度条，改自带
    /// 进度条/时长/拖动定位的音频播放器。
    var audioOnly: Bool = false
    var audioIsLive: Bool = false
    var audioTitle: String? = nil

    @State private var player: AVPlayer?
    @State private var fullScreenPlayer: AVPlayer?
    /// batch25（反馈5）：全屏视频上下滑动退出跟手位移。
    @State private var videoDismissDrag: CGSize = .zero
    @State private var isResolving = false
    @State private var errorMessage: String?
    /// batch36 补充：全屏长按保存视频。
    @State private var showingSaveVideo = false
    @State private var saveVideoMessage: String?
    /// batch41（反馈2）：保存进行中防重复点。
    @State private var isSavingVideo = false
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
    @AppStorage(UnifiedFeedSettings.showSensitiveContentKey)
    private var showSensitiveContent = false
    private var isSensitive: Bool {
        media?.isSensitive == true && !revealed && !showSensitiveContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            playerArea
            if let errorMessage, !fillsFrame {
                HStack(spacing: 12) {
                    Text(errorMessage)
                        .font(.footnote).foregroundStyle(.red)
                    Button("重试") { Task { await play() } }
                        .font(.footnote)
                }
            }
        }
        .onDisappear { player?.pause() }
        // batch24（真机反馈6）：卡片视频点击弹全屏播放
        // （原生 fullScreenCover + VideoPlayer），不再只在
        // 卡片小格内播。详情正文视频保持内嵌播放。
        .fullScreenCover(isPresented: Binding(
            get: { fullScreenPlayer != nil },
            set: { if !$0 {
                fullScreenPlayer?.pause()
                fullScreenPlayer = nil
            } })) {
            // batch25（反馈5）：去掉自加右上 X（与原生播放器
            // 控件交叠），退出走上下滑动跟手手势（位移/预测
            // 过阈值退出、未过回弹），与横向进度拖动按方向
            // 占优区分，不抢原生控件。
            ZStack {
                Color.black
                    .opacity(1 - min(abs(videoDismissDrag.height) / 400, 0.7))
                    .ignoresSafeArea()
                if let fullScreenPlayer {
                    if audioOnly {
                        UnifiedAudioPlayerView(
                            player: fullScreenPlayer,
                            isLive: audioIsLive,
                            title: audioTitle)
                            .offset(videoDismissDrag)
                    } else {
                        VideoPlayer(player: fullScreenPlayer)
                            .ignoresSafeArea()
                            .offset(videoDismissDrag)
                            .scaleEffect(
                                1 - min(abs(videoDismissDrag.height) / 900, 0.22))
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        guard abs(value.translation.height)
                                > abs(value.translation.width) * 1.2
                        else { return }
                        videoDismissDrag = CGSize(
                            width: value.translation.width * 0.35,
                            height: value.translation.height)
                    }
                    .onEnded { value in
                        let predicted = value.predictedEndTranslation.height
                        if abs(value.translation.height) > 120
                            || abs(predicted) > 220 {
                            fullScreenPlayer?.pause()
                            fullScreenPlayer = nil
                            videoDismissDrag = .zero
                        } else {
                            withAnimation(.spring(
                                response: 0.35, dampingFraction: 0.85)) {
                                videoDismissDrag = .zero
                            }
                        }
                    })
            .accessibilityAction(.escape) {
                fullScreenPlayer?.pause()
                fullScreenPlayer = nil
            }
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium)
                    .impactOccurred()
                showingSaveVideo = true
            }
            .confirmationDialog("视频", isPresented: $showingSaveVideo,
                                titleVisibility: .hidden) {
                Button("保存视频到相册") {
                    Task { await saveVideo() }
                }
                Button("提取直链并复制") {
                    Task { await copyDirectLink() }
                }
                Button("取消", role: .cancel) {}
            }
            // batch40（反馈1）：两钮此前右上与原生静音键
            // 重叠且点按被播放器控件层吞。移到底部右侧
            // 原生控件上方独立层（zIndex 最高、44 命中面、
            // contentShape 定形），避开静音/进度控件。
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 10) {
                    Button {
                        Task { await saveVideo() }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("保存视频到相册")
                    Button {
                        Task { await copyDirectLink() }
                    } label: {
                        Image(systemName: "link")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("提取视频直链并复制")
                }
                .padding(.trailing, 16)
                .padding(.bottom, 96)
                .zIndex(10)
            }
            .overlay(alignment: .bottom) {
                if let toast = saveVideoMessage {
                    Text(toast).font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 32)
                        .task(id: toast) {
                            // 开始下载提示留到结果出来再收。
                            guard !toast.hasPrefix("开始下载")
                            else { return }
                            try? await Task.sleep(for: .seconds(2.5))
                            if saveVideoMessage == toast {
                                saveVideoMessage = nil
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private var playerArea: some View {
        // batch27（反馈9 视频封面溢出）：封面图 aspectRatio
        // .fill 无定框时上报尺寸超过网格格高，热评/三大键
        // 压在视频上、时长徽标溢出卡片。改占位色定框 +
        // overlay 播放层（同图片格口径），内容不参与定尺寸。
        Group {
            if fillsFrame {
                Color.secondary.opacity(0.12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { playerStack }
            } else {
                Color.secondary.opacity(0.12)
                    .aspectRatio(media?.aspectRatio ?? 16.0 / 9.0,
                                 contentMode: .fit)
                    .overlay { playerStack }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(alignment: .bottom) {
            if fillsFrame, let errorMessage {
                Text(errorMessage)
                    .font(.footnote).foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 8))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var playerStack: some View {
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
    }

    @ViewBuilder
    private var cover: some View {
        if let coverURL {
            UnifiedCachedImage(url: coverURL, tier: .thumb)
        } else {
            Color.secondary.opacity(0.12)
        }
    }

    /// batch41（反馈2）：点按生效立即弹开始下载，
    /// 下载/写相册完成换结果提示。
    private func saveVideo() async {
        guard !isSavingVideo else { return }
        isSavingVideo = true
        saveVideoMessage = "开始下载视频…"
        saveVideoMessage = await UnifiedVideoSaver.save(
            media: media, videoRef: effectiveRef,
            platform: platform)
        isSavingVideo = false
    }

    /// batch41（反馈3）：提取直链复制，提示已复制。
    private func copyDirectLink() async {
        saveVideoMessage = await UnifiedVideoSaver.copyDirectLink(
            media: media, videoRef: effectiveRef,
            platform: platform)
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
            errorMessage = nil
            if fillsFrame {
                // 卡片格内点击：全屏播放。
                fullScreenPlayer = player
            } else {
                self.player = player
            }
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

/// batch54（反馈4）：纯音频播放器（X Space）。
/// 进度条+已播/总时长+拖动定位；直播/时长未知
/// 显直播状态不显假进度。原生 Slider/按钮。
struct UnifiedAudioPlayerView: View {
    let player: AVPlayer
    var isLive: Bool = false
    var title: String? = nil
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = true
    @State private var scrubbing = false
    @State private var observer: Any?

    private var live: Bool {
        isLive || !(duration > 0 && duration.isFinite)
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: "waveform")
                .font(.system(size: 72))
                .foregroundStyle(Color.unifiedAccent)
            Text(title?.isEmpty == false ? title! : "X Space")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if live {
                Label("直播中", systemImage: "dot.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                Text(Self.timeText(current))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                VStack(spacing: 8) {
                    Slider(value: Binding(
                        get: { min(current, duration) },
                        set: { current = $0 }),
                           in: 0...max(duration, 1)) { editing in
                        scrubbing = editing
                        if !editing {
                            player.seek(to: CMTime(
                                seconds: current,
                                preferredTimescale: 600))
                        }
                    }
                    .tint(Color.unifiedAccent)
                    HStack {
                        Text(Self.timeText(current))
                        Spacer()
                        Text(Self.timeText(duration))
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                }
            }
            Button {
                if isPlaying {
                    player.pause()
                } else {
                    player.play()
                }
                isPlaying.toggle()
            } label: {
                Image(systemName: isPlaying
                      ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "暂停" : "播放")
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isPlaying = player.rate > 0
            observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.5,
                                    preferredTimescale: 600),
                queue: .main) { time in
                    Task { @MainActor in
                        if !scrubbing {
                            current = time.seconds.isFinite
                                ? time.seconds : 0
                        }
                        if let item = player.currentItem {
                            let d = item.duration.seconds
                            duration = d.isFinite ? d : 0
                        }
                        isPlaying = player.rate > 0
                    }
                }
        }
        .onDisappear {
            if let observer {
                player.removeTimeObserver(observer)
                self.observer = nil
            }
        }
    }

    static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        if total >= 3600 {
            return String(format: "%d:%02d:%02d",
                          total / 3600, total % 3600 / 60,
                          total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct UnifiedImageBrowser: View {
    let media: [UnifiedMedia]
    @State var initialIndex: Int
    @Environment(\.dismiss) private var dismiss
    @State private var saveMessage: String?
    /// batch18（反馈7）：长按浮层保存钮位置（手指处、边缘钳制）。
    @State private var saveOverlay: (item: UnifiedMedia, point: CGPoint)?
    /// batch19（真机反馈9）：上下滑动退出跟手位移。
    @State private var dismissDrag: CGSize = .zero
    /// batch79：已放大（或长图可纵滚）的页，上下拖
    /// 归图片平移/滚动，不触发拖拽退出。
    @State private var zoomedPages: Set<Int> = []

    var body: some View {
        // batch27（反馈8）：去掉内嵌 NavigationStack——
        // Zoom 转场目标是整栈时 morph 不生效退化上浮/下沉；
        // 关闭钮改右上悬浮原生玻璃圆。
            GeometryReader { geo in
                ZStack {
                    // 跟手拖动时黑底同步变淡，露出下层页面。
                    Color.black
                        .opacity(1 - min(abs(dismissDrag.height) / 400, 0.7))
                        .ignoresSafeArea()
                    TabView(selection: $initialIndex) {
                        ForEach(Array(media.enumerated()), id: \.element.id) { index, item in
                            if item.kind == .video {
                                UnifiedVideoView(media: item)
                                    .padding(.horizontal, 8)
                                    .tag(index)
                                    .onLongPressGesture(
                                        minimumDuration: 0.45) {
                                        UIImpactFeedbackGenerator(
                                            style: .medium)
                                            .impactOccurred()
                                        saveOverlay = (item, CGPoint(
                                            x: geo.size.width / 2,
                                            y: geo.size.height / 2))
                                    }
                            } else {
                                // batch53（反馈1）：超长图全屏
                                // 上下滚动看全图（满宽按真实
                                // 比例展开），普通图 fit 全显。
                                // batch79：系统 UIScrollView
                                // 原生缩放——双指跟手捏合、
                                // 双击定点放大/还原、放大后
                                // 拖动平移；单击退出、长按
                                // 保存钮在手指处（手势在
                                // UIKit 层互斥判定，单击等
                                // 双击失败才触发）。
                                UnifiedBrowserImagePage(
                                    item: item,
                                    onSingleTap: {
                                        if saveOverlay != nil {
                                            saveOverlay = nil
                                        } else {
                                            dismiss()
                                        }
                                    },
                                    onLongPress: { location in
                                        UIImpactFeedbackGenerator(
                                            style: .medium)
                                            .impactOccurred()
                                        saveOverlay = (item, clamped(
                                            location, in: geo.size))
                                    },
                                    onZoomChanged: { zoomed in
                                        if zoomed {
                                            zoomedPages.insert(index)
                                        } else {
                                            zoomedPages.remove(index)
                                        }
                                    })
                                .frame(maxWidth: .infinity,
                                       maxHeight: .infinity)
                                .tag(index)
                            }
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .always : .never))
                    // batch19（真机反馈9）：上下拖动跟手位移+缩小，
                    // 松手过阈值（位移120或预测落点220）退出、
                    // 未过弹簧回弹。与横向翻页（横向占优不接管）、
                    // 单击退出（minimumDistance 12 不误触）、
                    // 长按保存（静止长按才触发）共存。
                    .offset(dismissDrag)
                    .scaleEffect(1 - min(abs(dismissDrag.height) / 900, 0.22))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                guard !zoomedPages
                                        .contains(initialIndex),
                                      abs(value.translation.height)
                                        > abs(value.translation.width) * 1.2
                                else { return }
                                saveOverlay = nil
                                dismissDrag = CGSize(
                                    width: value.translation.width * 0.35,
                                    height: value.translation.height)
                            }
                            .onEnded { value in
                                let predicted = value
                                    .predictedEndTranslation.height
                                if abs(value.translation.height) > 120
                                    || abs(predicted) > 220 {
                                    dismiss()
                                } else {
                                    withAnimation(.spring(
                                        response: 0.35,
                                        dampingFraction: 0.85)) {
                                        dismissDrag = .zero
                                    }
                                }
                            })
                    if let saveOverlay {
                        Button {
                            let item = saveOverlay.item
                            self.saveOverlay = nil
                            Task { await saveOriginal(item) }
                        } label: {
                            Label(saveOverlay.item.kind == .video ? "保存视频" : "保存原图", systemImage: "square.and.arrow.down")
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
                        .task(id: saveMessage) {
                            // batch41（反馈2）：开始下载提示
                            // 留到结果出来，结果显 2.5 秒收。
                            guard !saveMessage.hasPrefix("开始下载")
                            else { return }
                            try? await Task.sleep(for: .seconds(2.5))
                            if self.saveMessage == saveMessage {
                                self.saveMessage = nil
                            }
                        }
                }
            }
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("关闭")
                .padding(.trailing, 16)
                .padding(.bottom, 96)
                .zIndex(10)
            }
    }

    /// 浮层中心钳制：不越界、避开上下工具栏/页码区约 60pt。
    private func clamped(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 82), max(size.width - 82, 82)),
            y: min(max(point.y, 82), max(size.height - 82, 82)))
    }
}

/// batch79：全屏单图页，系统 UIScrollView 原生
/// 缩放（SwiftUI 无原生捏合缩放容器，UIScrollView
/// 是系统方案）：双指跟手捏合、双击定点放大到
/// 2.5 倍/再双击还原、放大后拖动平移、惯性与
/// 边界回弹全系统行为。超长图满宽纵滚（batch53
/// 口径），同样可捏合放大。单击退出（等双击判定
/// 失败才触发，不误退）、长按保存钮出在手指处。
private struct UnifiedBrowserImagePage: View {
    let item: UnifiedMedia
    var onSingleTap: () -> Void
    var onLongPress: (CGPoint) -> Void
    var onZoomChanged: (Bool) -> Void

    var body: some View {
        UnifiedZoomableImageView(
            item: item, onSingleTap: onSingleTap,
            onLongPress: onLongPress,
            onZoomChanged: onZoomChanged)
    }
}

private struct UnifiedZoomableImageView: UIViewRepresentable {
    let item: UnifiedMedia
    var onSingleTap: () -> Void
    var onLongPress: (CGPoint) -> Void
    var onZoomChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let coordinator = context.coordinator
        let scrollView = ZoomScrollView()
        scrollView.delegate = coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .clear
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)
        coordinator.scrollView = scrollView
        coordinator.imageView = imageView
        scrollView.onLayout = { [weak coordinator] in
            coordinator?.layoutImage()
        }

        let doubleTap = UITapGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        let longPress = UILongPressGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        scrollView.addGestureRecognizer(longPress)

        coordinator.update(item: item, onSingleTap: onSingleTap,
                           onLongPress: onLongPress,
                           onZoomChanged: onZoomChanged)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView,
                      context: Context) {
        context.coordinator.update(
            item: item, onSingleTap: onSingleTap,
            onLongPress: onLongPress,
            onZoomChanged: onZoomChanged)
    }

    static func dismantleUIView(_ scrollView: UIScrollView,
                                coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
    }

    /// layoutSubviews 回调宿主（旋转/尺寸变化重排）。
    final class ZoomScrollView: UIScrollView {
        var onLayout: (() -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: UIScrollView?
        weak var imageView: UIImageView?
        var loadTask: Task<Void, Never>?
        private var currentURL: URL?
        private var imageSize: CGSize?
        private var lastBoundsSize: CGSize = .zero
        private var onSingleTap: () -> Void = {}
        private var onLongPress: (CGPoint) -> Void = { _ in }
        private var onZoomChanged: (Bool) -> Void = { _ in }
        private var reportedZoomed = false

        private var isLongImage: Bool {
            guard let imageSize, imageSize.width > 0
            else { return false }
            return imageSize.height > imageSize.width * 2.5
        }

        func update(item: UnifiedMedia,
                    onSingleTap: @escaping () -> Void,
                    onLongPress: @escaping (CGPoint) -> Void,
                    onZoomChanged: @escaping (Bool) -> Void) {
            self.onSingleTap = onSingleTap
            self.onLongPress = onLongPress
            self.onZoomChanged = onZoomChanged
            guard currentURL != item.url else { return }
            currentURL = item.url
            loadTask?.cancel()
            // 缩略图先垫底（内存命中零闪烁），原图随后换上。
            if let thumb = UnifiedImagePipeline.shared
                .memoryImage(url: item.displayURL, tier: .thumb) {
                setImage(thumb)
            } else if let aspect = item.aspectRatio,
                      aspect > 0 {
                imageSize = CGSize(width: aspect, height: 1)
                layoutImage(force: true)
            }
            let url = item.url
            let displayURL = item.displayURL
            loadTask = Task { @MainActor [weak self] in
                if self?.imageView?.image == nil,
                   let thumb = await UnifiedImagePipeline.shared
                    .image(url: displayURL, tier: .thumb) {
                    self?.setImage(thumb)
                }
                if let full = await UnifiedImagePipeline.shared
                    .image(url: url, tier: .full) {
                    self?.setImage(full)
                } else if self?.imageView?.image == nil {
                    self?.imageView?.image = UIImage(
                        systemName:
                            "photo.badge.exclamationmark")
                    self?.imageView?.tintColor = .systemGray
                    self?.imageSize = CGSize(width: 1, height: 1)
                    self?.layoutImage(force: true)
                }
            }
        }

        private func setImage(_ image: UIImage) {
            imageView?.image = image
            imageSize = image.size
            layoutImage(force: true)
        }

        /// 按 bounds 算 fit 尺寸（长图满宽），居中
        /// contentInset；尺寸变化时重置缩放。
        func layoutImage(force: Bool = false) {
            guard let scrollView, let imageView,
                  let imageSize, imageSize.width > 0,
                  imageSize.height > 0,
                  scrollView.bounds.width > 0,
                  scrollView.bounds.height > 0
            else { return }
            let bounds = scrollView.bounds.size
            if bounds != lastBoundsSize {
                lastBoundsSize = bounds
                scrollView.setZoomScale(1, animated: false)
                scrollView.contentOffset = .zero
            } else if !force {
                return
            }
            let scale = isLongImage
                ? bounds.width / imageSize.width
                : min(bounds.width / imageSize.width,
                      bounds.height / imageSize.height)
            let fitted = CGSize(
                width: imageSize.width * scale,
                height: imageSize.height * scale)
            imageView.frame = CGRect(origin: .zero, size: fitted)
            scrollView.contentSize = fitted
            centerContent()
            reportZoomState()
        }

        private func centerContent() {
            guard let scrollView else { return }
            let bounds = scrollView.bounds.size
            let content = CGSize(
                width: scrollView.contentSize.width
                    * scrollView.zoomScale,
                height: scrollView.contentSize.height
                    * scrollView.zoomScale)
            scrollView.contentInset = UIEdgeInsets(
                top: max(0, (bounds.height - content.height) / 2),
                left: max(0, (bounds.width - content.width) / 2),
                bottom: max(0,
                            (bounds.height - content.height) / 2),
                right: max(0,
                           (bounds.width - content.width) / 2))
        }

        private func reportZoomState() {
            guard let scrollView else { return }
            let zoomed = scrollView.zoomScale > 1.01
                || isLongImage
            if zoomed != reportedZoomed {
                reportedZoomed = zoomed
                onZoomChanged(zoomed)
            }
        }

        func viewForZooming(in scrollView: UIScrollView)
            -> UIView?
        { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerContent()
            reportZoomState()
        }

        func scrollViewDidEndZooming(
            _ scrollView: UIScrollView, with view: UIView?,
            atScale scale: CGFloat
        ) {
            if scale < 1.01 {
                scrollView.setZoomScale(1, animated: true)
            }
            reportZoomState()
        }

        @objc func handleDoubleTap(
            _ recognizer: UITapGestureRecognizer
        ) {
            guard let scrollView, let imageView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1, animated: true)
                return
            }
            // 双击定点放大：以触点为中心 zoom 到 2.5 倍。
            let point = recognizer.location(in: imageView)
            let target: CGFloat = 2.5
            let size = CGSize(
                width: scrollView.bounds.width / target,
                height: scrollView.bounds.height / target)
            let rect = CGRect(
                x: point.x - size.width / 2,
                y: point.y - size.height / 2,
                width: size.width, height: size.height)
            scrollView.zoom(to: rect, animated: true)
        }

        @objc func handleSingleTap() { onSingleTap() }

        @objc func handleLongPress(
            _ recognizer: UILongPressGestureRecognizer
        ) {
            guard recognizer.state == .began,
                  let scrollView else { return }
            let location = recognizer.location(
                in: scrollView.superview ?? scrollView)
            onLongPress(location)
        }
    }
}

struct UnifiedAvatarView: View {
    let author: UnifiedAuthor
    var size: CGFloat = 40
    var body: some View {
        Color.secondary.opacity(0.15)
            .overlay {
                if author.avatarURL != nil {
                    UnifiedCachedImage(url: author.avatarURL, tier: .thumb)
                } else {
                    Text(String(author.name.prefix(1)))
                        .font(.headline).foregroundStyle(.secondary)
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
        if item.kind == .video {
            // batch41（反馈2）：点按生效立即提示开始下载。
            saveMessage = "开始下载视频…"
            saveMessage = await UnifiedVideoSaver.save(
                media: item, videoRef: item.videoRef, platform: nil)
            return saveMessage!
        }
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

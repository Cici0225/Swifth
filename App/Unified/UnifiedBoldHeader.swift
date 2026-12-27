import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// batch56/57：个人主页+话题类页面 MeloX 歌单大胆布局。
// 参考 youshen2/MeloX（GPL-3.0）PlaylistDetailContent、
// MusicCollectionDetailLayoutView 与
// ArtworkAccentColorProvider：大方图居中、名称/副行/数据
// 居中、底色三层（平均色混底+封面高斯模糊 0.22+
// 渐变罩）、玻璃圆钮+大黑胶囊。取色/模糊逻辑改写
// 自 MeloX 同名文件，保留出处标注。
// batch58 统一按 MeloX 源码公式（
/// StandardMusicCollectionDetailHero +
/// MusicCollectionPrimaryActions）：封面宽=屏宽×0.68
/// 上限 300、圆角 12、阴影黑 0.18 半径 18 y10；
/// 标题 title2 粗距图 24 横边 24、副 title3 距 8、
/// 数据 subheadline medium 距 7、操作排距 17 间距 14、
/// 圆钮系统 glass+large 图标框 30、关注胶囊
/// glassProminent capsule 最小宽 116 高 30 title3 粗
/// tint 黑/白随底色、整块顶 26 底 22。返回/右上
/// 分享+更多走系统导航栏工具栏玻璃尺寸，不自绘。

struct UnifiedArtworkPalette: Equatable, Sendable {
    var background: Color
    var prefersDark: Bool
    /// batch61（反馈6）：源平均色分量，解析时按
    /// 系统深浅封顶/保底，只留色相。
    var sourceR: Double = 0.88
    var sourceG: Double = 0.88
    var sourceB: Double = 0.88
    static let fallback = UnifiedArtworkPalette(
        background: Color(red: 0.88, green: 0.88, blue: 0.88),
        prefersDark: false)
    var colorScheme: ColorScheme {
        prefersDark ? .dark : .light
    }

    /// 跟随系统解析（琦琦选方案1）：黑夜底色亮度
    /// 封顶 0.16（取到白色也压回深底），白天亮度
    /// 保底 0.72；色相保留，文字对比度恒定方向。
    func resolved(for scheme: ColorScheme)
        -> UnifiedArtworkPalette
    {
        let source = SIMD3<Double>(sourceR, sourceG, sourceB)
        func luminance(_ c: SIMD3<Double>) -> Double {
            c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722
        }
        var bg: SIMD3<Double>
        let dark = scheme == .dark
        if dark {
            bg = source * 0.38
                + SIMD3<Double>(repeating: 0.055) * 0.62
            let lum = luminance(bg)
            if lum > 0.16 { bg *= 0.16 / lum }
        } else {
            bg = source * 0.30
                + SIMD3<Double>(repeating: 0.94) * 0.70
            let lum = luminance(bg)
            if lum < 0.72 {
                let t = (0.72 - lum) / max(0.01, 1 - lum)
                bg += (SIMD3<Double>(repeating: 1) - bg) * t
            }
        }
        return UnifiedArtworkPalette(
            background: Color(
                red: min(max(bg.x, 0), 1),
                green: min(max(bg.y, 0), 1),
                blue: min(max(bg.z, 0), 1)),
            prefersDark: dark,
            sourceR: sourceR, sourceG: sourceG,
            sourceB: sourceB)
    }
}

/// MeloX ArtworkDetailAssets 对应物：palette + 模糊底图。
struct UnifiedArtworkAssets: @unchecked Sendable {
    var palette: UnifiedArtworkPalette
    var blurredImage: CGImage?
    static let fallback = UnifiedArtworkAssets(
        palette: .fallback, blurredImage: nil)

    /// batch61：按系统深浅解析 palette（模糊图不变，
    /// backdrop 按 prefersDark 调罩层压亮）。
    func resolved(for scheme: ColorScheme)
        -> UnifiedArtworkAssets
    {
        UnifiedArtworkAssets(
            palette: palette.resolved(for: scheme),
            blurredImage: blurredImage)
    }
}

/// MeloX 取色：缩 160、CoreImage 区域平均、亮度<0.52
/// 深底（主色×0.38+0.055×0.62）否则浅底
/// （主色×0.30+0.94×0.70）；模糊底图高斯半径 18；
/// NSCache 缓存（80 个 / 12MB，同 MeloX）。
actor UnifiedArtworkPaletteProvider {
    static let shared = UnifiedArtworkPaletteProvider()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let cache = NSCache<NSURL, AssetsBox>()

    private final class AssetsBox: NSObject, @unchecked Sendable {
        let assets: UnifiedArtworkAssets
        init(_ a: UnifiedArtworkAssets) { assets = a }
    }

    init() {
        cache.countLimit = 80
        cache.totalCostLimit = 12 * 1_024 * 1_024
    }

    func palette(for url: URL?) async -> UnifiedArtworkPalette {
        await assets(for: url).palette
    }

    func assets(for url: URL?) async -> UnifiedArtworkAssets {
        guard let url else { return .fallback }
        if let hit = cache.object(forKey: url as NSURL) {
            return hit.assets
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = CIImage(data: data,
                                  options: [.applyOrientationProperty: true])
        else { return .fallback }
        let prepared = downsampled(image)
        let source = averageColor(of: prepared)
        let luminance = source.x * 0.2126 + source.y * 0.7152
            + source.z * 0.0722
        let dark = luminance < 0.52
        let bg: SIMD3<Double> = dark
            ? source * 0.38 + SIMD3<Double>(repeating: 0.055) * 0.62
            : source * 0.30 + SIMD3<Double>(repeating: 0.94) * 0.70
        let palette = UnifiedArtworkPalette(
            background: Color(red: min(max(bg.x, 0), 1),
                              green: min(max(bg.y, 0), 1),
                              blue: min(max(bg.z, 0), 1)),
            prefersDark: dark,
            sourceR: source.x, sourceG: source.y,
            sourceB: source.z)
        let assets = UnifiedArtworkAssets(
            palette: palette,
            blurredImage: blurredBackdrop(from: prepared))
        let cost = assets.blurredImage.map {
            $0.width * $0.height * 4
        } ?? 0
        cache.setObject(AssetsBox(assets), forKey: url as NSURL,
                        cost: cost)
        return assets
    }

    private func downsampled(_ image: CIImage) -> CIImage {
        let maxDim = max(image.extent.width, image.extent.height)
        guard maxDim > 160 else { return image }
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(160 / maxDim)
        filter.aspectRatio = 1
        return filter.outputImage ?? image
    }

    /// MeloX makeBlurredBackdrop：高斯模糊半径 18。
    private func blurredBackdrop(from image: CIImage) -> CGImage? {
        let extent = image.extent.integral
        guard !extent.isEmpty, !extent.isInfinite else { return nil }
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = image.clampedToExtent()
        filter.radius = 18
        guard let output = filter.outputImage?.cropped(to: extent)
        else { return nil }
        return context.createCGImage(
            output, from: extent, format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    private func averageColor(of image: CIImage) -> SIMD3<Double> {
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = image.extent
        guard let output = filter.outputImage else {
            return SIMD3<Double>(repeating: 0.86)
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8,
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return SIMD3<Double>(Double(pixel[0]) / 255,
                             Double(pixel[1]) / 255,
                             Double(pixel[2]) / 255)
    }
}

/// batch57 底色三层（MeloX MusicCollectionArtworkBackdrop）：
/// 混底色 + 封面模糊图 0.22 + 渐变罩（深黑
/// 0.08→0.24→0.40 / 浅白 0.06→0.16→0.30）。
/// 详情/主页/话题类页面共用，整页 colorScheme 随底色。
struct UnifiedArtworkBackdrop: View {
    var assets: UnifiedArtworkAssets

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                assets.palette.background
                if let blurred = assets.blurredImage {
                    Image(decorative: blurred, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width,
                               height: proxy.size.height)
                        .opacity(assets.palette.prefersDark ? 0.12 : 0.22)
                        .transition(.opacity)
                }
                LinearGradient(
                    colors: overlayColors,
                    startPoint: .top, endPoint: .bottom)
            }
            .frame(width: proxy.size.width,
                   height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var overlayColors: [Color] {
        if assets.palette.prefersDark {
            // batch61：黑夜模糊图可能偏白，罩层加深
            // 防整页被亮图带白。
            return [.black.opacity(0.25), .black.opacity(0.40),
                    .black.opacity(0.55)]
        }
        return [.white.opacity(0.06), .white.opacity(0.16),
                .white.opacity(0.30)]
    }
}

/// 大胆顶栏（batch58 MeloX 源码公式）：大方图 /
/// 名称·副行·简介·数据居中 / 笔记·关注胶囊·屏蔽，
/// 已有笔记在操作排下回显点按编辑。不收缩，随页面
/// 正常滑动（宿主放进滚动容器内）；返回与分享+更多
/// 由宿主系统工具栏承担（unifiedBoldToolbar）。
/// below 放数据行后、操作排前的入口（主页关注/
/// 粉丝列表；话题页热门/最新胶囊在横滑容器外，
/// 不走 below，见 UnifiedTopicClassPage batch59）。
struct UnifiedBoldHeader<Below: View>: View {
    var imageURL: URL?
    var customImage: UIImage?
    var placeholder: String
    var name: String
    var subtitle: String?
    var stats: String?
    var bio: String?
    var following: Bool
    var blocked: Bool
    var shareURL: URL?
    var notePost: UnifiedPost
    var onBack: () -> Void
    var onToggleFollow: () -> Void
    var onToggleBlock: () -> Void
    var onAssets: (UnifiedArtworkAssets) -> Void = { _ in }
    @ViewBuilder var below: () -> Below

    @State private var palette = UnifiedArtworkPalette.fallback
    @Environment(\.colorScheme) private var systemScheme
    /// batch61：关注钮 tint/笔记 sheet 深浅跟随系统。
    private var resolvedPalette: UnifiedArtworkPalette {
        palette.resolved(for: systemScheme)
    }
    @State private var showingNote = false
    /// batch59（反馈2）：笔记 sheet 深浅在打开瞬间
    /// 捕获当前页 palette scheme 定死——sheet 是独立
    /// 呈现层，不继承页面 environment colorScheme，
    /// 此前跟全局外观（白昼）再被页面深底带跳黑夜；
    /// 捕获后 palette 后到/变化也不在 sheet 内跳变。
    @State private var noteSheetScheme: ColorScheme = .light
    @State private var store = UnifiedLocalStore.shared

    private func openNote() {
        noteSheetScheme = resolvedPalette.colorScheme
        showingNote = true
    }

    /// batch58：该作者/话题已有笔记（回显+编辑入口）。
    private var existingNote: UnifiedNoteRecord? {
        store.note(for: notePost)
    }

    var body: some View {
        VStack(spacing: 0) {
            // batch59（反馈1）：强制 1:1 方裁切。占位色
            // 定框（宽=容器宽×0.68 上限 300、高同宽），
            // 图片走 overlay 不参与定尺寸——此前图片本体
            // 进 aspectRatio(.fit)，非方头像/图标的内在
            // 比例撑高/拉长框。overlay 内 fill 居中裁切，
            // 原比例不拉长；圆角 12、阴影同 MeloX 公式。
            Color.secondary.opacity(0.12)
                // 先定 1:1 比、再定宽（高随宽同值）；
                // 顺序反了 aspectRatio 拿到未定提案会
                // 按内容内在尺寸算高，非方图即拉长。
                .aspectRatio(1, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { width, _ in
                    min(width * 0.68, 300)
                }
                .overlay {
                    if let customImage {
                        Image(uiImage: customImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity,
                                   maxHeight: .infinity)
                            .clipped()
                    } else if let imageURL {
                        UnifiedCachedImage(
                            url: UnifiedTopicClassPage
                                .httpsUpgraded(imageURL),
                            tier: .thumb,
                            contentMode: .fill,
                            // batch59 补充13：图标抓取失败
                            // 显占位符号不定格灰块，刷新
                            // 重试成功后自动换图。
                            placeholderSystemImage:
                                placeholder == "#" ? "number"
                                    : "person.crop.circle",
                            alignment: .center)
                            .id(imageURL.absoluteString)
                    } else {
                        Text(placeholder)
                            .font(.system(size: 96, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.18),
                        radius: 18, y: 10)

            Text(name)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 24)
                .padding(.top, 24)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.title3)
                    .lineLimit(1)
                    .padding(.top, 8)
            }
            // batch59（反馈4）：文字调序——昵称、签名
            // （bio）、关注/粉丝/发布数据行、关注/粉丝
            // 列表入口（below）；操作排（笔记/关注/
            // 屏蔽）位置与次序保持既定，在入口之后。
            if let bio, !bio.isEmpty {
                Text(bio)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 32)
                    .padding(.top, 10)
            }
            if let stats, !stats.isEmpty {
                Text(stats)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 7)
            }

            below()

            // MeloX MusicCollectionPrimaryActions：间距
            // 14，圆钮 glass+large 图标框 30，关注
            // glassProminent capsule 最小 116×30。
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 14) {
                    // batch60（反馈1）：笔记改图标、
                    // 中性色不应用主题色。
                    Button { openNote() } label: {
                        Image(systemName: "note.text")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .accessibilityLabel(
                        existingNote == nil ? "记笔记" : "编辑笔记")

                    // batch59 补充11：关注/屏蔽唯一组件
                    // （大胆版即本组件 large 档）。
                    UnifiedFollowButton(
                        following: following,
                        controlSize: .large,
                        prefersDarkBackground: resolvedPalette.prefersDark,
                        action: onToggleFollow)

                    UnifiedBlockButton(
                        blocked: blocked, kind: .author,
                        controlSize: .large,
                        action: onToggleBlock)
                }
            }
            .padding(.top, 17)

            // batch58：已有笔记回显，点按进编辑。
            if let note = existingNote {
                Button { openNote() } label: {
                    VStack(spacing: 4) {
                        Text("我的笔记")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(note.headline)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 32)
                .padding(.top, 17)
                .accessibilityLabel("我的笔记，点按编辑")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
        .padding(.bottom, 22)
        .task(id: imageURL?.absoluteString) {
            let a = await UnifiedArtworkPaletteProvider.shared
                .assets(for: imageURL.map(
                    UnifiedTopicClassPage.httpsUpgraded))
            palette = a.palette
            onAssets(a)
        }
        .sheet(isPresented: $showingNote) {
            // batch59（反馈2）：打开即定——绑打开瞬间
            // 捕获的页面 palette scheme，不跟全局外观
            // 白昼、也不随 palette 后到跳黑夜。
            UnifiedNoteEditorView(post: notePost)
                .preferredColorScheme(noteSheetScheme)
        }
    }
}

/// batch58：返回/分享+更多走系统导航栏工具栏
/// （MeloX 同：toolbarBackground hidden + 系统
/// 玻璃尺寸），不再自绘顶排、不切边。返回用系统
/// 返回钮（宿主不隐藏），此处只挂右上分享+更多。
struct UnifiedBoldToolbarModifier: ViewModifier {
    var name: String
    var shareURL: URL?
    var palette: UnifiedArtworkPalette
    @State private var copied = false

    func body(content: Content) -> some View {
        content
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(palette.colorScheme,
                                for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("分享")
                    } else {
                        ShareLink(item: name) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("分享")
                    }
                    Menu {
                        if let shareURL {
                            Button("复制链接", systemImage: "link") {
                                UIPasteboard.general.url = shareURL
                                copied = true
                            }
                        }
                        Button("复制名称", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = name
                            copied = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("更多")
                }
            }
            .alert("已复制", isPresented: $copied) {
                Button("好", role: .cancel) { copied = false }
            }
    }
}

extension View {
    func unifiedBoldToolbar(
        name: String, shareURL: URL?,
        palette: UnifiedArtworkPalette) -> some View {
        modifier(UnifiedBoldToolbarModifier(
            name: name, shareURL: shareURL, palette: palette))
    }
}

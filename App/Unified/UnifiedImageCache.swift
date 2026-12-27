import CryptoKit
import ImageIO
import SwiftUI
import UIKit

// batch25（真机反馈4 加载速度）：统一图片管线，图片类唯一
// 落点（AGENTS.md 图片行）。三级缓存：内存 NSCache（解码后
// 降采样图，cost=像素字节）→ 磁盘 Caches（原字节，LRU 上限）
// → 网络。双档：thumb（信息流小图，降采样上限 1080px）与
// full（详情/全屏原图，上限 2560px），磁盘分目录互不驱逐。
// 同 key 请求合并（coalescing），引用计数归零才取消下载
// （离屏取消不误杀同图其他订阅者）；解码/降采样全在后台，
// 不占主线程。不引入第三方图片库。

enum UnifiedImageTier: String, Sendable {
    case thumb
    case full

    var maxPixelSize: Int {
        switch self {
        case .thumb: return 1080
        case .full: return 2560
        }
    }
}

actor UnifiedImagePipeline {
    static let shared = UnifiedImagePipeline()

    // NSCache 本身线程安全，nonisolated 供首帧同步命中
    // （详情缩略图垫底/信息流回滚零闪烁）；Swift 6 下
    // NSCache 非 Sendable，用 unchecked 盒子承载。
    final class MemoryBox: @unchecked Sendable {
        let cache: NSCache<NSString, UIImage> = {
            let cache = NSCache<NSString, UIImage>()
            cache.totalCostLimit = 150 * 1024 * 1024
            cache.countLimit = 400
            return cache
        }()
    }
    nonisolated let memoryBox = MemoryBox()
    nonisolated var memory: NSCache<NSString, UIImage> {
        memoryBox.cache
    }

    private struct InFlight {
        var task: Task<UIImage?, Never>
        var refs: Int
    }
    private var inFlight: [String: InFlight] = [:]
    private var diskBytesEstimate: Int64 = -1

    private static let diskLimitBytes: Int64 = 300 * 1024 * 1024

    nonisolated static func key(url: URL, tier: UnifiedImageTier) -> String {
        "\(tier.rawValue)|\(url.absoluteString)"
    }

    nonisolated func memoryImage(url: URL?,
                                 tier: UnifiedImageTier) -> UIImage? {
        guard let url else { return nil }
        return memory.object(
            forKey: Self.key(url: url, tier: tier) as NSString)
    }

    /// 取图：内存 → 磁盘 → 网络。调用方任务取消时释放引用，
    /// 最后一个订阅者离开才取消底层下载（离屏取消）。
    func image(url: URL, tier: UnifiedImageTier) async -> UIImage? {
        let key = Self.key(url: url, tier: tier)
        if let hit = memory.object(forKey: key as NSString) {
            return hit
        }
        if var existing = inFlight[key] {
            existing.refs += 1
            inFlight[key] = existing
        } else {
            let task = Task.detached(priority: .userInitiated) {
                await Self.load(url: url, tier: tier)
            }
            inFlight[key] = InFlight(task: task, refs: 1)
        }
        guard let entry = inFlight[key] else { return nil }
        let result = await withTaskCancellationHandler {
            await entry.task.value
        } onCancel: {
            Task { await self.release(key: key, cancelIfZero: true) }
        }
        release(key: key, cancelIfZero: false)
        if let result {
            storeInMemory(result, key: key)
        }
        return Task.isCancelled ? nil : result
    }

    private func release(key: String, cancelIfZero: Bool) {
        guard var entry = inFlight[key] else { return }
        entry.refs -= 1
        if entry.refs <= 0 {
            if cancelIfZero { entry.task.cancel() }
            inFlight[key] = nil
        } else {
            inFlight[key] = entry
        }
    }

    /// 低优先级预取（下一屏图片）：已在内存/在途直接跳过，
    /// 不抢可见图带宽（utility 优先级 + 管线合并）。
    nonisolated func prefetch(urls: [URL], tier: UnifiedImageTier) {
        let pending = urls.filter {
            memoryImage(url: $0, tier: tier) == nil
        }
        guard !pending.isEmpty else { return }
        Task.detached(priority: .utility) {
            // 并发上限 4，逐批预热。
            var index = 0
            while index < pending.count {
                let batch = Array(pending[index..<min(index + 4, pending.count)])
                index += batch.count
                await withTaskGroup(of: Void.self) { group in
                    for url in batch {
                        group.addTask {
                            _ = await UnifiedImagePipeline.shared
                                .image(url: url, tier: tier)
                        }
                    }
                }
            }
        }
    }

    private func storeInMemory(_ image: UIImage, key: String) {
        let pixels = image.size.width * image.scale
            * image.size.height * image.scale
        memory.setObject(image, forKey: key as NSString,
                         cost: Int(pixels * 4))
    }

    // MARK: 磁盘 + 网络 + 解码（后台）

    private nonisolated static func diskURL(url: URL,
                                            tier: UnifiedImageTier) -> URL? {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let digest = SHA256.hash(
            data: Data(key(url: url, tier: tier).utf8))
            .map { String(format: "%02x", $0) }.joined()
        return caches
            .appendingPathComponent("UnifiedImageCache", isDirectory: true)
            .appendingPathComponent(tier.rawValue, isDirectory: true)
            .appendingPathComponent(digest)
    }

    private nonisolated static func load(url: URL,
                                         tier: UnifiedImageTier) async -> UIImage? {
        let file = diskURL(url: url, tier: tier)
        if let file, let data = try? Data(contentsOf: file),
           let image = decode(data: data, tier: tier) {
            // 命中刷新 mtime，LRU 淘汰按最久未用。
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()], ofItemAtPath: file.path)
            return image
        }
        guard !Task.isCancelled else { return nil }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            let (data, response) = try await URLSession.shared
                .data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                return nil
            }
            guard let image = decode(data: data, tier: tier) else {
                return nil
            }
            if let file {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
                Task.detached(priority: .background) {
                    await UnifiedImagePipeline.shared.trimDiskIfNeeded()
                }
            }
            return image
        } catch {
            return nil
        }
    }

    /// ImageIO 降采样解码：按档位上限出缩略图，不全尺寸
    /// 解码占内存（2048 图全解码约 12MB，降采样后按显示尺寸）。
    private nonisolated static func decode(data: Data,
                                           tier: UnifiedImageTier) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(
            data as CFData, options as CFDictionary) else {
            return UIImage(data: data)
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: tier.maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source, 0, thumbOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }

    /// 磁盘超限按 mtime 从旧到新淘汰到上限 80%。
    private func trimDiskIfNeeded() {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first
        else { return }
        let root = caches.appendingPathComponent(
            "UnifiedImageCache", isDirectory: true)
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey,
                                         .contentModificationDateKey])
        else { return }
        var files: [(url: URL, size: Int64, modified: Date)] = []
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(
                forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(values?.fileSize ?? 0)
            total += size
            files.append((file, size,
                          values?.contentModificationDate ?? .distantPast))
        }
        diskBytesEstimate = total
        guard total > Self.diskLimitBytes else { return }
        let target = Self.diskLimitBytes * 4 / 5
        for file in files.sorted(by: { $0.modified < $1.modified }) {
            if total <= target { break }
            try? fm.removeItem(at: file.url)
            total -= file.size
        }
        diskBytesEstimate = total
    }
}

/// 管线图片视图：内存命中首帧直显（零闪烁），未命中后台
/// 加载；视图离屏/换图时 .task 取消，管线引用计数归零
/// 取消下载。失败显占位图标，不无限转圈。
struct UnifiedCachedImage: View {
    let url: URL?
    var tier: UnifiedImageTier = .thumb
    var contentMode: ContentMode = .fill
    var placeholderSystemImage: String? = nil
    /// batch53（反馈1）：fill 裁切对齐（超长图顶部对齐，
    /// 不再居中裁掉头尾）；图到回报真实尺寸供长图判定。
    var alignment: Alignment = .center
    var onImageSize: ((CGSize) -> Void)? = nil

    @State private var loaded: UIImage?
    @State private var failed = false

    private var image: UIImage? {
        loaded ?? UnifiedImagePipeline.shared.memoryImage(
            url: url, tier: tier)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity,
                           alignment: alignment)
                    .clipped()
                    .onAppear { onImageSize?(image.size) }
            } else if failed, let placeholderSystemImage {
                ZStack {
                    Color.secondary.opacity(0.12)
                    Image(systemName: placeholderSystemImage)
                        .foregroundStyle(.secondary)
                }
            } else {
                Color.secondary.opacity(0.12)
            }
        }
        .task(id: url.map { UnifiedImagePipeline.key(url: $0, tier: tier) }) {
            guard let url else { return }
            // batch55（反馈1/2）：视图 identity 复用时
            // @State loaded 是旧图，image 非 nil 直接
            // return，新 URL 永不加载（图标改字段不
            // 应用真因之一）。URL 变化先清旧图/失败态。
            if loaded != nil,
               UnifiedImagePipeline.shared.memoryImage(
                   url: url, tier: tier) == nil {
                loaded = nil
            }
            if image != nil { return }
            failed = false
            let result = await UnifiedImagePipeline.shared
                .image(url: url, tier: tier)
            guard !Task.isCancelled else { return }
            if let result {
                loaded = result
            } else {
                failed = true
            }
        }
    }
}

/// batch25（真机反馈2 图片跳）：详情顶部图。外框比例由
/// 调用方按数据宽高比第一帧锁死，本视图只在框内换像素：
/// 缩略图（信息流同图 thumb 档）垫底，原图（full 档）就绪
/// 后淡入替换，框高恒定不跳。
struct UnifiedHeroImageView: View {
    let media: UnifiedMedia
    /// batch44（反馈3）：无声明宽高时 fit 不裁切
    /// （RSS 长方形图此前 fill 进 4:3 框糊成一片）；
    /// 有真实比例时 fill 铺满锁框。
    var contentMode: ContentMode = .fill
    /// batch53（反馈1）：超长图顶部对齐裁切。
    var alignment: Alignment = .center
    /// batch44：图片真实像素尺寸回报，详情据此
    /// 校正锁框比例（数据没带宽高时的兜底）。
    var onImageSize: ((CGSize) -> Void)? = nil
    @State private var fullImage: UIImage?

    var body: some View {
        ZStack {
            UnifiedCachedImage(url: media.displayURL,
                               tier: .thumb,
                               contentMode: contentMode,
                               alignment: alignment,
                               onImageSize: onImageSize)
            if let fullImage {
                Image(uiImage: fullImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity,
                           alignment: alignment)
                    .clipped()
                    .transition(.opacity)
            }
        }
        .clipped()
        .onChange(of: fullImage?.size) { _, size in
            if let size { onImageSize?(size) }
        }
        .task(id: media.url) {
            if media.url == media.displayURL {
                if let cached = UnifiedImagePipeline.shared
                    .memoryImage(url: media.url, tier: .thumb) {
                    onImageSize?(cached.size)
                }
                if let result = await UnifiedImagePipeline
                    .shared.image(url: media.url, tier: .thumb),
                   !Task.isCancelled {
                    onImageSize?(result.size)
                }
                return
            }
            if let cached = UnifiedImagePipeline.shared.memoryImage(
                url: media.url, tier: .full) {
                fullImage = cached
                return
            }
            let result = await UnifiedImagePipeline.shared
                .image(url: media.url, tier: .full)
            guard !Task.isCancelled, let result else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                fullImage = result
            }
        }
    }
}

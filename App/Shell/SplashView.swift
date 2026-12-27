import SwiftUI
import UIKit

// batch27（反馈3）：开屏动画。默认白底雨燕（Swift）图标
// 短动画（缩放+淡入，约 0.9 秒），期间后台读信息流
// 快照预热，动画结束即进首页不拖慢。自定义开屏图在
// 设置选图存 Application Support，恢复默认删文件。

enum SplashImageStore {
    static let customFlagKey = "splash.hasCustomImage"

    static var customImageURL: URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("splash-custom.jpg")
    }

    static func customImage() -> UIImage? {
        guard UserDefaults.standard.bool(forKey: customFlagKey),
              let url = customImageURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 存自定义开屏图：长边压到 1200px 转 JPEG，
    /// 避免原图过大拖慢冷启解码。
    static func saveCustomImage(data: Data) -> Bool {
        guard let image = UIImage(data: data),
              let url = customImageURL else { return false }
        let maxSide: CGFloat = 1200
        let scale = min(1, maxSide / max(image.size.width,
                                         image.size.height))
        let target = CGSize(width: image.size.width * scale,
                            height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: target).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85)
        else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try jpeg.write(to: url, options: .atomic)
            UserDefaults.standard.set(true, forKey: customFlagKey)
            return true
        } catch {
            return false
        }
    }

    static func clearCustomImage() {
        if let url = customImageURL {
            try? FileManager.default.removeItem(at: url)
        }
        UserDefaults.standard.set(false, forKey: customFlagKey)
    }
}

struct SplashView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false

    var body: some View {
        ZStack {
            // batch31：黑夜纯黑 AMOLED 底 + 白雨燕（反色），
            // 白天白底黑雨燕；自定义图不反色原样显示。
            (colorScheme == .dark ? Color.black : Color.white)
                .ignoresSafeArea()
            if let custom = SplashImageStore.customImage() {
                Image(uiImage: custom)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 1.04)
            } else {
                Image("SplashIcon")
                    .resizable()
                     .modifier(SplashInvert(enabled: colorScheme == .dark))
                    .scaledToFit()
                    .frame(width: 132, height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 30))
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.86)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.55,
                                  dampingFraction: 0.82)) {
                appeared = true
            }
        }
        .task {
            // 开屏期间后台预热：读聚合双模式快照进文件
            // 缓存，首页模型建时同步读不再等磁盘。
            Task.detached(priority: .userInitiated) {
                _ = UnifiedFeedSnapshotStore.load(
                    key: "home-聚合-recommend")
                _ = UnifiedFeedSnapshotStore.load(
                    key: "home-聚合-following")
            }
        }
        .accessibilityHidden(true)
    }
}


/// 黑夜反色：白底黑雨燕 -> 黑底白雨燕。
private struct SplashInvert: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.colorInvert() } else { content }
    }
}

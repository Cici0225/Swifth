import SwiftUI
import WebKit
import ZhihuModule
import WeiboModule
import TiebaModule

// 登录宿主接线（batch11）：入口在「我的」页账号区（HomePage.MyPage），
// 账号管理只此一份（AGENTS 账号类唯一落点）。
//
// - 知乎：用模块现成 ZhihuWebLoginView，出现 z_c0 回调 Cookie 后
//   经 ZhihuLiveCoreService.login 做 /api/v4/me 服务端校验，
//   校验通过才关闭并回调刷新；失败停留本页如实报错，可重试。
// - 贴吧：模块内 public TiebaLoginHostView（包装 internal
//   LoginWebView），Cookie 经 validateLogin 服务端校验并 save
//   成功才回调，失败停留报错可重试（batch14 路A，E-06）。
// - 微博 / X：⚠️ 未完成骨架。旧仓 Tidemeld 登录 UI 未迁入，
//   本文件是最小 WebView 宿主：非持久化 WKWebView 打开站点、
//   用户手动点「完成登录并校验」后收集对应域 Cookie，交给
//   Live 服务的 login(cookies:) 做服务端校验
//   （微博 completeLogin→fetchCurrentAccount，游客 SUB 不算登录；
//    X verify→auth_token/ct0 + UserByRestId 比对 uid），
//   校验通过才算登录成功，绝不凭 Cookie 存在假成功。
//   未真机验证项：登录页跳转链（微博 passport / X flow）、
//   验证码/二次验证形态、UA 适配、Cookie 域完整性
//   （微博 sina.com.cn 域 Cookie 未收集，jar 只认 weibo.com/weibo.cn）。
//   真机跑通前 UI 内保留「骨架」标注。

/// sheet(item:) 需要；统一层若后续补 Identifiable，删此处扩展防重复。
extension UnifiedPlatform: Identifiable {
    var id: String { rawValue }
}

struct AccountLoginHostView: View {
    let platform: UnifiedPlatform
    var onSuccess: () -> Void = {}

    var body: some View {
        switch platform {
        case .zhihu:
            ZhihuLoginHostView(onSuccess: onSuccess)
        case .weibo, .x:
            SkeletonWebLoginHostView(platform: platform, onSuccess: onSuccess)
        case .tieba:
            TiebaLoginHostView(onSuccess: onSuccess)
        }
    }
}

// MARK: - 知乎（现成视图 + 服务端校验）

private struct ZhihuLoginHostView: View {
    var onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var validating = false
    /// 校验失败后 ZhihuWebLoginView 的 delivered 已置位、不会再回调，
    /// 重试靠换 identity 重建非持久化 WebView 重新登录。
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let errorMessage {
                    HStack(spacing: 8) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Spacer()
                        Button("重新登录") {
                            self.errorMessage = nil
                            attempt += 1
                        }
                        .font(.footnote)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                ZhihuWebLoginView { cookies in
                    Task { await validate(cookies) }
                }
                .id(attempt)
                .ignoresSafeArea(edges: .bottom)
                if validating {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在校验登录…").font(.footnote)
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("登录知乎")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func validate(_ cookies: [String: String]) async {
        validating = true
        defer { validating = false }
        do {
            _ = try await ZhihuLiveCoreService().login(cookies: cookies)
            onSuccess()
            dismiss()
        } catch {
            errorMessage = "登录校验失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 微博 / X 最小宿主骨架（未完成，未真机验证）

private struct SkeletonWebLoginHostView: View {
    let platform: UnifiedPlatform
    var onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = WKWebsiteDataStore.nonPersistent()
    @State private var errorMessage: String?
    @State private var validating = false

    /// 起始地址取模块内已用地址（微博 fetchCurrentAccount 的
    /// weibo.com 首页、X verify 的 x.com/home），未登录时站点
    /// 自行跳转登录页；跳转链未真机验证，见文件头标注。
    private var startURL: URL {
        platform == .weibo
            ? URL(string: "https://weibo.com/")!
            : URL(string: "https://x.com/home")!
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("登录宿主骨架（未完成）：在网页完成登录后点右上角校验，服务端校验通过才算登录成功。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }
                SkeletonWebView(url: startURL, store: store)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("登录\(platform.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if validating {
                        ProgressView()
                    } else {
                        Button("完成登录并校验") {
                            Task { await validate() }
                        }
                    }
                }
            }
        }
    }

    private func validate() async {
        validating = true
        defer { validating = false }
        errorMessage = nil
        let cookies = await store.httpCookieStore.allCookies()
        do {
            if platform == .weibo {
                let grouped = Self.weiboCookies(from: cookies)
                // SUB 存在只作「可能已登录」门槛（游客也有 SUB），
                // 真伪由 completeLogin 的 fetchCurrentAccount 判定。
                guard grouped["weibo.com"]?["SUB"]?.isEmpty == false
                        || grouped["weibo.cn"]?["SUB"]?.isEmpty == false else {
                    throw SkeletonLoginError.message("尚未检测到微博登录凭据，请先在网页完成登录")
                }
                _ = try await LiveWeiboCoreService().login(cookies: grouped)
            } else {
                let flat = Self.xCookies(from: cookies)
                guard flat["auth_token"]?.isEmpty == false,
                      flat["ct0"]?.isEmpty == false else {
                    throw SkeletonLoginError.message("尚未检测到 X 登录凭据，请先在网页完成登录")
                }
                _ = try await LiveXCoreService().login(cookies: flat)
            }
            onSuccess()
            dismiss()
        } catch {
            errorMessage = "登录校验失败：\(error.localizedDescription)"
        }
    }

    /// 按点边界收微博两站点 Cookie，分组形如 Live 服务入参。
    private static func weiboCookies(from cookies: [HTTPCookie])
        -> [String: [String: String]]
    {
        var grouped: [String: [String: String]] = [:]
        for cookie in cookies {
            if isDomain(cookie.domain, under: "weibo.com") {
                grouped["weibo.com", default: [:]][cookie.name] = cookie.value
            } else if isDomain(cookie.domain, under: "weibo.cn") {
                grouped["weibo.cn", default: [:]][cookie.name] = cookie.value
            }
        }
        return grouped
    }

    private static func xCookies(from cookies: [HTTPCookie]) -> [String: String] {
        var flat: [String: String] = [:]
        for cookie in cookies
        where isDomain(cookie.domain, under: "x.com")
            || isDomain(cookie.domain, under: "twitter.com") {
            flat[cookie.name] = cookie.value
        }
        return flat
    }

    private static func isDomain(_ domain: String, under root: String) -> Bool {
        var host = domain.lowercased()
        if host.hasPrefix(".") { host.removeFirst() }
        return host == root || host.hasSuffix("." + root)
    }
}

private enum SkeletonLoginError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

private struct SkeletonWebView: UIViewRepresentable {
    let url: URL
    let store: WKWebsiteDataStore

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // 只放行 http/https，拦截唤起官方 App 的自定义 scheme。
            let scheme = navigationAction.request.url?.scheme?.lowercased()
            decisionHandler(scheme == "https" || scheme == "http" ? .allow : .cancel)
        }
    }
}

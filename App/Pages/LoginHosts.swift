import SwiftUI
import UIKit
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
            // batch21：微博/X 同为 Skeleton 类型，identity 绑
            // 平台，防平台切换复用旧 store/旧起始页的 WebView。
            SkeletonWebLoginHostView(platform: platform, onSuccess: onSuccess)
                .id(platform)
        case .tieba:
            TiebaLoginHostView(onSuccess: onSuccess)
        case .rss:
            // RSS 无账号，添加订阅在 RSS 页右上更多菜单。
            ContentUnavailableView(
                "RSS 无需登录",
                systemImage: "dot.radiowaves.up.forward",
                description: Text("订阅在 RSS 页右上更多菜单添加。"))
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
                // batch21：不再 ignoresSafeArea(.bottom)——键盘
                // 弹出时 WebView 延伸到键盘下、visual viewport
                // 反复变化，页面受控输入框重渲染与 iOS marked
                // text 叠加是重复输入嫌疑之一；让系统安全区
                // 收缩 WebView，键盘上方完整呈现。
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

    /// batch19（真机反馈1）：微博直达 passport 登录页。
    /// 旧起始 weibo.com 首页未登录不跳转登录、直接给信息流，
    /// 用户无从登录；passport 登录后 r 回 m.weibo.cn 落
    /// weibo.cn 域 Cookie，校验仍走 completeLogin 服务端判定。
    /// batch20（真机反馈：X 密码输入一字母变多个，如
    /// M→MMMMM）：X 改直达登录 flow，不再先加载 x.com/home
    /// SPA 再跳转登录。batch21 真机仍复现（账号框 le→
    /// lellel）：宿主逐项核对无多实例/update 重载/注入
    /// 脚本/手势拦截，重复发生在页面受控输入与 WebKit
    /// 输入事件层；修法见 SkeletonWebView（当前系统
    /// Safari UA + 同步重复输入事件去重守卫 + 安全区）。
    private var startURL: URL {
        platform == .weibo
            ? URL(string: "https://passport.weibo.cn/signin/login"
                  + "?entry=mweibo&r=https%3A%2F%2Fm.weibo.cn%2F")!
            : URL(string: "https://x.com/i/flow/login")!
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
                // batch21：同上，不 ignoresSafeArea(.bottom)。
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
        // batch21 单实例守卫：SwiftUI 若对同一 identity 重复
        // 调用 makeUIView，直接返回已有实例，绝不叠加第二个
        // WKWebView 重复收键盘事件、绝不重复 load。
        if let existing = context.coordinator.webView {
            return existing
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        // batch21 输入去重守卫（见下方脚本注释）：只注册一次，
        // 随 configuration 新建，dismantle 时整表移除。
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.inputDedupeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        // batch21：UA 用当前系统版本拼 Safari 标识。batch20
        // 硬编码 iOS 18_0/Version/18.0，部署目标 iOS 26、
        // 真机系统更新，X 按旧 Safari 下发旧输入处理分支，
        // 与新 WebKit 的 beforeinput/composition 事件叠加
        // 重复插入嫌疑；与开源 X 客户端同口径按系统版本生成。
        webView.customUserAgent = Self.safariUserAgent
        context.coordinator.webView = webView
        webView.load(URLRequest(url: url))
        return webView
    }

    /// 不在 update 里重载/新建，单 WebView 实例到底，
    /// 杜绝多实例叠加重复收键盘事件。
    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView,
                                coordinator: Coordinator) {
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeAllUserScripts()
        // 空白页终止页面脚本/输入会话，防拆除后残留监听。
        webView.loadHTMLString("", baseURL: nil)
        coordinator.webView = nil
    }

    private static var safariUserAgent: String {
        let version = UIDevice.current.systemVersion
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
                + "Version/\(version) Safari/605.1.15"
        }
        let os = version.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(os) like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/\(version) Mobile/15E148 Safari/604.1"
    }

    /// batch21：同步重复输入事件去重。真机现象 le→lellel、
    /// M→MMMMM，宿主侧已排除多实例/update 重载/脚本叠加，
    /// 重复只能来自 WebKit 向页面受控输入框重放同一次
    /// 击键的 keydown/beforeinput（同一事件循环内、时间戳
    /// 相差 <16ms 一帧）。守卫只吞这种同步重放：单字符、
    /// 非 composition、同一输入框、距上次已接受击键 <16ms。
    /// 真人连打（含 ll）间隔远大于一帧，不受影响；拼音
    /// composition 全程放行；粘贴/自动填充 data 长度 >1
    /// 或 inputType 不同，放行。不改 value、不动选区，
    /// 不与页面受控状态打架。
    private static let inputDedupeScript = """
    (() => {
      if (window.__swifthInputDedupe) return;
      window.__swifthInputDedupe = true;
      let lastKey = { target: null, time: -1e9 };
      let lastInsert = { target: null, time: -1e9 };
      document.addEventListener('keydown', (e) => {
        if (e.isComposing || e.metaKey || e.ctrlKey || e.altKey) return;
        if (!e.key || e.key.length !== 1) return;
        if (e.target === lastKey.target && e.timeStamp - lastKey.time < 16) {
          e.preventDefault();
          e.stopImmediatePropagation();
          return;
        }
        lastKey = { target: e.target, time: e.timeStamp };
      }, true);
      document.addEventListener('beforeinput', (e) => {
        if (e.isComposing) return;
        if (e.inputType !== 'insertText' || !e.data || e.data.length !== 1) return;
        if (e.target === lastInsert.target && e.timeStamp - lastInsert.time < 16) {
          e.preventDefault();
          e.stopImmediatePropagation();
          return;
        }
        lastInsert = { target: e.target, time: e.timeStamp };
      }, true);
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var webView: WKWebView?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // 只放行 http/https，拦截唤起官方 App 的自定义 scheme。
            let scheme = navigationAction.request.url?.scheme?.lowercased()
            decisionHandler(scheme == "https" || scheme == "http" ? .allow : .cancel)
        }

        /// batch21：补 uiDelegate。旧宿主无 uiDelegate，
        /// target=_blank/window.open 被系统丢弃；新窗口
        /// 请求同实例内加载，不新建 WebView 叠加。
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            let scheme = navigationAction.request.url?.scheme?.lowercased()
            if scheme == "https" || scheme == "http" {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}

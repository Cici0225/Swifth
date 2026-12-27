import SwiftUI
import UIKit
import WebKit

// 知乎登录宿主（batch10）：源 Views/Account/WebAuthViews.swift 改写为
// 模块公开视图，供统一账号页接入（账号入口只在设置一份，模块不自带
// 账号页）。网页登录在非持久化 WKWebView 打开知乎登录页，出现 z_c0
// 即回调 Cookie，由 ZhihuLiveCoreService.login 校验并入 Keychain；
// 风控验证页注入当前 Cookie，关闭时同步回客户端。

public struct ZhihuWebLoginView: UIViewRepresentable {
    private let onCookies: @MainActor ([String: String]) -> Void

    public init(onCookies: @escaping @MainActor ([String: String]) -> Void) {
        self.onCookies = onCookies
    }

    public func makeCoordinator() -> Coordinator { Coordinator(onCookies: onCookies) }

    public func makeUIView(context: Context) -> WKWebView {
        // batch21 单实例守卫：同一 identity 重复 make 直接
        // 返回已有实例，不叠加 WebView、不重复 load、不
        // 重复注册 Cookie 观察者。
        if let existing = context.coordinator.webView {
            return existing
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        // batch21：四平台统一按当前系统版本拼 Safari UA，
        // 不再硬编码 iOS 18（部署目标 iOS 26，旧 UA 让站点
        // 下发旧输入处理分支，X 重复输入嫌疑之一）。
        webView.customUserAgent = Self.safariUserAgent
        if !context.coordinator.didRegisterCookieObserver {
            context.coordinator.didRegisterCookieObserver = true
            configuration.websiteDataStore.httpCookieStore.add(context.coordinator)
        }
        context.coordinator.webView = webView
        if let url = URL(string: "https://www.zhihu.com/signin?next=%2F") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        // 只同步最新闭包，不重载（batch21 与贴吧同口径）。
        context.coordinator.onCookies = onCookies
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

    /// batch12：视图拆除时注销 Cookie 观察者并停载。
    /// batch21：此前写成实例方法，UIViewRepresentable 的
    /// dismantle 是 static 要求，实例版从不被 SwiftUI 调用
    /// ——观察者从未注销、Coordinator 被 cookieStore 强
    /// 引用泄漏。改 static 真拆除 + 空白页终止页面脚本。
    public static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
        coordinator.didRegisterCookieObserver = false
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        coordinator.webView = nil
    }

    public final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        var onCookies: @MainActor ([String: String]) -> Void
        weak var webView: WKWebView?
        var didRegisterCookieObserver = false
        private var delivered = false
        private let deliveredLock = NSLock()

        init(onCookies: @escaping @MainActor ([String: String]) -> Void) {
            self.onCookies = onCookies
        }

        public func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            check(cookieStore)
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            check(webView.configuration.websiteDataStore.httpCookieStore)
        }

        public func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // 知乎网页会尝试唤起 zhihu:// 打开官方 App，直接拦截。
            decisionHandler(navigationAction.request.url?.scheme == "zhihu" ? .cancel : .allow)
        }

        /// batch21：新窗口请求同实例内加载，不新建 WebView。
        public func webView(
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

        private func check(_ store: WKHTTPCookieStore) {
            store.getAllCookies { [weak self] cookies in
                guard let self else { return }
                var result: [String: String] = [:]
                for cookie in cookies where ZhihuClient.isZhihuCookieDomain(cookie.domain) {
                    result[cookie.name] = cookie.value
                }
                guard let token = result["z_c0"], !token.isEmpty else { return }
                // batch12：delivered 抢占加锁，多路 getAllCookies
                // 回调并发时只交付一次（旧写法竞态可重复 login）。
                self.deliveredLock.lock()
                let alreadyDelivered = self.delivered
                self.delivered = true
                self.deliveredLock.unlock()
                guard !alreadyDelivered else { return }
                let deliver = self.onCookies
                Task { @MainActor in deliver(result) }
            }
        }
    }
}

/// 风控验证页：打开 40352 返回的验证地址（ZhihuLiveCoreService
/// .verificationURL），点「完成」把新 Cookie 同步回客户端后关闭。
public struct ZhihuVerificationView: View {
    private let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var store = WKWebsiteDataStore.nonPersistent()
    /// batch12：注入时的 Cookie 快照，同步时只回写变化项，
    /// 不把旧值整集 merge 回去回滚期间刷新的新值。
    @State private var injectedCookies = ZhihuClient.shared.cookies.all
    @State private var didSync = false

    public init(url: URL) {
        self.url = url
    }

    public var body: some View {
        NavigationStack {
            // batch21：不 ignoresSafeArea(.bottom)，键盘时
            // 安全区收缩 WebView，防 viewport 反复变化。
            ZhihuVerificationWebView(url: url, store: store)
                .navigationTitle("安全验证")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") {
                            syncCookies { dismiss() }
                        }
                    }
                }
        }
        // batch12：下滑关闭不再丢验证 Cookie——禁止交互式
        // 下滑（必须点「完成」同步），且 onDisappear 兜底
        // 同步一次（旧写法下滑直接关、验证成果全丢）。
        .interactiveDismissDisabled(true)
        .onDisappear { syncCookies {} }
    }

    private func syncCookies(completion: @escaping @MainActor () -> Void) {
        guard !didSync else { completion(); return }
        didSync = true
        let injected = injectedCookies
        store.httpCookieStore.getAllCookies { cookies in
            var changed: [String: String] = [:]
            for cookie in cookies where ZhihuClient.isZhihuCookieDomain(cookie.domain) {
                if injected[cookie.name] != cookie.value {
                    changed[cookie.name] = cookie.value
                }
            }
            if !changed.isEmpty {
                ZhihuClient.shared.cookies.merge(changed)
            }
            Task { @MainActor in completion() }
        }
    }
}

private struct ZhihuVerificationWebView: UIViewRepresentable {
    let url: URL
    let store: WKWebsiteDataStore

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        weak var webView: WKWebView?
    }

    func makeUIView(context: Context) -> WKWebView {
        // batch21 单实例守卫，同登录宿主。
        if let existing = context.coordinator.webView {
            return existing
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36"
        let cookies = ZhihuClient.shared.cookies.all.compactMap { name, value in
            HTTPCookie(properties: [
                .name: name,
                .value: value,
                .domain: ".zhihu.com",
                .path: "/",
            ])
        }
        let group = DispatchGroup()
        for cookie in cookies {
            group.enter()
            store.httpCookieStore.setCookie(cookie) { group.leave() }
        }
        context.coordinator.webView = webView
        group.notify(queue: .main) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    // batch21：此前实例版 dismantle 从不被调用，改 static。
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        coordinator.webView = nil
    }
}

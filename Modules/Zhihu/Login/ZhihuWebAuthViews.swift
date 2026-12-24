import SwiftUI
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
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        configuration.websiteDataStore.httpCookieStore.add(context.coordinator)
        context.coordinator.webView = webView
        if let url = URL(string: "https://www.zhihu.com/signin?next=%2F") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {}

    /// batch12：视图拆除时注销 Cookie 观察者并停载。旧写法
    /// 只 add 不 remove，Coordinator 被 cookieStore 强引用
    /// 泄漏，关闭后仍收回调。
    public func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
        webView.navigationDelegate = nil
        webView.stopLoading()
        coordinator.webView = nil
    }

    public final class Coordinator: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver {
        let onCookies: @MainActor ([String: String]) -> Void
        weak var webView: WKWebView?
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
            ZhihuVerificationWebView(url: url, store: store)
                .ignoresSafeArea(edges: .bottom)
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

    func makeUIView(context: Context) -> WKWebView {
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
        group.notify(queue: .main) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    func dismantleUIView(_ webView: WKWebView, coordinator: ()) {
        webView.stopLoading()
    }
}

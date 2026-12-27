import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
enum ZhihuHTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
}

struct ZhihuHTTPError: LocalizedError {
    let message: String
    var statusCode: Int?
    /// 知乎风控（错误码 40352）返回的人机验证页面，用户在网页中完成验证后即可恢复访问。
    var verificationURL: URL?

    var errorDescription: String? { message }
}

/// 知乎域 Cookie 容器，对应 Android 版的 `ZhihuCookieStorage`。
///
/// 系统 `HTTPCookieStorage` 会按域名/路径分发 Cookie，而知乎 API 分布在 www/api/zhuanlan 多个子域，
/// 这里与 Android 版保持一致：把 `*.zhihu.com` 下的 Cookie 统一保存，并在每个请求上整体发送。
final class ZhihuCookieJar: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String]
    private let keychainAccount = "zhihu.cookies"
    /// batch12：persist 代次。旧写法 merge 解锁后才取快照写
    /// Keychain，两路并发时旧快照可后落盘盖掉新 Cookie。
    private var generation = 0
    private var persistedGeneration = 0
    private let persistLock = NSLock()

    init() {
        // batch52（反馈1）：读凭据前先清卸载残留。
        ZhihuKeychain.dropLeftovers()
        if let data = ZhihuKeychain.data(for: keychainAccount),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            storage = saved
        } else {
            storage = [:]
        }
    }

    var all: [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    subscript(name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[name].flatMap { $0.isEmpty ? nil : $0 }
    }

    var headerValue: String {
        all.filter { !$0.value.isEmpty }
            .map { "\($0.key)=\($0.value)" }
            .sorted()
            .joined(separator: "; ")
    }

    func merge(_ cookies: [String: String]) {
        lock.lock()
        for (name, value) in cookies {
            // 知乎在部分接口上会下发空的 z_c0，覆盖后会导致掉登录。
            // 参见 https://github.com/zly2006/zhihu-plus-plus/issues/25#issuecomment-3311926550
            if name == "z_c0", value.isEmpty { continue }
            storage[name] = value
        }
        generation += 1
        let snapshot = storage
        let gen = generation
        lock.unlock()
        persist(snapshot, generation: gen)
    }

    func replaceAll(_ cookies: [String: String]) {
        lock.lock()
        var next = cookies
        // batch12：新集缺 d_c0 时保留现有游客/设备 d_c0——
        // 网页登录常只回 z_c0 等，整集替换冲掉 d_c0 后
        // 签名无 dc0、接口被拒。空 z_c0 同理不冲现有登录态
        //（与 merge 同口径）；登出走 clear() 不受此保护。
        if next["d_c0"]?.isEmpty != false, let existing = storage["d_c0"], !existing.isEmpty {
            next["d_c0"] = existing
        }
        if next["z_c0"]?.isEmpty == true, let existing = storage["z_c0"], !existing.isEmpty {
            next["z_c0"] = existing
        }
        storage = next
        generation += 1
        let snapshot = storage
        let gen = generation
        lock.unlock()
        persist(snapshot, generation: gen)
    }

    func clear() {
        lock.lock()
        storage = [:]
        generation += 1
        let gen = generation
        lock.unlock()
        persist([:], generation: gen)
    }

    private func persist(_ snapshot: [String: String], generation gen: Int) {
        // 编码失败不写：旧写法 encode 失败传 nil 给 Keychain
        // set，等于把已存 Cookie 删掉。
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        persistLock.lock()
        defer { persistLock.unlock() }
        // 只写不旧于已落盘代次的快照，旧快照后到直接丢弃。
        guard gen >= persistedGeneration else { return }
        if ZhihuKeychain.set(data, for: keychainAccount) {
            persistedGeneration = gen
        }
    }
}

/// 知乎 HTTP 客户端：负责 Cookie、UA、`x-zse-96` 签名与错误解析。
final class ZhihuClient: @unchecked Sendable {
    static let shared = ZhihuClient()

    /// 与 Android 版 `DEFAULT_ZHIHU_USER_AGENT` 保持一致。
    static let userAgent = "Mozilla/5.0 (X11; U; Linux x86_64; en-US) AppleWebKit/540.0 (KHTML, like Gecko) Ubuntu/10.10 Chrome/9.1.0.0 Safari/540.0"

    /// 官方安卓 App 10.61.0 的请求头与 UA，取自 Android 版 `AccountData.ANDROID_HEADERS` / `ANDROID_USER_AGENT`。
    static let androidAppHeaders = [
        "x-api-version": "3.1.8",
        "x-app-version": "10.61.0",
        "x-app-za": "OS=Android&Release=12&Model=sdk_gphone64_arm64&VersionName=10.61.0&VersionCode=26107&Product=com.zhihu.android&Width=1440&Height=2952&Installer=%E7%81%B0%E5%BA%A6&DeviceType=AndroidPhone&Brand=google",
        "User-Agent": "com.zhihu.android/Futureve/10.61.0 Mozilla/5.0 (Linux; Android 12; sdk_gphone64_arm64 Build/SE1A.220630.001.A1; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/57.0.1000.10 Mobile Safari/537.36",
    ]

    let cookies = ZhihuCookieJar()
    private let session: URLSession
    /// batch12：ensureGuestCookies 在途合并（旧写法无合并，
    /// 多路首调并发重复 signin/udid 且失败全吞）。
    private let guestLock = NSLock()
    private var guestTask: Task<Bool, Never>?

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    /// batch11 高严重修复：host 判定必须带点边界。
    /// 旧 `hasSuffix("zhihu.com")` 会把 evilzhihu.com 误认成知乎域，
    /// 且 Cookie 无条件随任意 host 请求发出（分页 next / 评论 cursor
    /// 等服务端下发或上层传入的 URL 可指向站外，凭据会泄漏）。
    static func isZhihuHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "zhihu.com" || host.hasSuffix(".zhihu.com")
    }

    /// Cookie domain 可能带前导点（.zhihu.com），同样按点边界判定。
    static func isZhihuCookieDomain(_ domain: String) -> Bool {
        var host = domain.lowercased()
        if host.hasPrefix(".") { host.removeFirst() }
        return isZhihuHost(host)
    }

    static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// 拼出最终请求 URL。签名必须基于实际发送的字符串计算，因此 URL 只在这里构造一次。
    static func buildURLString(_ url: String, include: String?) -> String {
        var result = url
        if result.hasPrefix("http://") {
            result = "https://" + result.dropFirst("http://".count)
        }
        if let include, !include.isEmpty, !result.contains("include=") {
            result += (result.contains("?") ? "&" : "?") + "include=" + percentEncode(include)
        }
        return result
    }

    @discardableResult
    func send(
        _ method: ZhihuHTTPMethod = .get,
        _ url: String,
        include: String? = nil,
        json: [String: Any]? = nil,
        form: [String: String]? = nil,
        multipart: [String: String]? = nil,
        headers: [String: String] = [:],
        sign: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        let urlString = Self.buildURLString(url, include: include)
        guard let requestURL = URL(string: urlString) else {
            throw ZhihuHTTPError(message: "无效的地址：\(urlString)")
        }
        var request = URLRequest(url: requestURL)
        request.httpMethod = method.rawValue
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        // Cookie / Referer 只发往 zhihu.com 及子域；站外 URL
        // （分页 next、评论 cursor 等）一律不带凭据。
        let isZhihu = Self.isZhihuHost(requestURL.host)
        if isZhihu {
            request.setValue("https://www.zhihu.com/", forHTTPHeaderField: "Referer")
            let cookieHeader = cookies.headerValue
            if !cookieHeader.isEmpty {
                request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }
        }

        var bodyString: String?
        if let json {
            let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
            request.httpBody = data
            bodyString = String(data: data, encoding: .utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let form {
            let body = form.map { "\(Self.percentEncode($0.key))=\(Self.percentEncode($0.value))" }.joined(separator: "&")
            request.httpBody = Data(body.utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        } else if let multipart {
            // 与 Ktor 的 MultiPartFormDataContent 一致：表单体不参与 x-zse-96 签名。
            let boundary = "ZhihuPlusPlus-\(UUID().uuidString)"
            var body = ""
            for (name, value) in multipart {
                body += "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
            }
            body += "--\(boundary)--\r\n"
            request.httpBody = Data(body.utf8)
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        }

        if isZhihu, method != .get, let xsrf = cookies["_xsrf"] {
            request.setValue(xsrf, forHTTPHeaderField: "x-xsrftoken")
        }

        if sign, isZhihu, let dc0 = cookies["d_c0"] {
            request.setValue(ZhihuSignature.zse93, forHTTPHeaderField: "x-zse-93")
            request.setValue(ZhihuSignature.zse96(url: urlString, dc0: dc0, body: bodyString), forHTTPHeaderField: "x-zse-96")
            request.setValue("fetch", forHTTPHeaderField: "x-requested-with")
        }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            // 任务取消（切页/刷新顶掉旧请求）不是加载失败，
            // 统一抛 CancellationError，上层静默不显横幅。
            throw CancellationError()
        }
        guard let http = response as? HTTPURLResponse else {
            throw ZhihuHTTPError(message: "无效的响应")
        }
        storeCookies(from: http, url: requestURL)
        return (data, http)
    }

    /// 发送请求并解析 JSON，非 2xx 时抛出带知乎错误信息的异常。
    func json(
        _ method: ZhihuHTTPMethod = .get,
        _ url: String,
        include: String? = nil,
        json body: [String: Any]? = nil,
        form: [String: String]? = nil,
        headers: [String: String] = [:],
        sign: Bool = true
    ) async throws -> ZhihuJSONValue {
        let (data, response) = try await send(method, url, include: include, json: body, form: form, headers: headers, sign: sign)
        // batch11：2xx 但 body 非空且解析失败必须抛错，不再静默
        // 当空 JSON 成功（旧行为会把风控 HTML 页等冒充空列表）。
        // 空 body 的 2xx 保留成功（关注/点赞等 DELETE 可能无 body）；
        // 非 2xx 解析失败仍走下方状态码分流。
        let parsed: ZhihuJSONValue
        if data.isEmpty {
            parsed = ZhihuJSONValue(nil)
        } else if let value = try? ZhihuJSONValue.parse(data) {
            parsed = value
        } else if (200..<300).contains(response.statusCode) {
            throw ZhihuHTTPError(
                message: "知乎返回了无法识别的内容",
                statusCode: response.statusCode)
        } else {
            parsed = ZhihuJSONValue(nil)
        }
        guard (200..<300).contains(response.statusCode) else {
            let message = parsed["error"]["message"].nonEmptyString
            if parsed["error"]["code"].int == 40352 {
                let redirect = parsed["error"]["redirect"].nonEmptyString.flatMap(URL.init(string:))
                throw ZhihuHTTPError(
                    message: message ?? "系统监测到您的网络环境存在异常，请完成验证",
                    statusCode: response.statusCode,
                    verificationURL: redirect ?? URL(string: "https://www.zhihu.com/account/risk_control/")
                )
            }
            // 40353 等 need_login 错误以 403 返回，按未登录处理，界面会提示去登录。
            if parsed["error"]["need_login"].boolValue {
                throw ZhihuHTTPError(message: message ?? "请先登录", statusCode: 401)
            }
            switch response.statusCode {
            case 401:
                throw ZhihuHTTPError(message: message ?? "登录已失效，请重新登录", statusCode: 401)
            case 403:
                throw ZhihuHTTPError(message: message ?? "请求被拒绝，您可能已被风控，请稍后重试或重新登录", statusCode: 403)
            default:
                throw ZhihuHTTPError(message: message ?? "请求失败（HTTP \(response.statusCode)）", statusCode: response.statusCode)
            }
        }
        return parsed
    }

    private func storeCookies(from response: HTTPURLResponse, url: URL) {
        var headerFields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let key = key as? String, let value = value as? String {
                headerFields[key] = value
            }
        }
        // 只收知乎域响应下发的、且 domain 带点边界的 Cookie，
        // 站外响应不得往容器里塞值。
        guard Self.isZhihuHost(url.host) else { return }
        let received = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        let zhihuCookies = received.filter { Self.isZhihuCookieDomain($0.domain) }
        guard !zhihuCookies.isEmpty else { return }
        var updates: [String: String] = [:]
        for cookie in zhihuCookies {
            updates[cookie.name] = cookie.value
        }
        cookies.merge(updates)
    }

    /// 未登录时向知乎申请游客 `d_c0`，否则无法计算签名，推荐/热榜等接口会被拒绝。
    /// batch12：在途请求合并为一路；返回是否已持有 d_c0，
    /// 失败如实返回 false（旧写法 try? 全吞，上层继续吃 403
    /// 还以为已补 Cookie）。force=true 时即使已有 d_c0 也
    /// 重新申请（feed 失败重试补 Cookie，旧写法 d_c0 存在
    /// 即返回、重试为空操作）。
    @discardableResult
    func ensureGuestCookies(force: Bool = false) async -> Bool {
        if !force, cookies["d_c0"] != nil { return true }
        // Swift 6：NSLock.lock()/unlock() 不可用于 async 上下文
        // （可能跨挂起点持锁）。临界区只做同步的查/建/清
        // guestTask，await 一律在锁外，用 withLock 收口。
        let task: Task<Bool, Never> = guestLock.withLock {
            if let guestTask {
                return guestTask
            }
            let task = Task<Bool, Never> { [self] in
                _ = try? await send(.get, "https://www.zhihu.com/signin?next=%2F", sign: false)
                _ = try? await send(
                    .post,
                    "https://www.zhihu.com/udid",
                    json: [:],
                    headers: ["Origin": "https://www.zhihu.com"],
                    sign: false
                )
                let ok = cookies["d_c0"] != nil
                guestLock.withLock {
                    guestTask = nil
                }
                return ok
            }
            guestTask = task
            return task
        }
        return await task.value
    }
}

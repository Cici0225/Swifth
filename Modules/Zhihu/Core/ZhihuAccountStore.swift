import Foundation
import Observation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
struct ZhihuAccountProfile: Codable, Hashable {
    var id: String
    var name: String
    var urlToken: String?
    var headline: String
    var avatarURL: String?

    init(json: ZhihuJSONValue) {
        id = json["id"].stringValue
        name = json["name"].stringValue
        urlToken = json["url_token"].nonEmptyString
        headline = ZhihuHTML.plainText(json["headline"].stringValue)
        avatarURL = json["avatar_url"].nonEmptyString
    }
}

/// 账号状态，对应 Android 版 `ZhihuAccountRepository` 的单账号子集。
@MainActor
@Observable
final class ZhihuAccountStore {
    static let shared = ZhihuAccountStore()

    private(set) var profile: ZhihuAccountProfile?
    private let profileKey = "zhihu.account.profile"
    /// batch12：login/refresh 代次。@MainActor 在 await 处可重入，
    /// 旧写法两路 login 并发时先完成者恢复 previous 会盖掉
    /// 后一路的新 Cookie、profile 与 Cookie 串号。
    private var authGeneration = 0

    var isLoggedIn: Bool { profile != nil && ZhihuClient.shared.cookies["z_c0"] != nil }

    private init() {
        if let data = UserDefaults.standard.data(forKey: profileKey),
           let saved = try? JSONDecoder().decode(ZhihuAccountProfile.self, from: data),
           ZhihuClient.shared.cookies["z_c0"] != nil {
            profile = saved
        }
    }

    /// 用新的 Cookie 登录并通过 `/api/v4/me` 校验，失败时恢复原 Cookie。
    func login(cookies: [String: String]) async throws {
        // batch11：无 z_c0 不算登录凭据，替换前先拒，避免空
        // z_c0 冲掉现有游客/登录 Cookie 后再校验失败。
        guard let token = cookies["z_c0"], !token.isEmpty else {
            throw ZhihuHTTPError(message: "尚未获取到知乎登录凭据，请完成网页登录后重试", statusCode: 401)
        }
        let client = ZhihuClient.shared
        authGeneration += 1
        let generation = authGeneration
        let previous = client.cookies.all
        // 网页登录集常缺 d_c0：保留现有游客 d_c0 供签名
        //（replaceAll 亦有同保护，这里显式补齐校验集）。
        var next = cookies
        if next["d_c0"]?.isEmpty != false, let dc0 = previous["d_c0"], !dc0.isEmpty {
            next["d_c0"] = dc0
        }
        client.cookies.replaceAll(next)
        do {
            let me = try await client.json(.get, "https://www.zhihu.com/api/v4/me")
            guard me["id"].nonEmptyString != nil else {
                throw ZhihuHTTPError(message: "无法获取账号信息")
            }
            // 校验期间又有 login/logout 介入：本路结果作废，
            // 不写 profile、不恢复 previous（新一路拥有 Cookie）。
            guard generation == authGeneration else {
                throw ZhihuHTTPError(message: "登录已被新的操作取代，请重试", statusCode: 401)
            }
            guard client.cookies["z_c0"] == token else {
                throw ZhihuHTTPError(message: "登录凭据已变更，请重试", statusCode: 401)
            }
            setProfile(ZhihuAccountProfile(json: me))
        } catch {
            // 仅当仍是本路代次时才恢复原 Cookie；已被取代时
            // 恢复会盖掉新一路的登录态。
            if generation == authGeneration {
                client.cookies.replaceAll(previous)
            }
            throw error
        }
    }

    /// batch11：不再吞错。无 z_c0 / 401 / 响应无 id 一律抛错，
    /// validateLogin 据此如实失败；401 时清掉缓存 profile，
    /// 避免 summary 继续拿旧快照冒充已登录。网络等其它错误
    /// 原样抛出、保留缓存 profile（离线不等于掉登录），
    /// primeIfNeeded 可吞这类错误继续用缓存。
    func refreshProfile() async throws {
        guard let token = ZhihuClient.shared.cookies["z_c0"] else {
            throw ZhihuHTTPError(message: "请先登录", statusCode: 401)
        }
        let generation = authGeneration
        do {
            let me = try await ZhihuClient.shared.json(.get, "https://www.zhihu.com/api/v4/me")
            guard me["id"].nonEmptyString != nil else {
                throw ZhihuHTTPError(message: "无法获取账号信息")
            }
            // batch12：校验期间换号/登出，本路 profile 不得写回
            //（旧写法会把旧账号 profile 盖到新会话上假登录）。
            guard generation == authGeneration,
                  ZhihuClient.shared.cookies["z_c0"] == token else {
                throw ZhihuHTTPError(message: "账号已变更，请重试", statusCode: 401)
            }
            setProfile(ZhihuAccountProfile(json: me))
        } catch let error as ZhihuHTTPError where error.statusCode == 401 {
            // 仅当 401 针对的仍是同一凭据时才清 profile，
            // 新登录的 profile 不被旧一路的 401 误清。
            if generation == authGeneration,
               ZhihuClient.shared.cookies["z_c0"] == token {
                setProfile(nil)
            }
            throw error
        }
    }

    func logout() {
        // 作废在途 login/refresh，防其完成后复活已登出会话。
        authGeneration += 1
        ZhihuClient.shared.cookies.clear()
        setProfile(nil)
    }

    private func setProfile(_ newValue: ZhihuAccountProfile?) {
        profile = newValue
        if let newValue {
            // 编码失败保留旧存档，不误删（旧写法 else 分支
            // 把编码失败与置 nil 一并 removeObject）。
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: profileKey)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: profileKey)
        }
    }

    /// 从 `name=value; name2=value2` 形式的字符串解析 Cookie。
    static func parseCookieString(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for part in text.split(whereSeparator: { $0 == ";" || $0 == "\n" }) {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard let separator = pair.firstIndex(of: "=") else { continue }
            let name = pair[..<separator].trimmingCharacters(in: .whitespaces)
            let value = pair[pair.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                result[name] = value
            }
        }
        return result
    }
}

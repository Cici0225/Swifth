import Foundation
import Security

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 登录 Cookie 属于凭据，存放在 ZhihuKeychain 而不是 UserDefaults。
/// service 换新 Bundle ID 命名空间：新装重新登录，不读旧 Swift 数据。
enum ZhihuKeychain {
    private static let service = "come.swifth.com.zhihu"

    /// batch52（反馈1）：首次安装清理。钥匙串不随卸载
    /// 删除，重装后旧 Cookie 残留会被读出已登录；新
    /// 容器首启时凭据创建早于容器创建即残留，清除。
    /// 同 bundle 升级：哨兵已在跳过；batch51 升上来
    /// 哨兵不在但凭据创建晚于容器（本容器内登录），
    /// 保留不误清，只补写哨兵。
    static func dropLeftovers(defaults: UserDefaults = .standard) {
        let marker = "come.swifth.com.zhihu.installed"
        guard !defaults.bool(forKey: marker) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let attributes = result as? [String: Any],
           let credentialDate =
               attributes[kSecAttrCreationDate as String] as? Date,
           let documents = FileManager.default.urls(
               for: .documentDirectory, in: .userDomainMask).first,
           let sandboxDate = (try? FileManager.default
               .attributesOfItem(atPath: documents.path))?[.creationDate]
               as? Date,
           credentialDate < sandboxDate {
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
            ]
            SecItemDelete(deleteQuery as CFDictionary)
        }
        // 查询失败/无凭据也写哨兵：无残留可清，后续登录
        // 凭据创建必晚于容器，不会被误判（哨兵已在）。
        defaults.set(true, forKey: marker)
    }

    static func data(for account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    /// batch12：原子更新——先 SecItemUpdate、不存在才 SecItemAdd，
    /// 不再先删后加（旧写法在 Add 失败/进程被杀时把已存登录
    /// Cookie 一并丢掉，且全程忽略状态假装成功）。返回是否落盘，
    /// 调用方不得把 false 当成功。data 为 nil 表示删除（登出）。
    /// 保护等级 ThisDeviceOnly：凭据不随备份迁移到新设备。
    @discardableResult
    static func set(_ data: Data?, for account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            for (key, value) in update { attributes[key] = value }
            status = SecItemAdd(attributes as CFDictionary, nil)
            // 并发写入时另一路可能刚 Add 成功，退回 Update 再试一次。
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            }
        }
        return status == errSecSuccess
    }
}

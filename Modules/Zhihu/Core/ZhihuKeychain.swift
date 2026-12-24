import Foundation
import Security

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 登录 Cookie 属于凭据，存放在 ZhihuKeychain 而不是 UserDefaults。
/// service 换新 Bundle ID 命名空间：新装重新登录，不读旧 Swift 数据。
enum ZhihuKeychain {
    private static let service = "com.cici0225.swifth.zhihu"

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

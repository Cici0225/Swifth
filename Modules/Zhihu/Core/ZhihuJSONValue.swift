import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 轻量 JSON 访问器。
///
/// 知乎接口字段多变且经常缺失，Android 版依赖 kotlinx.serialization 的宽松解码；
/// 这里用 `JSONSerialization` + 可选链访问，避免因为一个字段类型变化导致整页解码失败。
/// 使用 `JSONSerialization` 而不是 `Codable` 的另一个原因是：想法（pin）等 ID 超过 Double 精度，
/// `NSNumber` 能完整保留 Int64。
struct ZhihuJSONValue: @unchecked Sendable {
    let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw is NSNull ? nil : raw
    }

    static func parse(_ data: Data) throws -> ZhihuJSONValue {
        ZhihuJSONValue(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    subscript(key: String) -> ZhihuJSONValue {
        ZhihuJSONValue((raw as? [String: Any])?[key])
    }

    subscript(index: Int) -> ZhihuJSONValue {
        guard let array = raw as? [Any], array.indices.contains(index) else { return ZhihuJSONValue(nil) }
        return ZhihuJSONValue(array[index])
    }

    var exists: Bool { raw != nil }

    var string: String? {
        switch raw {
        case let value as String:
            return value
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                return value.boolValue ? "true" : "false"
            }
            return value.stringValue
        default:
            return nil
        }
    }

    var stringValue: String { string ?? "" }

    /// 非空字符串，空串视为 nil。
    var nonEmptyString: String? {
        guard let value = string, !value.isEmpty else { return nil }
        return value
    }

    var int: Int? {
        switch raw {
        case let value as NSNumber: return value.intValue
        case let value as String: return Int(value)
        default: return nil
        }
    }

    var intValue: Int { int ?? 0 }

    var int64: Int64? {
        switch raw {
        case let value as NSNumber: return value.int64Value
        case let value as String: return Int64(value)
        default: return nil
        }
    }

    var double: Double? {
        switch raw {
        case let value as NSNumber: return value.doubleValue
        case let value as String: return Double(value)
        default: return nil
        }
    }

    var bool: Bool? {
        switch raw {
        case let value as NSNumber: return value.boolValue
        case let value as String: return value == "true" || value == "1"
        default: return nil
        }
    }

    var boolValue: Bool { bool ?? false }

    var array: [ZhihuJSONValue] {
        (raw as? [Any])?.map(ZhihuJSONValue.init) ?? []
    }

    var object: [String: Any]? { raw as? [String: Any] }

    func has(_ key: String) -> Bool {
        (raw as? [String: Any])?[key] != nil
    }
}

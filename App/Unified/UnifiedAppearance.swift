import SwiftUI
import UIKit

// batch39（阶段4 外观）：白/黑/跟随系统 + 主题色
// 蓝/黄/深蓝/反色/RGB 取色器。唯一落点：模式与
// 主题色存 UserDefaults，壳层根 preferredColorScheme
// + tint 全局生效；统一层显式强调色走
// Color.unifiedAccent（同源读同一份存储，根视图
// @AppStorage 变化触发整树重绘即时刷新）。

enum UnifiedAppearanceMode: String, CaseIterable {
    case system
    case light
    case dark

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "白"
        case .dark: return "黑"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum UnifiedThemeColor: String, CaseIterable {
    case blue
    case yellow
    case deepBlue
    case inverted
    case custom

    var label: String {
        switch self {
        case .blue: return "蓝"
        case .yellow: return "黄"
        case .deepBlue: return "深蓝"
        case .inverted: return "反色"
        case .custom: return "自定义 RGB"
        }
    }
}

enum UnifiedAppearanceStore {
    static let modeKey = "appearance.mode.v1"
    static let themeKey = "appearance.theme.v1"
    static let customRedKey = "appearance.custom.r"
    static let customGreenKey = "appearance.custom.g"
    static let customBlueKey = "appearance.custom.b"

    static var mode: UnifiedAppearanceMode {
        UnifiedAppearanceMode(
            rawValue: UserDefaults.standard.string(forKey: modeKey)
                ?? "") ?? .system
    }

    static var theme: UnifiedThemeColor {
        UnifiedThemeColor(
            rawValue: UserDefaults.standard.string(forKey: themeKey)
                ?? "") ?? .blue
    }

    static var customColor: Color {
        let defaults = UserDefaults.standard
        // 未选过自定义时缺省系统蓝分量。
        let r = defaults.object(forKey: customRedKey) as? Double ?? 0.0
        let g = defaults.object(forKey: customGreenKey) as? Double
            ?? 0.48
        let b = defaults.object(forKey: customBlueKey) as? Double ?? 1.0
        return Color(red: r, green: g, blue: b)
    }

    static func saveCustomColor(_ color: Color) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let defaults = UserDefaults.standard
        defaults.set(Double(r), forKey: customRedKey)
        defaults.set(Double(g), forKey: customGreenKey)
        defaults.set(Double(b), forKey: customBlueKey)
    }

    /// 当前是否深色：模式强制优先，跟随系统读 trait。
    static var isDark: Bool {
        switch mode {
        case .light: return false
        case .dark: return true
        case .system:
            return UITraitCollection.current.userInterfaceStyle == .dark
        }
    }

    /// 主题强调色唯一口径：反色=白主题强调黑、
    /// 黑主题强调白（琦琦定）。
    static var accent: Color {
        switch theme {
        case .blue:
            return .blue
        case .yellow:
            return Color(red: 0.85, green: 0.65, blue: 0.0)
        case .deepBlue:
            return Color(red: 0.05, green: 0.20, blue: 0.65)
        case .inverted:
            return isDark ? .white : .black
        case .custom:
            return customColor
        }
    }

    /// 设置页色点预览（反色按当前深浅显黑/白）。
    static func previewColor(_ theme: UnifiedThemeColor) -> Color {
        switch theme {
        case .blue: return .blue
        case .yellow: return Color(red: 0.85, green: 0.65, blue: 0.0)
        case .deepBlue: return Color(red: 0.05, green: 0.20, blue: 0.65)
        case .inverted: return isDark ? .white : .black
        case .custom: return customColor
        }
    }
}

extension Color {
    /// 统一层强调色（主题色）：替代散落的
    /// Color.accentColor，后者只认资产目录不随
    /// 壳层 tint 变。
    static var unifiedAccent: Color { UnifiedAppearanceStore.accent }
}


/// batch40（反馈7）：外观跟随修饰——sheet 等独立
/// 呈现层内层再绑 preferredColorScheme + tint，
/// 读同一份 @AppStorage，设置页切换黑/白/跟随
/// 系统时当前界面即时跟随，不再只变一次。
struct UnifiedAppearanceModifier: ViewModifier {
    @AppStorage(UnifiedAppearanceStore.modeKey)
    private var modeRaw = UnifiedAppearanceMode.system.rawValue
    @AppStorage(UnifiedAppearanceStore.themeKey)
    private var themeRaw = UnifiedThemeColor.blue.rawValue
    @AppStorage(UnifiedAppearanceStore.customRedKey)
    private var customRed = 0.0
    @AppStorage(UnifiedAppearanceStore.customGreenKey)
    private var customGreen = 0.48
    @AppStorage(UnifiedAppearanceStore.customBlueKey)
    private var customBlue = 1.0

    func body(content: Content) -> some View {
        // 读全部键登记观察，任一变化重算外观。
        _ = (themeRaw, customRed, customGreen, customBlue)
        return content
            .preferredColorScheme(
                (UnifiedAppearanceMode(rawValue: modeRaw)
                    ?? .system).colorScheme)
            .tint(UnifiedAppearanceStore.accent)
    }
}

extension View {
    func unifiedAppearance() -> some View {
        modifier(UnifiedAppearanceModifier())
    }
}

import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var displayTitle: String {
        switch self {
        case .system: return L("跟随系统语言", "Follow System Language")
        case .zhHans: return "简体中文"
        case .en:     return "English"
        }
    }
}

enum L10n {
    /// 判断当前是否应使用英文界面（自动遵循用户设置；未设置时按 macOS 系统首选语言）
    static var isEnglish: Bool {
        let pref = ExternalToolManager.loadPreferences().effectiveAppLanguage
        switch pref {
        case .en:
            return true
        case .zhHans:
            return false
        case .system:
            let primary = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return !primary.hasPrefix("zh")
        }
    }

    static let brandEnglishName = "SparkDot"
    static let brandChineseName = "闪点"

    static var brandName: String {
        isEnglish ? brandEnglishName : brandChineseName
    }

    static var brandFullName: String {
        isEnglish ? brandEnglishName : "\(brandChineseName) · \(brandEnglishName)"
    }
}

/// 轻量双语文本辅助函数（宿主 App 与沙盒 FinderSync 扩展共用，改完语言即刻生效）
@inline(__always)
func L(_ zh: String, _ en: String) -> String {
    L10n.isEnglish ? en : zh
}

import Foundation
import SwiftUI

/// اختيار لغة الواجهة (النظام / الإنجليزية / العربية).
/// الكتابة إلى AppleLanguages تجعل الحزمة تُحل للعربية (وتقلب الاتجاه RTL) بعد إعادة فتح التطبيق؛
/// وenvironment(locale) على الجذر تعرب نصوص Text فورًا في الجلسة نفسها.
/// أسطر السجلات تبقى إنجليزية عمدًا (CLAUDE.md).
enum LanguageChoice: String, CaseIterable {
    case system
    case english = "en"
    case arabic = "ar"

    var displayName: String {
        switch self {
        case .system: return "System"
        case .english: return "English"
        case .arabic: return "العربية"
        }
    }
}

@MainActor
final class LanguageSettings: ObservableObject {
    static let shared = LanguageSettings()
    static let key = "app_language"

    @Published var choice: LanguageChoice {
        didSet {
            guard oldValue != choice else { return }
            UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
            var languages = UserDefaults.standard.array(forKey: "AppleLanguages") as? [String] ?? []
            languages.removeAll { $0 == "en" || $0 == "ar" || $0.hasPrefix("en-") || $0.hasPrefix("ar-") }
            switch choice {
            case .system: break
            case .english: languages.insert("en", at: 0)
            case .arabic: languages.insert("ar", at: 0)
            }
            UserDefaults.standard.set(languages, forKey: "AppleLanguages")
            DiagLog.add("[l10n] language → \(choice.rawValue) (full effect after reopening the app)")
        }
    }

    var locale: Locale? {
        switch choice {
        case .system: return nil
        case .english: return Locale(identifier: "en")
        case .arabic: return Locale(identifier: "ar")
        }
    }

    var layoutDirection: LayoutDirection? {
        switch choice {
        case .system: return nil
        case .english: return .leftToRight
        case .arabic: return .rightToLeft
        }
    }

    private init() {
        choice = LanguageChoice(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .system
    }
}

/// يطبق اللغة المختارة واتجاه الكتابة على شجرة الواجهة كلها.
struct AppLocaleModifier: ViewModifier {
    @ObservedObject private var settings = LanguageSettings.shared

    func body(content: Content) -> some View {
        if let locale = settings.locale {
            content
                .environment(\.locale, locale)
                .environment(\.layoutDirection, settings.layoutDirection ?? .leftToRight)
        } else {
            content
        }
    }
}

/// ترجمة نصوص وقت التشغيل (String) من جدول الحزمة المحلَّل؛ المفتاح = النص الإنجليزي.
func L10nTr(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

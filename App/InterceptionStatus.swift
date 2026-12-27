import Foundation
import SwiftUI
import UIKit

/// حالة اعتراض موقع Apple كما حددتها آخر نتيجة اختبار MITM.
enum InterceptionState: String {
    /// جذرنا + TLS نجح: الشهادة موثوقة والاعتراض يعمل.
    case trustedWorking
    /// جذرنا + فشل TLS: الاعتراض يعمل لكن مفتاح الثقة غير مفعّل.
    case needsTrustSwitch
    /// جذر Apple الحقيقي / لا اعتراض.
    case notIntercepting
    /// لم يُختبَر بعد.
    case untested
}

/// لقطة آخر نتيجة MITM مع وقتها — مخزنة محليًا كي تظهر على الخريطة فور فتح التطبيق.
struct InterceptionSnapshot {
    let state: InterceptionState
    let timestamp: Date
    let rootSummary: String
}

enum InterceptionStatus {

    private enum Keys {
        static let state = "mitm_state"
        static let timestamp = "mitm_timestamp"
        static let root = "mitm_root"
    }

    static var current: InterceptionSnapshot {
        let defaults = UserDefaults.standard
        let raw = defaults.string(forKey: Keys.state) ?? InterceptionState.untested.rawValue
        let date = defaults.object(forKey: Keys.timestamp) as? Date ?? .distantPast
        let root = defaults.string(forKey: Keys.root) ?? ""
        return InterceptionSnapshot(
            state: InterceptionState(rawValue: raw) ?? .untested,
            timestamp: date,
            rootSummary: root
        )
    }

    static func record(_ state: InterceptionState, rootSummary: String) {
        let defaults = UserDefaults.standard
        defaults.set(state.rawValue, forKey: Keys.state)
        defaults.set(Date(), forKey: Keys.timestamp)
        defaults.set(rootSummary, forKey: Keys.root)
    }

    /// وقفز عميق لصفحة الإعدادات التي تحوي Certificate Trust Settings، مع بديل عام عند الرفض.
    static func openTrustSettings() {
        let fallback: (Bool) -> Void = { ok in
            if !ok, let settings = URL(string: UIApplication.openSettingsURLString) {
                DispatchQueue.main.async {
                    UIApplication.shared.open(settings, options: [:], completionHandler: nil)
                }
            }
        }
        if let url = URL(string: "App-Prefs:General&path=About") {
            UIApplication.shared.open(url, options: [:], completionHandler: fallback)
        } else if let settings = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settings, options: [:], completionHandler: nil)
        }
    }
}

// MARK: - عرض الحالة (نصوص وألوان وأيقونات البطاقة على الخريطة) — معرَّبة عبر L10nTr

extension InterceptionState {

    var iconName: String {
        switch self {
        case .trustedWorking: return "checkmark.shield.fill"
        case .needsTrustSwitch: return "exclamationmark.shield.fill"
        case .notIntercepting: return "xmark.shield.fill"
        case .untested: return "questionmark.shield"
        }
    }

    var color: Color {
        switch self {
        case .trustedWorking: return .green
        case .needsTrustSwitch: return .orange
        case .notIntercepting: return .red
        case .untested: return .gray
        }
    }

    var title: String {
        switch self {
        case .trustedWorking: return L10nTr("Interception: trusted & working")
        case .needsTrustSwitch: return L10nTr("Interception active — trust switch OFF")
        case .notIntercepting: return L10nTr("Not intercepting Apple location")
        case .untested: return L10nTr("Interception: not tested yet")
        }
    }

    func subtitle(rootSummary: String) -> String {
        switch self {
        case .trustedWorking:
            return L10nTr("TLS trust passed with Location Spoofer CA — spoofing should function")
        case .needsTrustSwitch:
            return L10nTr("Enable Location Spoofer CA in Settings > General > About > Certificate Trust Settings")
        case .notIntercepting:
            return rootSummary.isEmpty
                ? L10nTr("The request reached the real Apple server — check the VPN is connected and the Proxy Scope, or iOS rejected our CA")
                : String(format: L10nTr("The server presented the real Apple chain (%@) — check the VPN is connected and the Proxy Scope, or iOS rejected our CA"), rootSummary)
        case .untested:
            return L10nTr("Run the test to see whether iOS accepts our CA on this device")
        }
    }
}

extension InterceptionSnapshot {

    /// "5 min ago" بنمط مختصر؛ فارغ إن لم تُسجَّل نتيجة بعد.
    var relativeTime: String {
        guard timestamp != .distantPast else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: timestamp, relativeTo: Date())
    }
}

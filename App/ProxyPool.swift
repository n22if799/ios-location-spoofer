import Foundation

/// مجموعة البروكسي الشمالية مع الفشل التلقائي (failover):
/// قائمة بروكسي مرتبة، لكل منها مفتاح تفعيل، وبإمكان المستخدم إعادة ترتيبها من الإعدادات.
/// إذا فشل البروكسي النشط في فحص الصحة مرتين متتاليتين بينما التزييف نشط،
/// ينتقل الفشل تلقائيًا لأول بروكسي مفعل آخر في القائمة ويُحدَّث LocationConfiguration ويُسجَّل في Flow Logs.
/// يتطلب إعادة توصيل الـ VPN لتطبيق التبديل (النفق يقرأ البروكسي عند بدء startProxy).
struct ProxyPoolEntry: Codable, Identifiable, Equatable {
    var id: String { value }
    let value: String
    var enabled: Bool
}

final class ProxyPool: ObservableObject {
    static let shared = ProxyPool()

    private let storageKey = "proxy_pool_entries"
    private let maxConsecutiveFailures = 2
    private var consecutiveFailures = 0

    @Published private(set) var entries: [ProxyPoolEntry] = []

    private init() {
        entries = Self.load(storageKey)
        syncWithSaved()
    }

    // MARK: - التخزين والمزامنة مع قائمة المحفوظ

    private static func load(_ key: String) -> [ProxyPoolEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ProxyPoolEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    /// يوائم القائمة مع savedUpstreamProxies: يضيف الجديد (مفعّلًا) ويحذف المحذوف، مع الحفاظ على الترتيب وحالة التفعيل.
    func syncWithSaved() {
        let saved = LocationConfiguration.shared.savedUpstreamProxies
        var merged = entries.filter { saved.contains($0.value) }
        for value in saved where !merged.contains(where: { $0.value == value }) {
            merged.append(ProxyPoolEntry(value: value, enabled: true))
        }
        if merged != entries {
            entries = merged
            persist()
        }
    }

    // MARK: - أزرار الإعدادات

    func isEnabled(_ value: String) -> Bool {
        entries.first(where: { $0.value == value })?.enabled ?? false
    }

    func setEnabled(_ value: String, _ on: Bool) {
        guard let idx = entries.firstIndex(where: { $0.value == value }) else { return }
        entries[idx].enabled = on
        persist()
        DiagLog.add("[proxy-pool] \(value) \(on ? \"enabled\" : \"disabled\")")
        if !on && value == LocationConfiguration.shared.upstreamProxy {
            DiagLog.add("[proxy-pool] note: the ACTIVE proxy was disabled — failover only runs on the next health check")
        }
    }

    /// إعادة ترتيب: يرفع/ينزل البروكسي في قائمة الدوران.
    func move(_ value: String, up: Bool) {
        guard let idx = entries.firstIndex(where: { $0.value == value }) else { return }
        let target = up ? idx - 1 : idx + 1
        guard entries.indices.contains(target) else { return }
        entries.swapAt(idx, target)
        persist()
        DiagLog.add("[proxy-pool] reordered: \(value) moved \(up ? \"up\" : \"down\")")
    }

    func remove(_ value: String) {
        entries.removeAll { $0.value == value }
        persist()
        LocationConfiguration.shared.removeSavedUpstreamProxy(value)
        DiagLog.add("[proxy-pool] removed \(value) from pool and saved list")
        if value == LocationConfiguration.shared.upstreamProxy {
            if let next = enabledValues.first {
                LocationConfiguration.shared.upstreamProxy = next
                DiagLog.add("[proxy-pool] active proxy removed → switched active to \(next) (reconnect VPN to apply)")
            }
        }
    }

    // MARK: - الفشل التلقائي (failover)

    var enabledValues: [String] {
        entries.filter { $0.enabled }.map { $0.value }
    }

    /// تُستدعى من ProxyHealthMonitor بعد كل فحص صحة.
    /// يعيد البروكسي الجديد إذا حدث تبديل، وإلا nil.
    @discardableResult
    func noteHealth(_ status: ProxyHealthMonitor.Status, forUpstream upstream: String) -> String? {
        guard upstream == LocationConfiguration.shared.upstreamProxy else { return nil }
        if status != .down {
            if consecutiveFailures != 0 {
                DiagLog.add("[proxy-pool] \(upstream) healthy again — failure counter reset")
            }
            consecutiveFailures = 0
            return nil
        }
        consecutiveFailures += 1
        guard consecutiveFailures >= maxConsecutiveFailures else {
            DiagLog.add("[proxy-pool] active proxy failed \(consecutiveFailures)/\(maxConsecutiveFailures) health checks — failover at \(maxConsecutiveFailures)")
            return nil
        }
        consecutiveFailures = 0
        let candidates = enabledValues.filter { $0 != upstream }
        guard let next = candidates.first else {
            DiagLog.add("[proxy-pool] FAILOVER requested but no other enabled proxy exists in the pool")
            return nil
        }
        LocationConfiguration.shared.upstreamProxy = next
        DiagLog.add("[proxy-pool] FAILOVER: \(upstream) failed \(maxConsecutiveFailures)x in a row → active switched to \(next). Reconnect the VPN to apply.")
        return next
    }
}

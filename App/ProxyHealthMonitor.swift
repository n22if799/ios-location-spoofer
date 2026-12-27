import Foundation
import SwiftUI

/// مراقبة صحة البروكسي الشمالي السعودي تلقائيًا: يعيد الفحص عبر ProxyTester كل 15 دقيقة
/// بينما التزييف نشط، ويخزن آخر حالة (Saudi ✓ / slow / down) مع آخر فحص لعرضها في الإعدادات.
/// تغيّرات الحالة تُسجَّل في Flow Logs. لا إشعارات في هذه المرحلة — عرض الحالة فقط.
final class ProxyHealthMonitor: ObservableObject {
    static let shared = ProxyHealthMonitor()

    private let interval: TimeInterval = 900  // 15 دقيقة
    private let slowThresholdSeconds: TimeInterval = 0.8  // 800 ms — فوقها تُعتبر Slow

    enum Status: String, Codable {
        case saudi
        case slow
        case down
        case untested
    }

    struct Snapshot: Codable, Equatable {
        var status: Status = .untested
        var city: String = ""
        var ip: String = ""
        var elapsedMs: Int = 0
        var message: String = ""
        var checkedAt: Date = Date(timeIntervalSince1970: 0)
    }

    @Published private(set) var snapshot: Snapshot?
    private var timer: Timer?
    private var testing = false

    private let storageKey = "proxy_health_snapshot"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = decoded
        }
    }

    private func save(_ value: Snapshot) {
        snapshot = value
        if let encoded = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    // MARK: - الدورة الحياة (نمط GeoFenceMonitor نفسه)

    /// تُستدعى من MapHomeView عند تأكيد التزييف — تبدأ فقط إذا كان هناك بروكسي شمالي محفوظ.
    func startIfSpoofing() {
        guard isSpoofingActive(), !LocationConfiguration.shared.upstreamProxy.isEmpty else {
            DiagLog.add("[proxy-health] not started (spoofing=\(isSpoofingActive()), upstream=\(LocationConfiguration.shared.upstreamProxy.isEmpty ? \"empty\" : \"set\"))")
            return
        }
        start()
    }

    /// مزامنة الحالة عند فتح التطبيق.
    func syncWithSpoofingState() {
        if isSpoofingActive() && !LocationConfiguration.shared.upstreamProxy.isEmpty {
            if timer == nil { start() }
        } else {
            stop()
        }
    }

    func start() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.runTest()
        }
        DiagLog.add("[proxy-health] monitor started (re-test every 15 min)")
        // فحص أول فوري حتى تظهر الحالة في الإعدادات دون انتظار ربع ساعة
        runTest()
    }

    func stop() {
        stopTimer()
    }

    private func stopTimer() {
        if timer != nil {
            DiagLog.add("[proxy-health] monitor stopped")
        }
        timer?.invalidate()
        timer = nil
    }

    private func isSpoofingActive() -> Bool {
        let name = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
        return !name.isEmpty && LocationConfiguration.shared.currentCoordinates != nil
    }

    /// فحص يدوي/فوري: يُستخدم عند فتح الإعدادات والبروكسي محفوظ.
    func testIfConfigured() {
        guard !LocationConfiguration.shared.upstreamProxy.isEmpty else { return }
        runTest()
    }

    private func runTest() {
        guard !testing else { return }
        let upstream = LocationConfiguration.shared.upstreamProxy
        guard !upstream.isEmpty else { return }
        testing = true
        let started = Date()
        DiagLog.add("[proxy-health] testing \(upstream)")
        ProxyTester.test(upstream: upstream) { [weak self] result in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(started)
            let previous = self.snapshot?.status ?? .untested

            var next = Snapshot()
            next.checkedAt = Date()
            next.elapsedMs = Int(elapsed * 1000)
            if result.ok {
                next.status = elapsed > self.slowThresholdSeconds ? .slow : .saudi
                next.city = result.city
                next.ip = result.ip
                next.message = result.message
            } else {
                next.status = .down
                next.message = result.message
            }

            if next.status != previous {
                DiagLog.add("[proxy-health] status changed: \(previous.rawValue) → \(next.status.rawValue) (\(self.describe(next)))")
            } else {
                DiagLog.add("[proxy-health] status unchanged: \(next.status.rawValue) (\(self.describe(next)))")
            }
            self.save(next)
            // مجموعة البروكسي: عدّاد الفشل المتتالي + التبديل التلقائي عند فشلين
            ProxyPool.shared.noteHealth(next.status, forUpstream: upstream)
            // Live Activity: حدّث سطر حالة البروكسي المعروض
            LiveActivityManager.shared.updateProxyStatus(self.latencyText)
            self.testing = false
        }
    }

    private func describe(_ s: Snapshot) -> String {
        switch s.status {
        case .saudi: return "Saudi ✓ \(s.city) — \(s.elapsedMs) ms"
        case .slow: return "Slow ⚠ \(s.city) — \(s.elapsedMs) ms"
        case .down: return "Down ✗ — \(s.message)"
        case .untested: return "not tested"
        }
    }

    // MARK: - العرض في الإعدادات

    /// لون النقطة حسب تدرّج زمن الاستجابة (الهدف 481247e3): أخضر <300 ms، أصفر <800 ms، أحمر فوقها أو Down.
    var latencyColor: Color {
        guard let s = snapshot, s.status != .down, s.status != .untested else {
            return snapshot?.status == .down ? .red : .gray
        }
        if s.elapsedMs < 300 { return .green }
        if s.elapsedMs < 800 { return .yellow }
        return .red
    }

    /// سطر الحالة مع زمن الاستجابة: "Saudi ✓ Riyadh — 180 ms".
    var latencyText: String {
        guard let s = snapshot else { return "No proxy test yet" }
        switch s.status {
        case .saudi:
            return "Saudi ✓ \(s.city) — \(s.elapsedMs) ms"
        case .slow:
            return "Saudi ✓ (slow) \(s.city) — \(s.elapsedMs) ms"
        case .down:
            return "Down ✗ — \(s.message)"
        case .untested:
            return "Not tested yet"
        }
    }

    var dotColor: Color {
        switch snapshot?.status {
        case .saudi: return .green
        case .slow: return .yellow
        case .down: return .red
        default: return .gray
        }
    }

    var displayText: String {
        guard let s = snapshot else { return "" }
        let age = Date().timeIntervalSince(s.checkedAt)
        let ageText: String
        if age < 90 {
            ageText = "just now"
        } else if age < 3600 {
            ageText = "\(Int(age / 60)) min ago"
        } else {
            ageText = "\(Int(age / 3600)) hr ago"
        }
        switch s.status {
        case .saudi:
            return "Saudi ✓ \(s.city) — checked \(ageText)"
        case .slow:
            return "Slow ⚠ \(s.city) — checked \(ageText)"
        case .down:
            return "Down ✗ — checked \(ageText)"
        case .untested:
            return "Not tested yet"
        }
    }
}

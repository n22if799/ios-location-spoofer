import Foundation
import CoreLocation

/// جلسة تزييف واحدة: من لحظة تأكيد التزييف (state → on) حتى إيقافه أو فشله.
/// يُخزَّن محليًا في UserDefaults.standard (App-side only، لا يحتاج App Group).
struct SpoofSession: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let latitude: Double
    let longitude: Double
    let start: Date
    /// nil = الجلسة ما زالت مفتوحة (التزييف نشط)
    var end: Date? = nil
    /// السطر الخام للبروكسي الشمالي المستخدم وقت البدء ("" = بدون بروكسي)
    var proxy: String = ""
    /// سبب النهاية بالإنجليزية: "Disabled by user" / "Failed: …" / "Superseded by new location"
    var endReason: String = ""

    var isOpen: Bool { end == nil }

    /// مدة الجلسة حتى الآن (أو حتى نهايتها).
    var duration: TimeInterval {
        (end ?? Date()).timeIntervalSince(start)
    }
}

/// سجل الجلسات: قائمة دائمة محفوظة في UserDefaults مع تكديس (أحدث أولاً، بحد أقصى 300).
/// استدعاء begin()/end() لا يفشل أبدًا ولا يرمي؛ الإخفاقات آمنة.
final class SpoofSessionLog: ObservableObject {
    static let shared = SpoofSessionLog()

    private let maxSessions = 300

    /// لقطة منشورة للعرض؛ القراءة الفعلية دائمًا من التخزين لتبقى محدثة.
    @Published private(set) var sessions: [SpoofSession] = []

    private init() {
        sessions = Self.load()
    }

    // MARK: - الدورة الحياة

    /// بدء جلسة: تُغلق أي جلسة مفتوحة سابقًا بـ "Superseded by new location" ثم تُفتح جلسة جديدة.
    func begin(name: String, latitude: Double, longitude: Double) {
        var all = Self.load()
        // إغلاق الجلسة المفتوحة (تزييف جديد يحل محل القديم)
        if let idx = all.firstIndex(where: { $0.isOpen }) {
            all[idx].end = Date()
            all[idx].endReason = "Superseded by new location"
        }
        let session = SpoofSession(
            name: name.isEmpty ? "Unknown location" : name,
            latitude: latitude,
            longitude: longitude,
            start: Date(),
            end: nil,
            proxy: LocationConfiguration.shared.upstreamProxy
        )
        all.insert(session, at: 0)
        if all.count > maxSessions {
            all = Array(all.prefix(maxSessions))
        }
        Self.save(all)
        sessions = all
        DiagLog.add("[history] session started: \(session.name) @ \(String(format: \"%.5f\", latitude)), \(String(format: \"%.5f\", longitude)) proxy=\(session.proxy.isEmpty ? \"direct\" : session.proxy)")
    }

    /// إغلاق الجلسة المفتوحة بسبب معطى. idempotent: بلا جلسة مفتوحة لا يفعل شيئًا.
    func end(reason: String) {
        var all = Self.load()
        guard let idx = all.firstIndex(where: { $0.isOpen }) else { return }
        all[idx].end = Date()
        all[idx].endReason = reason
        Self.save(all)
        sessions = all
        let mins = Int(all[idx].duration / 60)
        DiagLog.add("[history] session ended (\(reason)): \(all[idx].name), \(mins) min")
    }

    /// الجلسة المفتوحة الحالية (إن وجدت).
    var openSession: SpoofSession? {
        Self.load().first(where: { $0.isOpen })
    }

    /// استئناف: عند إعادة فتح التطبيق والتزييف ما زال نشطًا ولا توجد جلسة مفتوحة (الذاكرة فقدت بين التشغيلات).
    func resumeIfNeeded(name: String, latitude: Double, longitude: Double) {
        guard openSession == nil else { return }
        var all = Self.load()
        let session = SpoofSession(
            name: name.isEmpty ? "Unknown location" : name,
            latitude: latitude,
            longitude: longitude,
            start: Date(),
            end: nil,
            proxy: LocationConfiguration.shared.upstreamProxy
        )
        all.insert(session, at: 0)
        Self.save(all)
        sessions = all
        DiagLog.add("[history] session resumed after app relaunch: \(session.name)")
    }

    // MARK: - الإحصاءات الملخصة

    /// إجمالي ثواني الجلسات المكتملة+المفتوحة خلال آخر `days` يوم.
    func totalSeconds(inLastDays days: Int) -> TimeInterval {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        return sessions
            .filter { $0.start >= cutoff }
            .reduce(0) { $0 + $1.duration }
    }

    /// أكثر موقع استخدامًا حسب عدد الجلسات (أحدث اسم لكل مجموعة إحداثيات مقرّبة).
    var mostUsedLocation: (name: String, count: Int)? {
        // تجميع تقريبي بإحداثيات مُقرّبة إلى 4 منازل (~11م) لتفادي تغيّر الطوبة بالمتر
        let grouped = Dictionary(grouping: sessions) { session -> String in
            String(format: "%.4f,%.4f", session.latitude, session.longitude)
        }
        let best = grouped.values.max { $0.count < $1.count }
        guard let best, let first = best.first else { return nil }
        return (first.name, best.count)
    }

    // MARK: - الحذف

    func delete(_ session: SpoofSession) {
        var all = Self.load()
        all.removeAll { $0.id == session.id }
        Self.save(all)
        sessions = all
    }

    func clearAll() {
        Self.save([])
        sessions = []
        DiagLog.add("[history] all sessions cleared by user")
    }

    // MARK: - التخزين

    private static func load() -> [SpoofSession] {
        guard let data = UserDefaults.standard.data(forKey: "spoofSessions"),
              let decoded = try? JSONDecoder().decode([SpoofSession].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func save(_ sessions: [SpoofSession]) {
        if let encoded = try? JSONEncoder().encode(sessions) {
            UserDefaults.standard.set(encoded, forKey: "spoofSessions")
        }
    }
}

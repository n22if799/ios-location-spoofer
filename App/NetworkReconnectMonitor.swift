import Foundation
import Network

/// مراقب تغيّر الشبكة: يعمل بينما التزييف نشط ومفتاح إعادة الاتصال مفعل (افتراضيًا).
/// عند تغيّر واجهة الشبكة (Wi-Fi ↔ خلوي/إيثرنت) يستدعي onChange —
/// وMapHomeView يقرر إعادة تشغيل النفق بإحداثيات الجلسة إن كان قد سقط.
/// إشعار واحد كحد أقصى كل 30 ثانية لتفادي تكديس المحاولات عند تذبذب الشبكة.
final class NetworkReconnectMonitor: ObservableObject {
    static let enabledKey = "auto_reconnect_enabled"

    var onChange: ((NWPath) -> Void)?

    private var monitor: NWPathMonitor?
    private var lastInterfaceType: String?
    private var lastNotify = Date.distantPast
    private let debounce: TimeInterval = 30

    /// مفتاح الإعدادات: مفعل افتراضيًا.
    static var isAutoReconnectEnabled: Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: enabledKey) == nil { return true }
        return defaults.bool(forKey: enabledKey)
    }

    static func setAutoReconnectEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
        DiagLog.add("[reconnect] toggle → \(on ? \"ON\" : \"OFF\")")
    }

    func start() {
        stop()
        let monitor = NWPathMonitor()
        self.monitor = monitor
        lastInterfaceType = nil
        monitor.pathUpdateHandler = { [weak self] path in
            self?.handlePath(path)
        }
        monitor.start(queue: .main)
        DiagLog.add("[reconnect] monitor started")
    }

    func stop() {
        if monitor != nil {
            DiagLog.add("[reconnect] monitor stopped")
        }
        monitor?.cancel()
        monitor = nil
        lastInterfaceType = nil
    }

    private func handlePath(_ path: NWPath) {
        let type = typeName(path)
        guard let last = lastInterfaceType else {
            lastInterfaceType = type
            return
        }
        lastInterfaceType = type
        guard type != last else { return }
        guard Date().timeIntervalSince(lastNotify) >= debounce else { return }
        lastNotify = Date()
        DiagLog.add("[reconnect] network changed: \(last) → \(type) (\(path.status == .satisfied ? \"satisfied\" : \"unsatisfied\"))")
        onChange?(path)
    }

    private func typeName(_ path: NWPath) -> String {
        if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
        if path.usesInterfaceType(.cellular) { return "Cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "Ethernet" }
        return "Other"
    }
}

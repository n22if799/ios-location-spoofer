import Foundation
import CoreLocation
import UserNotifications

/// مراقبة الابتعاد الجغرافي بهدوء: فحص واحد للموقع الحقيقي كل 10 دقائق بينما التزييف نشط.
/// إذا ابتعد الموقع الحقيقي أكثر من 50 كم عن نقطة التزييف، تُرسل إشعار محلي واحد
/// (بحد أقصى إشعار كل ساعة حتى لا يزعج المستخدم). الخيار مطفأ افتراضيًا.
/// لا يعتمد على App Group إطلاقًا — الإحداثيات تُقرأ من LocationConfiguration كالمعتاد.
final class GeoFenceMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = GeoFenceMonitor()

    static let enabledKey = "geofence_alert_enabled"
    private let checkInterval: TimeInterval = 600    // 10 دقائق
    private let radiusMeters: Double = 50_000        // 50 كم
    private let alertCooldown: TimeInterval = 3600   // إشعار واحد كحد أقصى كل ساعة

    private let manager = CLLocationManager()
    private var timer: Timer?
    private var lastAlertDate: Date?
    private(set) var lastCheck: Date?
    private(set) var lastDistanceKm: Double?
    private(set) var lastAlert: String?
    @Published var statusText: String = "Off"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// التبديل من الإعدادات: يطلب إذن الإشعارات عند التشغيل، ثم يبدأ/يوقف المراقبة حسب حالة التزييف.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, error in
                DiagLog.add("[geofence] notification permission granted=\(granted) error=\(error?.localizedDescription ?? \"none\")")
            }
            startIfSpoofing()
            checkOnce()
        } else {
            stop()
        }
        DiagLog.add("[geofence] toggle → \(on ? \"ON\" : \"OFF\")")
        updateStatusText()
    }

    /// تُستدعى من MapHomeView عند تأكيد التزييف — تبدأ فقط إذا كان الخيار مفعلًا.
    func startIfSpoofing() {
        guard isEnabled, isSpoofingActive() else {
            DiagLog.add("[geofence] not started (enabled=\(isEnabled), spoofing=\(isSpoofingActive()))")
            return
        }
        start()
    }

    /// مزامنة حالة المراقبة مع حالة التزييف (عند فتح التطبيق والتزييف ما زال نشطًا).
    func syncWithSpoofingState() {
        if isEnabled && isSpoofingActive() {
            if timer == nil { start() }
        } else {
            stop()
        }
    }

    private func start() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.checkOnce()
        }
        DiagLog.add("[geofence] monitor started (one-shot check every 10 min, alert beyond 50 km)")
        updateStatusText()
    }

    func stop() {
        stopTimer()
        lastAlertDate = nil
        updateStatusText()
    }

    private func stopTimer() {
        if timer != nil {
            DiagLog.add("[geofence] monitor stopped")
        }
        timer?.invalidate()
        timer = nil
    }

    private func isSpoofingActive() -> Bool {
        let name = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
        return !name.isEmpty && LocationConfiguration.shared.currentCoordinates != nil
    }

    /// فحص واحد: يطلب موقعًا حقيقيًا واحدًا ثم يقارن المسافة بنقطة التزييف.
    func checkOnce() {
        guard isSpoofingActive() else {
            stop()
            return
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            manager.requestWhenInUseAuthorization()
        }
    }

    private func evaluate(_ coordinate: CLLocationCoordinate2D) {
        guard let spoofed = LocationConfiguration.shared.currentCoordinates else { return }
        let real = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let spoofedLoc = CLLocation(latitude: spoofed.latitude, longitude: spoofed.longitude)
        let distance = real.distance(from: spoofedLoc)
        lastCheck = Date()
        lastDistanceKm = distance / 1000
        DiagLog.add("[geofence] check: real vs spoofed distance = \(Int(distance)) m")
        if distance > radiusMeters {
            fireAlert(distanceKm: distance / 1000)
        }
        updateStatusText()
    }

    private func fireAlert(distanceKm: Double) {
        if let last = lastAlertDate, Date().timeIntervalSince(last) < alertCooldown {
            DiagLog.add("[geofence] alert suppressed (cooldown)")
            return
        }
        lastAlertDate = Date()
        let name = UserDefaults.standard.string(forKey: "currentLocationName") ?? "the spoofed location"
        let content = UNMutableNotificationContent()
        content.title = "You moved"
        content.body = "Your real location is now \(Int(distanceKm)) km away — spoofing is still active at \(name)."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "geofence-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            DiagLog.add("[geofence] notification add error=\(error?.localizedDescription ?? \"none\")")
        }
        lastAlert = content.body
        DiagLog.add("[geofence] ALERT: \(content.body)")
    }

    private func updateStatusText() {
        if !isEnabled {
            statusText = "Off"
        } else if !isSpoofingActive() {
            statusText = "Idle — spoofing not active"
        } else if let d = lastDistanceKm, let t = lastCheck {
            statusText = "Last check \(t.formatted(date: .omitted, time: .shortened)): real point \(Int(d)) km from the spoofed spot"
        } else {
            statusText = "Watching — first check runs in a few seconds"
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if (manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways),
           isEnabled, isSpoofingActive(), timer != nil {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        evaluate(loc.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DiagLog.add("[geofence] location check failed: \(error.localizedDescription)")
    }
}

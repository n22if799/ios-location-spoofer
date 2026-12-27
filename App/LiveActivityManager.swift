import ActivityKit
import Foundation

/// إدارة Live Activity الجلسة النشطة (Dynamic Island + قفل الشاشة):
/// تبدأ عند تأكيد التزييف، تتحدث سطر البروكسي مع كل فحص صحة، وتنتهي عند الإيقاف أو الفشل.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<SpoofActivityAttributes>?
    private var lastProxyStatus = ""

    private init() {}

    func startActivity(locationName: String, proxyStatus: String) {
        endActivity()
        lastProxyStatus = proxyStatus
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            DiagLog.add("[live-activity] Live Activities not enabled on this device")
            return
        }
        do {
            let attributes = SpoofActivityAttributes(locationName: locationName)
            let state = SpoofActivityAttributes.ContentState(startedAt: Date(), proxyStatus: proxyStatus)
            activity = try Activity.request(
                attributes: attributes,
                content: .init(state: state, staleDate: nil)
            )
            DiagLog.add("[live-activity] started for \(locationName)")
        } catch {
            DiagLog.add("[live-activity] request failed: \(error.localizedDescription)")
        }
    }

    /// تحديث سطر حالة البروكسي (يُستدعى من ProxyHealthMonitor بعد كل فحص).
    func updateProxyStatus(_ status: String) {
        guard let activity, lastProxyStatus != status else { return }
        lastProxyStatus = status
        let state = SpoofActivityAttributes.ContentState(
            startedAt: activity.content.state.startedAt,
            proxyStatus: status
        )
        Task {
            await activity.update(.init(state: state, staleDate: nil))
            DiagLog.add("[live-activity] proxy status updated → \(status)")
        }
    }

    func endActivity() {
        guard let activity else { return }
        self.activity = nil
        lastProxyStatus = ""
        let ending = activity
        Task {
            await ending.end(.init(state: ending.content.state, staleDate: nil), dismissalPolicy: .immediate)
            DiagLog.add("[live-activity] ended")
        }
    }
}

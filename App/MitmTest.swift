import Foundation
import Security

/// اختبار حاسم: هل يعمل MITM فعليًا لنطاق gs-loc.apple.com على هذا الجهاز؟
/// يرسل طلب HTTPS عبر البروكسي المحلي للنفق (127.0.0.1:8888) ويفحص جذر سلسلة شهادة TLS:
/// - الجذر "Location Spoofer CA" + نجاح TLS → الاعتراض يعمل والشهادة موثوقة: التزييف يجب أن يعمل
/// - الجذر لنا + فشل TLS → الاعتراض يعمل لكن الشهادة غير موثوقة: أكمل خطوة الثقة
/// - الجذر شهادة آبل الحقيقية → لا اعتراض: البروكسي غير مطبق على النطاق، أو iOS يرفض شهادتنا
///   (trustd pinning على iOS 26.2.1/26.5/26.7 منذ 2026-11-04) — وهذا يجيب سؤال جهاز 26.6.1
final class MitmTestDelegate: NSObject, URLSessionDataDelegate {
    var rootSummary: String = "?"

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let count = SecTrustGetCertificateCount(trust)
        if count > 0, let root = SecTrustGetCertificateAtIndex(trust, count - 1) {
            rootSummary = SecCertificateCopySubjectSummary(root) as String? ?? "?"
        }
        // نسمح للـ TLS بالإكمال بثقة النظام الافتراضية: نجاحها/فشلها جزء من النتيجة.
        completionHandler(.performDefaultHandling, nil)
    }
}

enum MitmTest {

    /// يشغّل الاختبار ويسجل النتيجة في InterceptionStatus ثم يستدعي completion على الخيط الرئيسي.
    static func run(completion: (() -> Void)? = nil) {
        DiagLog.add("[MITM] ===== mitm test (gs-loc.apple.com via local proxy) =====")
        let delegate = MitmTestDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        config.connectionProxyDictionary = [
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": 8888,
        ]
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        var request = URLRequest(url: URL(string: "https://gs-loc.apple.com/clls/wloc")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        session.dataTask(with: request) { _, _, error in
            DispatchQueue.main.async {
                session.finishTasksAndInvalidate()
                let root = delegate.rootSummary
                let ours = root.lowercased().contains("location spoofer")
                let state: InterceptionState
                if let error = error {
                    if ours {
                        state = .needsTrustSwitch
                        DiagLog.add("[MITM] ⚠️ interception ACTIVE (root: \(root)) but TLS trust FAILED — open Settings > General > About > Certificate Trust Settings, enable Location Spoofer CA, then retest")
                    } else {
                        state = .notIntercepting
                        DiagLog.add("[MITM] ❌ NOT intercepting: the server presented the real Apple chain (root: \(root)) — either the proxy is not applied to gs-loc (VPN off / wrong scope), or iOS rejected our certificate (trustd pinning on iOS 26+ / 27)")
                    }
                    DiagLog.add("[MITM] error detail: \(error.localizedDescription)")
                    DiagLog.add("[MITM] ===== end =====")
                } else {
                    // TLS نجح بثقة النظام الافتراضية → الشهادة موثوقة
                    if ours {
                        state = .trustedWorking
                        DiagLog.add("[MITM] ✅ MITM WORKS on this device: gs-loc.apple.com was intercepted with our CA (root: \(root)) and TLS trust passed — location spoofing should function")
                    } else {
                        state = .notIntercepting
                        DiagLog.add("[MITM] ❌ TLS passed but the root is '\(root)' — the request reached the REAL Apple server: interception is not applied (VPN off, wrong Proxy Scope, or Apple rejects our CA)")
                    }
                    DiagLog.add("[MITM] ===== end =====")
                }
                InterceptionStatus.record(state, rootSummary: root)
                completion?()
            }
        }.resume()
    }
}

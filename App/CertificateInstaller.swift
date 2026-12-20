import Foundation
import UIKit

enum CertificateInstaller {

    /// يجهّز ملف تعريف الشهادة (.mobileconfig) من الشهادة المضمّنة في التطبيق.
    /// لا يحتاج VPN ولا Safari — الملف يُشارك عبر ShareLink ثم يُثبَّت من Files.
    /// قبل الاستدعاء تُكتب الشهادة إلى App Group كي يستخدمها النفق.
    static func prepareProfile() -> URL? {
        guard CABundle.ensureSharedCA() else { return nil }
        return CABundle.makeMobileConfig()
    }
}

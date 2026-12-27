import ActivityKit

/// تعريف Live Activity الجلسة النشطة — يُترجم في هدف التطبيق وهدف الويدجت معًا (مجلد Shared).
struct SpoofActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// وقت بدء الجلسة — يُعرض كمؤقّت حي في الويدجت والجزيرة
        var startedAt: Date
        /// سطر حالة البروكسي: "Direct" أو سطر البروكسي الشمالي
        var proxyStatus: String
    }

    /// اسم الموقع المنتحل (ثابت لمدة الجلسة)
    var locationName: String
}

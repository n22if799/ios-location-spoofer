import Foundation

/// موقع محفوظ (مفضلة / آخر استخدام). كان معرّفًا سابقًا داخل CoordinateInputView.swift
/// وأُعيد إنشاؤه هنا بعد حذف ذلك الملف غير المستخدم — التوافق مع بيانات UserDefaults
/// المحفوظة سابقًا محفوظ (JSONDecoder يربط بأسماء الخصائص نفسها).
struct SavedLocation: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let latitude: Double
    let longitude: Double

    init(id: UUID = UUID(), name: String, latitude: Double, longitude: Double) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

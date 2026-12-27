import AppIntents
import CoreLocation

/// اختصارات Siri/App Intents للتزييف:
/// - Spoof to Place: يستقبل اسم مكان، يرمّزه جغرافيًا (CLGeocoder)، ثم يكتب أمر بدء
///   في App Group (نفس آلية الويدجت: widget_command + widget_last_*) ويفتح التطبيق،
///   والتطبيق ينفذ مسار Set Location كاملًا عند الفتح (handleWidgetCommand).
/// - Stop Spoofing: يكتب أمر إيقاف ويفتح التطبيق.
/// iOS لا يسمح بتشغيل نفق VPN من خلفية الـ Intent، لذا يُفتح التطبيق للتأكيد دائمًا.
/// تظهر هذه الاختصارات تلقائيًا في Siri وتطبيق Shortcuts (وقابلة للإسناد للـ Action Button).

struct SpoofToPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Spoof to Place"
    static var description = IntentDescription(
        "Geocodes a place name and starts spoofing there. The app opens to confirm and start the VPN."
    )
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Place", description: "Place name, city, or address",
               requestValueDialog: "Which place should I spoof to?")
    var placeName: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = placeName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return .result(dialog: "Give me a place name first.")
        }
        DiagLog.add("[siri] Spoof to Place: \(trimmed)")
        let geocoder = CLGeocoder()
        let placemarks = try? await geocoder.geocodeAddressString(trimmed)
        guard let placemark = placemarks?.first,
              let coordinate = placemark.location?.coordinate else {
            DiagLog.add("[siri] geocode failed for \(trimmed)")
            return .result(dialog: "I couldn't find \"\\(trimmed)\". Try a city name instead.")
        }
        let name = placemark.name?.isEmpty == false ? placemark.name! : trimmed
        let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer")
        shared?.set(name, forKey: "widget_last_name")
        shared?.set(coordinate.latitude, forKey: "widget_last_lat")
        shared?.set(coordinate.longitude, forKey: "widget_last_lon")
        shared?.set("start", forKey: "widget_command")
        DiagLog.add("[siri] start queued: \(name) @ \(coordinate.latitude), \(coordinate.longitude)")
        return .result(dialog: "Spoofing to \(name) — opening the app to confirm.")
    }
}

struct StopSpoofingIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Spoofing"
    static var description = IntentDescription(
        "Stops the active spoofing session. The app opens to finish the turn-off flow."
    )
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        DiagLog.add("[siri] Stop Spoofing requested")
        UserDefaults(suiteName: "group.dev.duti.location-spoofer")?.set("stop", forKey: "widget_command")
        return .result(dialog: "Stopping spoofing — opening the app.")
    }
}

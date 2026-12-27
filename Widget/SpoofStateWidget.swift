import WidgetKit
import SwiftUI
import AppIntents

/// ويدجت حالة التزييف: صغير + متوسط. يقرأ الحالة من App Group (يكتبها التطبيق عند التفعيل/الإيقاف)
/// وزر التبديل يطلق AppIntent يفتح التطبيق وينفذ الأمر — iOS لا يسمح بتشغيل النفق من داخل الويدجت.
struct SpoofEntry: TimelineEntry {
    let date: Date
    let active: Bool
    let name: String
}

struct SpoofProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpoofEntry { entry() }
    func getSnapshot(in context: Context, completion: @escaping (SpoofEntry) -> Void) {
        completion(entry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SpoofEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .never))
    }

    private func entry() -> SpoofEntry {
        let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer")
        return SpoofEntry(
            date: Date(),
            active: shared?.bool(forKey: "widget_spoofing_active") ?? false,
            name: shared?.string(forKey: "widget_spoofing_name") ?? ""
        )
    }
}

/// أمر التبديل من الويدجت: يكتب الأمر في App Group ويفتح التطبيق،
/// والتطبيق ينفذه عند الفتح (handleWidgetCommand في MapHomeView).
struct ToggleSpoofIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Spoofing"
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer")
        let active = shared?.bool(forKey: "widget_spoofing_active") ?? false
        shared?.set(active ? "stop" : "start", forKey: "widget_command")
        return .result()
    }
}

struct SpoofStateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SpoofStateWidget", provider: SpoofProvider()) { entry in
            SpoofWidgetView(entry: entry)
        }
        .configurationDisplayName("Spoofing State")
        .description("Shows whether spoofing is active, with a one-tap start/stop at the last used location.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SpoofWidgetView: View {
    let entry: SpoofEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: entry.active ? "mappin.circle.fill" : "mappin.circle")
                    .foregroundColor(entry.active ? .blue : .gray)
                Spacer()
            }
            Text(entry.active ? "Active" : "Off")
                .font(.headline)
            Text(entry.active ? (entry.name.isEmpty ? "Spoofing" : entry.name) : "Tap to start at last location")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            Spacer()
            Button(intent: ToggleSpoofIntent()) {
                Text(entry.active ? "Stop Spoofing" : "Start Spoofing")
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.bordered)
        }
        .padding(4)
    }
}

@main
struct LocationSpooferWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpoofStateWidget()
        SpoofLiveActivity()
    }
}

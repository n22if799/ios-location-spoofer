import ActivityKit
import WidgetKit
import SwiftUI

/// Live Activity الجلسة النشطة: بانر قفل الشاشة + عرض موسّع ومضغوط في Dynamic Island.
/// الاسم من attributes (ثابت للجلسة)، والوقت الحي وحالة البروكسي من ContentState.
struct SpoofLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SpoofActivityAttributes.self) { context in
            // Lock screen banner
            HStack(spacing: 12) {
                Image(systemName: "mappin.circle.fill")
                    .font(.title2)
                    .foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spoofing: \(context.attributes.locationName)")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    HStack(spacing: 10) {
                        Label {
                            Text(context.state.startedAt, style: .timer)
                                .monospacedDigit()
                        } icon: {
                            Image(systemName: "clock")
                        }
                        .font(.caption2)
                        Text(context.state.proxyStatus)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.55))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .foregroundColor(.blue)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.locationName)
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.startedAt, style: .timer)
                        .font(.caption)
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Proxy: \(context.state.proxyStatus)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(.blue)
            } compactTrailing: {
                Text(context.state.startedAt, style: .timer)
                    .font(.caption2)
                    .monospacedDigit()
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(.blue)
            }
        }
    }
}

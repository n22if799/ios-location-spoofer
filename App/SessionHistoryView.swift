import SwiftUI
import MapKit

/// شاشة سجل الجلسات: ملخص (ساعات هذا الأسبوع/الشهر + أكثر موقع) ثم قائمة الجلسات بتفاصيل كل جلسة.
struct SessionHistoryView: View {
    @StateObject private var log = SpoofSessionLog.shared
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            List {
                summaryHeader
                if log.sessions.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "book.closed")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text("No sessions yet")
                                .foregroundColor(.secondary)
                            Text("Sessions are recorded when spoofing is confirmed active and closed when you disable it or it fails.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                } else {
                    Section("Sessions") {
                        ForEach(log.sessions) { session in
                            NavigationLink {
                                SessionDetailView(session: session)
                            } label: {
                                sessionRow(session)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    log.delete(session)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Spoof History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !log.sessions.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear All", role: .destructive) {
                            showClearConfirm = true
                        }
                    }
                }
            }
            .confirmationDialog("Delete all session history?", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("Delete All", role: .destructive) {
                    log.clearAll()
                }
            }
        }
    }

    // MARK: - الملخص

    private var summaryHeader: some View {
        Section("Summary") {
            HStack(spacing: 20) {
                summaryTile(
                    icon: "clock",
                    title: "This week",
                    value: formatDuration(log.totalSeconds(inLastDays: 7)),
                    tint: .blue
                )
                Divider()
                summaryTile(
                    icon: "calendar",
                    title: "This month",
                    value: formatDuration(log.totalSeconds(inLastDays: 30)),
                    tint: .purple
                )
            }
            .padding(.vertical, 4)

            if let most = log.mostUsedLocation {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundColor(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Most-used location")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("\(most.name) — \(most.count) session\(most.count == 1 ? "" : "s")")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                }
            }
        }
    }

    private func summaryTile(icon: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - صف الجلسة

    private func sessionRow(_ session: SpoofSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle()
                    .fill(session.isOpen ? Color.blue : Color.gray)
                    .frame(width: 8, height: 8)
                Text(session.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Spacer()
                Text(formatDuration(session.duration))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text("\(session.start.formatted(date: .abbreviated, time: .shortened))" + (session.end.map { " → \($0.formatted(date: .omitted, time: .shortened))" } ?? " — still active"))
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    // MARK: - أدوات

    /// تنسيق مدة: ساعات/دقائق مختصرة (مثال "3 hr 42 min").
    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours) hr \(minutes) min"
        } else if minutes > 0 {
            return "\(minutes) min"
        } else {
            return "<1 min"
        }
    }
}

/// تفاصيل جلسة واحدة: كل الحقول + خريطة صغيرة لنقطة التزييف.
struct SessionDetailView: View {
    let session: SpoofSession

    var body: some View {
        List {
            Section {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                ))) {
                    Marker(session.name, coordinate: CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude))
                }
                .frame(height: 200)
                .listRowInsets(EdgeInsets())
            }
            Section("Details") {
                row("Location", session.name)
                row("Status", session.isOpen ? "Active now" : "Ended")
                row("Started", session.start.formatted(date: .long, time: .standard))
                if let end = session.end {
                    row("Ended", end.formatted(date: .long, time: .standard))
                }
                row("Duration", formatDuration(session.duration))
                row("Coordinates", String(format: "%.6f, %.6f", session.latitude, session.longitude))
                row("Proxy", session.proxy.isEmpty ? "Direct (no upstream)" : session.proxy)
                if !session.endReason.isEmpty {
                    row("End reason", session.endReason)
                }
            }
        }
        .navigationTitle("Session")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours) hr \(minutes) min"
        } else if minutes > 0 {
            return "\(minutes) min"
        } else {
            return "<1 min"
        }
    }
}

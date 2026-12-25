import SwiftUI
import UIKit

/// قائمة تحقق بعد ضبط الموقع بنجاح: تخبر المستخدم بالضبط ما يمنع آمـر من قبول الموقع الجديد.
/// الفحوصات الحية (TCP/MITM/IP) تحتاج VPN متصلًا؛ عنصرا إعادة التشغيل والخرائط تأكيدان يدويان.
struct VerificationSheetView: View {
    var onFinish: () -> Void

    enum CheckState {
        case notRun
        case running
        case pass(String)
        case fail(String)

        var iconName: String {
            switch self {
            case .notRun: return "circle.dashed"
            case .running: return "hourglass"
            case .pass: return "checkmark.circle.fill"
            case .fail: return "xmark.circle.fill"
            }
        }

        var color: Color {
            switch self {
            case .notRun: return .gray
            case .running: return .blue
            case .pass: return .green
            case .fail: return .red
            }
        }

        var message: String? {
            switch self {
            case .notRun, .running: return nil
            case .pass(let message): return message
            case .fail(let message): return message
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var tcpCheck: CheckState = .notRun
    @State private var mitmCheck: CheckState = .notRun
    @State private var restartCheck: CheckState = .notRun
    @State private var mapsCheck: CheckState = .notRun
    @State private var exitIPCheck: CheckState = .notRun

    var body: some View {
        NavigationView {
            List {
                Section(footer: Text("The live checks need the VPN connected. Item 3 is a manual confirmation — on iOS 26+ the system caches the old location until a full device restart, toggling Location Services alone is not enough.")) {
                    liveCheckRow(title: "Tunnel holds spoofing coordinates (TCP)",
                                 state: tcpCheck,
                                 actionTitle: "Run",
                                 action: runTCPCheck)
                    liveCheckRow(title: "Apple location interception (MITM, TLS OK)",
                                 state: mitmCheck,
                                 actionTitle: "Run",
                                 action: runMitmCheck)
                    restartRow
                    mapsRow
                    liveCheckRow(title: "Exit IP is Saudi",
                                 state: exitIPCheck,
                                 actionTitle: "Run",
                                 action: runExitIPCheck)
                }

                Section {
                    Button(action: { onFinish() }) {
                        Text("Done — activate spoofing")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .listRowBackground(Color.clear)
                    Text("Failing items tell you exactly what is blocking آمـر — fix them, re-run, then finish. Finishing activates spoofing and stops the VPN.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Verification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { onFinish() }
                }
            }
        }
    }

    // MARK: - الصفوف

    @ViewBuilder
    private func liveCheckRow(title: String, state: CheckState, actionTitle: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: state.iconName)
                    .foregroundColor(state.color)
                Text(title)
                    .font(.body)
                Spacer()
                if state == .notRun {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if let message = state.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(state.color)
            }
        }
        .padding(.vertical, 2)
    }

    private var restartRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: restartCheck.iconName)
                    .foregroundColor(restartCheck.color)
                Text("Device fully restarted")
                    .font(.body)
                Spacer()
                if restartCheck == .notRun {
                    Button(action: { restartCheck = .pass("Confirmed by user") }) {
                        Text("I restarted it")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if let message = restartCheck.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(restartCheck.color)
            }
        }
        .padding(.vertical, 2)
    }

    private var mapsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: mapsCheck.iconName)
                    .foregroundColor(mapsCheck.color)
                Text("Maps shows the spoofed city")
                    .font(.body)
                Spacer()
                HStack(spacing: 6) {
                    Button(action: {
                        if let url = URL(string: "maps://") {
                            UIApplication.shared.open(url)
                        }
                    }) {
                        Text("Open Maps")
                            .font(.subheadline)
                    }
                    .buttonStyle(.bordered)
                    if mapsCheck == .notRun {
                        Button(action: { mapsCheck = .pass("Confirmed by user") }) {
                            Text("It's correct")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            if let message = mapsCheck.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(mapsCheck.color)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - الفحوصات

    private func runTCPCheck() {
        tcpCheck = .running
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8888/coords")!)
        request.timeoutInterval = 3
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let enabled = obj["enabled"] as? Bool else {
                    tcpCheck = .fail("The Go proxy did not answer on 127.0.0.1:8888 — disconnect and reconnect the VPN, then re-run.")
                    return
                }
                if enabled {
                    let lat = obj["lat"] as? Double ?? 0
                    let lon = obj["lon"] as? Double ?? 0
                    tcpCheck = .pass(String(format: "Spoofing enabled at %.5f, %.5f", lat, lon))
                } else {
                    tcpCheck = .fail("The tunnel holds NO coordinates — the App Group entitlement was likely stripped when signing. Re-sign keeping the App Group for both the app and the tunnel, then set the location again.")
                }
            }
        }.resume()
    }

    private func runMitmCheck() {
        mitmCheck = .running
        MitmTest.run {
            switch InterceptionStatus.current.state {
            case .trustedWorking:
                mitmCheck = .pass("TLS trust passed — iOS accepts our CA for gs-loc.apple.com")
            case .needsTrustSwitch:
                mitmCheck = .fail("Interception works but the trust switch is OFF — enable Location Spoofer CA in Settings > General > About > Certificate Trust Settings, then re-run.")
            case .notIntercepting:
                mitmCheck = .fail("Not intercepting — check the VPN is connected and the Proxy Scope, or iOS rejected our CA (trustd pinning).")
            case .untested:
                mitmCheck = .fail("No result recorded — run again.")
            }
        }
    }

    private func runExitIPCheck() {
        exitIPCheck = .running
        var request = URLRequest(url: URL(string: "https://ipapi.co/json/")!)
        request.timeoutInterval = 10
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let ip = obj["ip"] as? String,
                      let country = obj["country_name"] as? String else {
                    exitIPCheck = .fail("Could not fetch the exit IP — check the network and re-run.")
                    return
                }
                let code = obj["country_code"] as? String ?? "??"
                let city = obj["city"] as? String ?? "?"
                if code == "SA" {
                    exitIPCheck = .pass("Exit IP \(ip) → \(city), Saudi Arabia ✓")
                } else {
                    exitIPCheck = .fail("Exit IP \(ip) → \(city), \(country) (\(code)) — servers comparing IP vs GPS will flag this. Set a Saudi upstream proxy in Settings (Proxy Scope = All traffic) or use a Saudi network.")
                }
            }
        }.resume()
    }
}

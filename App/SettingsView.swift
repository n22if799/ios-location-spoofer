import SwiftUI
import NetworkExtension

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showResetConfirm = false
    @State private var showCopiedToast = false
    @State private var proxyScope: ProxyScope = LocationConfiguration.shared.proxyScope
    @State private var upstreamProxy: String = LocationConfiguration.shared.upstreamProxy
    @State private var savedUpstreams: [String] = LocationConfiguration.shared.savedUpstreamProxies
    @State private var goProbe: GoCoordsInfo? = nil
    @State private var goProbeRefreshing = false
    @State private var wizardPresented = false
    @State private var wizardInput = ""
    @State private var wizardTesting = false
    @State private var wizardResult = ""
    @State private var wizardSaved = false
    @ObservedObject private var diagLog = DiagLog.shared
    @ObservedObject private var pool = ProxyPool.shared

    var body: some View {
        NavigationView {
            List {
                // 关于
                Section("About") {
                    HStack {
                        Text("Location Spoofer")
                        Spacer()
                        Text("Build \(buildNumber)")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(appVersion)
                            .foregroundColor(.secondary)
                    }
                }

                // Geo-fence alert: فحص هادئ للموقع الحقيقي كل 10 دقائق بينما التزييف نشط
                Section(header: Text("Alerts"),
                        footer: Text("While spoofing is active, quietly checks your real GPS every 10 minutes. If you move more than 50 km from the spoofed point, you get a local notification — at most one per hour. Off by default.")) {
                    Toggle(isOn: Binding(
                        get: { UserDefaults.standard.bool(forKey: "geofence_alert_enabled") },
                        set: { GeoFenceMonitor.shared.setEnabled($0) }
                    )) {
                        Label("Leaving-area alert", systemImage: "bell")
                    }
                    Text(GeoFenceMonitor.shared.statusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // Auto-reconnect on network change (on by default)
                Section(header: Text("Network"),
                        footer: Text("While spoofing is active, watches for network changes (Wi-Fi ↔ cellular). If the tunnel drops, the VPN is reconnected with the last coordinates and the verification check re-runs automatically.")) {
                    Toggle(isOn: Binding(
                        get: { NetworkReconnectMonitor.isAutoReconnectEnabled },
                        set: { NetworkReconnectMonitor.setAutoReconnectEnabled($0) }
                    )) {
                        Label("Auto-reconnect on network change", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                // Language (system / English / Arabic with RTL)
                Section(header: Text("Language"),
                        footer: Text("Arabic flips the layout to right-to-left. Fully applied after reopening the app.")) {
                    Picker("App language", selection: Binding(
                        get: { LanguageSettings.shared.choice },
                        set: { LanguageSettings.shared.choice = $0 }
                    )) {
                        ForEach(LanguageChoice.allCases, id: \.self) { choice in
                            Text(choice.displayName).tag(choice)
                        }
                    }
                }

                // 诊断信息
                Section("Diagnostics (use when contacting support)") {
                    diagnosticRow(label: "VPN Status", value: vpnStatusText)
                    diagnosticRow(label: "Certificate Status", value: certificateStatusText)
                    diagnosticRow(label: "Current Spoofed Location", value: currentLocationText)
                    diagnosticRow(label: "Current Coordinates", value: currentCoordinatesText)
                    diagnosticRow(label: "Initial Setup", value: setupCompletedText)
                    diagnosticRow(label: "Proxy Scope", value: proxyScope == .appleOnly ? "Apple location only" : "All traffic")
                    diagnosticRow(label: "Upstream Proxy", value: upstreamStatusText)

                    Button(action: { copyDiagnostic() }) {
                        HStack {
                            Image(systemName: "doc.on.doc")
                            Text(showCopiedToast ? "Copied" : "Copy Diagnostics (incl. flow logs)")
                            Spacer()
                        }
                        .foregroundColor(showCopiedToast ? .green : .blue)
                    }
                }

                // Go Proxy live status (TCP, no IPC) — يجعل مشاكل توقيع App Group مرئية بلا Flow Logs
                Section(header: HStack {
                        Text("Go Proxy (tunnel live status)")
                        Spacer()
                        Button(action: { refreshGoStatus() }) {
                            HStack(spacing: 4) {
                                Image(systemName: goProbeRefreshing ? "hourglass" : "arrow.clockwise")
                                Text("Refresh")
                            }
                            .font(.caption)
                            .foregroundColor(.blue)
                        }
                        .disabled(goProbeRefreshing)
                    },
                    footer: Text("Queries the tunnel's Go proxy directly over TCP (127.0.0.1:8888/coords) — no IPC involved. If it is reachable but spoofing shows DISABLED, the tunnel cannot read the shared coordinates: keep the App Group entitlement when re-signing.")) {
                    if let info = goProbe {
                        diagnosticRow(label: "Go proxy", value: info.reachable ? "Reachable ✓" : "Not reachable ✗")
                        if info.reachable {
                            diagnosticRow(label: "Spoofing in tunnel", value: info.enabled == true ? "Enabled ✓" : "DISABLED ✗")
                            if let lat = info.lat, let lon = info.lon {
                                diagnosticRow(label: "Tunnel coordinates", value: String(format: "%.5f, %.5f", lat, lon))
                            }
                        }
                        Text(goDiagnosisText)
                            .font(.caption)
                            .foregroundColor(info.reachable && info.enabled == false ? .orange : .secondary)
                        if !LocationConfiguration.shared.upstreamProxy.isEmpty, ProxyHealthMonitor.shared.snapshot != nil {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(ProxyHealthMonitor.shared.latencyColor)
                                    .frame(width: 8, height: 8)
                                Text(ProxyHealthMonitor.shared.latencyText)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                            }
                        } else if !LocationConfiguration.shared.upstreamProxy.isEmpty {
                            Text("Latency: measured by a small HTTPS request through the proxy — run Stealth Check or wait for the next auto-test.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text("Press Refresh to query the tunnel's Go proxy over TCP. The VPN must be connected.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // 代理范围 / 沙特上游代理(向导)
                Section(header: Text("Proxy Scope"),
                        footer: Text("Apple location only: only Apple's location lookup uses the local proxy, so other apps (and آمـر) don't see a system proxy; their traffic goes over the physical network. All traffic: legacy full proxy — required for the Saudi upstream proxy to change the IP that servers see. Reconnect the VPN after changing.")) {
                    Picker("Apply proxy to", selection: $proxyScope) {
                        Text("Apple location only (stealth)").tag(ProxyScope.appleOnly)
                        Text("All traffic (legacy)").tag(ProxyScope.all)
                    }
                    .onChange(of: proxyScope) { _, newValue in
                        LocationConfiguration.shared.proxyScope = newValue
                        DiagLog.add("[Proxy] scope → \(newValue == .appleOnly ? "Apple location only (stealth)" : "All traffic (legacy)") — reconnect VPN to apply")
                    }

                    Button(action: {
                        wizardInput = LocationConfiguration.shared.upstreamProxy
                        wizardSaved = !wizardInput.isEmpty
                        wizardResult = ""
                        wizardPresented = true
                    }) {
                        HStack {
                            Image(systemName: "globe")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Saudi proxy setup wizard")
                                    .font(.body)
                                Text(upstreamStatusText)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .foregroundColor(.blue)
                    }
                    Text("Proxy pool: the active proxy sits in the list below. If it fails its health check twice in a row while spoofing is active, the next enabled proxy takes over automatically (reconnect the VPN to apply).")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    ForEach(pool.entries) { entry in
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { pool.isEnabled(entry.value) },
                                set: { pool.setEnabled(entry.value, $0) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.value)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Text(entry.value == LocationConfiguration.shared.upstreamProxy ? "Active" : (entry.enabled ? "Standby" : "Disabled"))
                                        .font(.caption2)
                                        .foregroundColor(entry.value == LocationConfiguration.shared.upstreamProxy ? .blue : .secondary)
                                }
                            }
                            Button(action: { pool.move(entry.value, up: true) }) {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            Button(action: { pool.move(entry.value, up: false) }) {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            Button(role: .destructive, action: { pool.remove(entry.value) }) {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .font(.caption)
                    }
                }

                // 反检测自检
                Section(header: Text("Stealth Check"),
                        footer: Text("Lists what another app can read from this device while the VPN is connected. Run MITM Test answers definitively whether iOS lets us intercept Apple's location service on this iOS version. Results go to the Flow Logs below.")) {
                    Button(action: { ExposureCheck.run() }) {
                        HStack {
                            Image(systemName: "eye")
                            Text("Run Exposure Check")
                            Spacer()
                        }
                        .foregroundColor(.blue)
                    }
                    Button(action: { SelfTest.run() }) {
                        HStack {
                            Image(systemName: "checkmark.seal")
                            Text("Run Self Test")
                            Spacer()
                        }
                        .foregroundColor(.blue)
                    }
                    Button(action: { MitmTest.run() }) {
                        HStack {
                            Image(systemName: "shield.lefthalf.filled")
                            Text("Run MITM Test")
                            Spacer()
                        }
                        .foregroundColor(.blue)
                    }
                }

                // 流程日志
                Section(header: HStack {
                    Text("Flow Logs (most recent \(diagLog.entries.count))")
                    Spacer()
                    Button("Clear") { diagLog.clear() }
                        .font(.caption)
                        .foregroundColor(.red)
                        .disabled(diagLog.entries.isEmpty)
                }) {
                    Button(action: { queryGoLogsViaIPC() }) {
                        HStack {
                            Image(systemName: "arrow.down.doc")
                            Text("Fetch Go Proxy Logs (IPC)")
                            Spacer()
                        }
                        .foregroundColor(.blue)
                    }
                    if diagLog.entries.isEmpty {
                        Text("No logs yet. Run \"Set as Location\" once and come back.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(diagLog.entries.reversed()) { entry in
                            Text(entry.formatted)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // 危险操作
                Section("Advanced") {
                    Button(role: .destructive, action: { showResetConfirm = true }) {
                        HStack {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Reset App (clears all settings and favorites)")
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // تحديث تلقائي عند الفتح لو الـ VPN متصل
                if ContentView.vpnManager?.connection.status == .connected {
                    refreshGoStatus()
                }
                // Proxy health: فحص فوري عند الفتح لو بروكسي شمالي محفوظ
                ProxyHealthMonitor.shared.testIfConfigured()
                // Proxy pool: مزامنة القائمة مع البروكسي المحفوظ
                ProxyPool.shared.syncWithSaved()
            }
            .sheet(isPresented: $wizardPresented) {
                saudiProxyWizard
            }
            .alert("Confirm Reset App?", isPresented: $showResetConfirm) {
                Button("Cancel", role: .cancel) { }
                Button("Reset", role: .destructive) { resetApp() }
            } message: {
                Text("This clears all settings, favorites, and certificate state.\n\nYou will need to go through the initial setup again after resetting.")
            }
        }
    }

    // MARK: - 诊断信息收集

    @ViewBuilder
    private func diagnosticRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .font(.system(.body, design: .monospaced))
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
    }

    private var vpnStatusText: String {
        guard let manager = ContentView.vpnManager else {
            return "Not initialized"
        }
        switch manager.connection.status {
        case .invalid:        return "Invalid"
        case .disconnected:   return "Disconnected"
        case .connecting:     return "Connecting"
        case .connected:      return "Connected"
        case .reasserting:    return "Reasserting"
        case .disconnecting:  return "Disconnecting"
        @unknown default:     return "Unknown"
        }
    }

    private var certificateStatusText: String {
        let downloaded = UserDefaults.standard.bool(forKey: "certDownloaded")
        let installed = UserDefaults.standard.bool(forKey: "certInstalled")
        let trusted = UserDefaults.standard.bool(forKey: "certTrusted")
        if trusted { return "Trusted" }
        if installed { return "Installed, not trusted" }
        if downloaded { return "Downloaded, not installed" }
        return "Not configured"
    }

    private var currentLocationText: String {
        UserDefaults.standard.string(forKey: "currentLocationName") ?? "None"
    }

    private var currentCoordinatesText: String {
        guard let coords = LocationConfiguration.shared.currentCoordinates else {
            return "None"
        }
        return String(format: "%.6f, %.6f", coords.latitude, coords.longitude)
    }

    private var setupCompletedText: String {
        UserDefaults.standard.bool(forKey: "firstSetupCompleted") ? "Completed" : "Not completed"
    }

    private func copyDiagnostic() {
        let logBlock = diagLog.entries.isEmpty
            ? "(no logs)"
            : diagLog.entries.map { $0.formatted }.joined(separator: "\n")

        let info = """
        Location Spoofer Diagnostics
        ─────────────
        App version: \(appVersion)
        Build: \(buildNumber)
        VPN status: \(vpnStatusText)
        Certificate status: \(certificateStatusText)
        Current spoofed location: \(currentLocationText)
        Current coordinates: \(currentCoordinatesText)
        Initial setup: \(setupCompletedText)

        ─── Flow Logs ───
        \(logBlock)
        """
        UIPasteboard.general.string = info
        showCopiedToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            showCopiedToast = false
        }
    }

    /// 通过 IPC 从 Tunnel 拉取 Go 端日志缓冲(handleLocationRequest 的逐次追踪)。
    /// 收到的字符串按行拆开,逐行 DiagLog.add 前缀 [Go] 写进流程日志显示。
    private func queryGoLogsViaIPC() {
        guard let manager = ContentView.vpnManager,
              let session = manager.connection as? NETunnelProviderSession else {
            DiagLog.add("[Go Logs] session unavailable (manager nil or connection is not NETunnelProviderSession)")
            return
        }
        let request = Data("getLogs".utf8)
        do {
            try session.sendProviderMessage(request) { response in
                DispatchQueue.main.async {
                    guard let data = response, !data.isEmpty else {
                        DiagLog.add("[Go Logs] fetch returned empty (no new Go logs or tunnel not ready)")
                        return
                    }
                    guard let text = String(data: data, encoding: .utf8) else {
                        DiagLog.add("[Go Logs] decode failed: \(data.count) bytes not UTF-8")
                        return
                    }
                    let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
                    DiagLog.add("[Go Logs] fetched \(lines.count) entries")
                    for line in lines {
                        DiagLog.add("[Go] \(line)")
                    }
                }
            }
        } catch {
            DiagLog.add("[Go Logs] sendProviderMessage error: \(error.localizedDescription)")
        }
    }

    // MARK: - Go Proxy live status (TCP)

    /// لقطة حالة سيرفر Go داخل النفق عبر نقطة /coords (TCP مباشر، بلا IPC).
    struct GoCoordsInfo {
        let reachable: Bool
        let enabled: Bool?
        let lat: Double?
        let lon: Double?
    }

    private func refreshGoStatus() {
        guard !goProbeRefreshing else { return }
        goProbeRefreshing = true
        // Proxy latency: Refresh يقيس زمن الاستجابة عبر البروكسي أيضًا
        ProxyHealthMonitor.shared.testIfConfigured()
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8888/coords")!)
        request.timeoutInterval = 3
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                goProbeRefreshing = false
                guard error == nil, let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let enabled = obj["enabled"] as? Bool else {
                    goProbe = GoCoordsInfo(reachable: false, enabled: nil, lat: nil, lon: nil)
                    DiagLog.add("[Go card] TCP /coords unreachable")
                    return
                }
                let info = GoCoordsInfo(reachable: true, enabled: enabled,
                                        lat: obj["lat"] as? Double, lon: obj["lon"] as? Double)
                goProbe = info
                DiagLog.add("[Go card] TCP /coords: enabled=\(info.enabled) lat=\(String(format: "%.5f", info.lat ?? 0)) lon=\(String(format: "%.5f", info.lon ?? 0))")
            }
        }.resume()
    }

    private var goDiagnosisText: String {
        guard let info = goProbe else { return "" }
        if ContentView.vpnManager?.connection.status != .connected {
            return "Connect the VPN first, then refresh — the Go proxy lives inside the tunnel process."
        }
        if !info.reachable {
            return "⚠️ The Go proxy did not answer on 127.0.0.1:8888 while the VPN is connected — disconnect and reconnect the VPN, then refresh again."
        }
        if info.enabled == false {
            return "⚠️ The tunnel is running WITHOUT coordinates: it cannot read the shared App Group data. The App Group entitlement was most likely stripped when signing — re-sign keeping the App Group for both the app and the tunnel, then set the location again."
        }
        return "✓ The tunnel holds active spoofing coordinates."
    }

    // MARK: - Saudi proxy wizard

    /// يوحّد إدخال المستخدم إلى رابط http كامل: host:port أو صيغة كاملة مع مستخدم وكلمة مرور.
    private func normalizeUpstream(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard let url = URL(string: value), let host = url.host, !host.isEmpty else { return nil }
        let port = url.port ?? (url.scheme == "https" ? 443 : 80)
        guard (80...65535).contains(port) else { return nil }
        return value
    }

    private var wizardNormalized: String? {
        normalizeUpstream(wizardInput)
    }

    private func testWizardProxy() {
        guard let normalized = wizardNormalized, !wizardTesting else { return }
        wizardTesting = true
        wizardResult = "Testing exit country through the proxy…"
        DiagLog.add("[Proxy wizard] testing \(normalized)")
        ProxyTester.test(upstream: normalized) { result in
            wizardTesting = false
            if result.ok {
                LocationConfiguration.shared.upstreamProxy = normalized
                LocationConfiguration.shared.addSavedUpstreamProxy(normalized)
                savedUpstreams = LocationConfiguration.shared.savedUpstreamProxies
                ProxyPool.shared.syncWithSaved()
                LocationConfiguration.shared.proxyScope = .all
                proxyScope = .all
                wizardSaved = true
                wizardResult = ""
                DiagLog.add("[Proxy wizard] PASS \(result.ip) → \(result.city) — saved, scope → All traffic, reconnect VPN to apply")
            } else {
                wizardResult = "Test failed: \(result.message) — got \(result.countryCode) \(result.country). Check the credentials, or that the proxy really exits in Saudi Arabia."
                DiagLog.add("[Proxy wizard] FAIL \(result.message) — \(result.countryCode)")
            }
        }
    }

    private var saudiProxyWizard: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Why a Saudi proxy?")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text("Servers see the exit IP of your connection. Spoofing changes your GPS location, but the network IP stays where you physically are. A Saudi HTTP proxy routes your traffic through a computer inside Saudi Arabia, so location-checked services see a Saudi IP.")
                        .font(.body)
                    Text("Get one from IPRoyal (Royal Residential — add -country-sa to the username) or run tinyproxy on a VPS in Dammam, then paste the details below.")
                        .font(.body)
                        .foregroundColor(.secondary)

                    Text("Proxy details")
                        .font(.headline)
                    TextField("user:pass@host:port or host:port", text: $wizardInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textFieldStyle(.roundedBorder)
                    if !wizardInput.isEmpty {
                        if let normalized = wizardNormalized {
                            Text("Will use: \(normalized)")
                                .font(.caption)
                                .foregroundColor(.green)
                        } else {
                            Text("Invalid — expected host:port or http://user:pass@host:port")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }

                    if !wizardSaved {
                        Button(action: { testWizardProxy() }) {
                            HStack {
                                Image(systemName: wizardTesting ? "hourglass" : "checkmark.shield")
                                Text(wizardTesting ? "Testing…" : "Test & Save")
                            }
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .background(wizardNormalized != nil && !wizardTesting ? Color.blue : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                        .disabled(wizardNormalized == nil || wizardTesting)
                        if !wizardResult.isEmpty {
                            Text(wizardResult)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Label("Proxy saved — Proxy Scope switched to All traffic", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundColor(.green)
                        Text("Reconnect the VPN from the map screen to apply, then run Stealth Check to confirm a Saudi exit IP.")
                            .font(.body)
                        Button(action: {
                            ContentView.vpnManager?.connection.stopVPNTunnel()
                            DiagLog.add("[Proxy wizard] VPN disconnected — reconnect from the map to apply the new proxy")
                            wizardPresented = false
                        }) {
                            Text("Disconnect VPN now")
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .background(Color.orange)
                                .foregroundColor(.white)
                                .cornerRadius(10)
                        }
                    }
                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Saudi Proxy Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { wizardPresented = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - 沙特上游代理

    private var upstreamStatusText: String {
        let value = LocationConfiguration.shared.upstreamProxy
        return value.isEmpty ? "Direct (device IP)" : value
    }

    private func applyUpstreamProxy() {
        LocationConfiguration.shared.upstreamProxy = upstreamProxy
        let value = upstreamProxy.trimmingCharacters(in: .whitespaces)
        if value.isEmpty {
            DiagLog.add("[Proxy] upstream cleared (direct) — reconnect VPN to apply")
        } else {
            DiagLog.add("[Proxy] upstream saved → \(value) — reconnect VPN to apply")
        }
    }

    // MARK: - 重置 App

    private func resetApp() {
        // 断开 VPN
        ContentView.vpnManager?.connection.stopVPNTunnel()
        // 清坐标
        LocationConfiguration.shared.clearCoordinates()
        // 清所有 UserDefaults key
        let keys = [
            "firstSetupCompleted",
            "certDownloaded", "certInstalled", "certTrusted",
            "currentLocationName", "savedLocations", "recentLocations",
            "proxy_scope", "proxy_upstream", "proxy_upstream_saved"
        ]
        for key in keys {
            UserDefaults.standard.removeObject(forKey: key)
        }
        // 清诊断日志
        DiagLog.shared.clear()
        dismiss()
    }
}

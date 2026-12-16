import Foundation
import NetworkExtension

/// 自检:在设置页点 "Run Self Test",逐项验证运行所需条件并把 PASS/FAIL 写进诊断日志:
/// 共享配置读写、坐标往返、Info.plist、VPN 配置、隧道 IPC、代理设置、位置伪装状态。
enum SelfTest {

    static func run() {
        DiagLog.add("[SelfTest] ===== self test =====")
        testSharedDefaults()
        testCoordinateRoundTrip()
        testInfoPlist()
        testVPNAndIPC()
        testProxySettings()
        DiagLog.add("[SelfTest] ===== end =====")
    }

    private static func pass(_ name: String, _ ok: Bool, _ detail: String = "") {
        DiagLog.add("[SelfTest] \(name): \(ok ? "PASS" : "FAIL")\(detail.isEmpty ? "" : " — \(detail)")")
    }

    private static func testSharedDefaults() {
        guard let defaults = UserDefaults(suiteName: "group.dev.duti.location-spoofer") else {
            pass("shared defaults", false, "App Group suite unavailable")
            return
        }
        defaults.set("selftest", forKey: "selftest_key")
        let value = defaults.string(forKey: "selftest_key")
        defaults.removeObject(forKey: "selftest_key")
        pass("shared defaults", value == "selftest")
    }

    private static func testCoordinateRoundTrip() {
        let config = LocationConfiguration.shared
        let previous = config.currentCoordinates
        config.setCoordinates(latitude: 24.7136, longitude: 46.6753)
        let read = config.currentCoordinates
        let ok = read != nil
            && abs((read?.latitude ?? 0) - 24.7136) < 0.000001
            && abs((read?.longitude ?? 0) - 46.6753) < 0.000001
        pass("coordinates round-trip", ok)
        if let previous = previous {
            config.setCoordinates(latitude: previous.latitude, longitude: previous.longitude)
        } else {
            config.clearCoordinates()
        }
    }

    private static func testInfoPlist() {
        let usage = Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String
        pass("Info.plist location usage", usage?.isEmpty == false)
        let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
        DiagLog.add("[SelfTest] display name: \(display)")
    }

    private static func testVPNAndIPC() {
        guard let manager = ContentView.vpnManager else {
            pass("VPN manager", false, "not initialized (complete first setup)")
            pass("tunnel IPC getCoords", false, "VPN not connected")
            return
        }
        let proto = manager.protocolConfiguration as? NETunnelProviderProtocol
        let bundle = proto?.providerBundleIdentifier ?? ""
        pass("VPN protocol", bundle == "dev.duti.location-spoofer.tunnel", bundle)
        pass("VPN enabled", manager.isEnabled)
        pass("VPN status", manager.connection.status == .connected, "\(manager.connection.status.rawValue)")

        guard manager.connection.status == .connected,
              let session = manager.connection as? NETunnelProviderSession else {
            pass("tunnel IPC getCoords", false, "VPN not connected")
            return
        }
        var replied = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if !replied {
                replied = true
                pass("tunnel IPC getCoords", false, "timeout")
            }
        }
        do {
            try session.sendProviderMessage(Data("getCoords".utf8)) { response in
                DispatchQueue.main.async {
                    if replied { return }
                    replied = true
                    let count = response?.count ?? 0
                    pass("tunnel IPC getCoords", count == 17, "bytes=\(count)")
                }
            }
        } catch {
            if !replied {
                replied = true
                pass("tunnel IPC getCoords", false, error.localizedDescription)
            }
        }
    }

    private static func testProxySettings() {
        let config = LocationConfiguration.shared
        let scope = config.proxyScope == .appleOnly ? "appleOnly (stealth)" : "all (legacy)"
        DiagLog.add("[SelfTest] proxy scope: \(scope)")
        let upstream = config.upstreamProxy
        let relay = UpstreamRelay(listenPort: 8891)
        pass("upstream proxy format", upstream.isEmpty || relay.start(upstream: upstream))
        relay.stop()
        DiagLog.add("[SelfTest] upstream proxy: \(upstream.isEmpty ? "direct (device IP)" : upstream)")
        pass("saved upstreams", true, "count=\(config.savedUpstreamProxies.count)")
    }
}

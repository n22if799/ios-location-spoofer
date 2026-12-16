import Foundation
import CFNetwork
import Darwin
import UIKit

/// 反检测自检:在设置页点一下,把"别的 App(比如 آمـر)能读到的、会暴露定位伪装的信号"写进诊断日志,
/// 并按信号估算一个"被检测概率"(detection estimate,5%–95%)。
/// 纯读取,不改任何网络配置。
enum ExposureCheck {

    private final class Report {
        var proxyEnabled = false
        var globalProxy = false
        var matchDomains: [String] = []
        var vpnInterfaces: [String] = []
        var dnsServers: [String] = []
        var publicIP = ""
        var ipCountry = ""
        var ipCountryCode = ""
        var ipCity = ""
        var distanceKm: Double = -1
    }

    static func run() {
        let report = Report()
        DiagLog.add("[Check] ===== self-exposure check (what another app can read) =====")
        reportProxy(report)
        reportInterfaces(report)
        reportDNS(report)
        DiagLog.add("[Check] cert: iOS has no public API to enumerate user-installed root certificates (SecTrustCopyAnchorCertificates is unavailable on iOS) — the CA name is not exposed to apps")
        reportCompatibility()
        checkPublicIPLocation(report) {
            logEstimate(report)
            DiagLog.add("[Check] ===== end =====")
        }
    }

    // MARK: - 逐项检查

    /// 1) 系统代理。PacketTunnel 的 proxySettings 会出现在 CFNetworkCopySystemProxySettings() 的字典里。
    private static func reportProxy(_ report: Report) {
        guard let raw = CFNetworkCopySystemProxySettings()?.takeRetainedValue() else {
            DiagLog.add("[Check] proxy: CFNetworkCopySystemProxySettings() returned nil")
            return
        }
        guard let settings = raw as? [String: Any] else {
            DiagLog.add("[Check] proxy: settings is not a string dictionary")
            return
        }
        let httpOn = (settings["HTTPEnable"] as? Int) ?? 0
        let httpHost = (settings["HTTPProxy"] as? String) ?? "-"
        let httpPort = (settings["HTTPPort"] as? Int) ?? 0
        let httpsOn = (settings["HTTPSEnable"] as? Int) ?? 0
        let httpsHost = (settings["HTTPSProxy"] as? String) ?? "-"
        let httpsPort = (settings["HTTPSPort"] as? Int) ?? 0
        report.proxyEnabled = httpOn != 0 || httpsOn != 0
        let matchDomains = (settings["MatchDomains"] as? [String]) ?? []
        report.matchDomains = matchDomains
        report.globalProxy = report.proxyEnabled && matchDomains.isEmpty
        DiagLog.add("[Check] proxy: http=\(httpOn) \(httpHost):\(httpPort) https=\(httpsOn) \(httpsHost):\(httpsPort)")
        if matchDomains.isEmpty {
            DiagLog.add("[Check] proxy: MatchDomains=none (global proxy — every app sees a proxy is on)")
        } else {
            DiagLog.add("[Check] proxy: MatchDomains=\(matchDomains.joined(separator: ",")) (only these domains use the proxy)")
        }
        if LocationConfiguration.shared.proxyScope == .appleOnly {
            DiagLog.add("[Check] note: Apple-only scope intentionally hides the proxy from other apps — an empty proxy read above can be expected even with the VPN connected")
        }
    }

    /// 2) VPN 虚拟网卡。PacketTunnel 开着时一定有 utunN,getifaddrs 一眼可见。
    private static func reportInterfaces(_ report: Report) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else {
            DiagLog.add("[Check] interfaces: getifaddrs failed")
            return
        }
        defer { freeifaddrs(head) }

        var names = Set<String>()
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let node = cursor {
            if let cName = node.pointee.ifa_name {
                names.insert(String(cString: cName))
            }
            cursor = node.pointee.ifa_next
        }
        let vpnLike = names
            .filter { $0.hasPrefix("utun") || $0.hasPrefix("ppp") || $0.hasPrefix("ipsec") }
            .sorted()
        report.vpnInterfaces = vpnLike
        DiagLog.add("[Check] interfaces: vpn-like=\(vpnLike.joined(separator: ",")) (utun present = VPN is on)")
    }

    /// 3) DNS。/etc/resolv.conf 多数 iOS 版本可读。
    private static func reportDNS(_ report: Report) {
        let text = (try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8)) ?? ""
        let servers = text
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("nameserver") }
        report.dnsServers = servers
        if servers.isEmpty {
            DiagLog.add("[Check] dns: /etc/resolv.conf unreadable/empty")
        } else {
            DiagLog.add("[Check] dns: \(servers.joined(separator: "; "))")
        }
    }

    /// 4) 服务端看到的出口 IP。定位伪装改不了出口 IP;查 IP 的国家/城市并与伪装坐标比对。
    /// 使用 HTTPS 的 ipapi.co(免费、无需 key);在 All traffic + 上游代理模式下也走上游,看到的就是服务端看到的 IP。
    private static func checkPublicIPLocation(_ report: Report, completion: @escaping () -> Void) {
        guard let url = URL(string: "https://ipapi.co/json/") else {
            completion()
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                defer { completion() }
                if let error = error {
                    DiagLog.add("[Check] ip: lookup failed (\(error.localizedDescription))")
                    return
                }
                guard let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    DiagLog.add("[Check] ip: lookup returned unexpected response")
                    return
                }
                let ip = (json["ip"] as? String) ?? "?"
                let code = (json["country_code"] as? String) ?? "?"
                let country = (json["country_name"] as? String) ?? "?"
                let city = (json["city"] as? String) ?? "?"
                let ipLat = (json["latitude"] as? Double) ?? 0
                let ipLon = (json["longitude"] as? Double) ?? 0
                report.publicIP = ip
                report.ipCountryCode = code
                report.ipCountry = country
                report.ipCity = city
                DiagLog.add("[Check] ip: \(ip) → \(city), \(country) (\(code))")
                if code != "SA" {
                    DiagLog.add("[Check] ⚠️ exit IP is outside Saudi (\(country)) — servers see the connection coming from abroad. Spoofing cannot change the exit IP: use a Saudi network, or set Proxy Scope to All traffic with a Saudi upstream proxy")
                }
                guard let coords = LocationConfiguration.shared.currentCoordinates else {
                    DiagLog.add("[Check] ip: no spoofed location to compare")
                    return
                }
                let km = distanceKm(ipLat, ipLon, coords.latitude, coords.longitude)
                report.distanceKm = km
                if km > 50 {
                    DiagLog.add("[Check] ⚠️ IP location is \(Int(km)) km away from the spoofed coordinates — servers comparing IP vs GPS will flag this")
                } else {
                    DiagLog.add("[Check] ip: \(Int(km)) km from spoofed coordinates ✓")
                }
            }
        }.resume()
    }

    /// 5) iOS 版本兼容性提示:从 2026-11-04 起,多个 iOS 版本(26.2.1/26.5/26.7、18.5/18.7 等)
    /// 报 location 服务 MITM 被 trustd 证书固定(pinning)拒绝;iOS 27 beta 6 起拒绝非 Apple CA(即使已完全信任)。
    /// iOS 26+ 的 locationd 会把定位缓存在内存,设置后需重启设备才能生效(开关定位服务不够)。
    private static func reportCompatibility() {
        let version = UIDevice.current.systemVersion
        DiagLog.add("[Check] iOS \(version)")
        let parts = version.split(separator: ".").compactMap { Int($0) }
        let major = parts.first ?? 0
        let minor = parts.count > 1 ? parts[1] : 0
        if major >= 27 {
            DiagLog.add("[Check] ⚠️ iOS 27+: Apple rejects non-Apple CA for location service (pinned) — MITM may not work at all")
        } else if major == 26 || (major == 18 && minor >= 5) {
            DiagLog.add("[Check] ⚠️ iOS \(version): location MITM may be rejected by trustd pinning for gs-loc.apple.com (reported since 2026-11-04)")
        }
        if major >= 26 {
            DiagLog.add("[Check] ℹ️ iOS 26+: locationd caches fixes — restart the device after setting the location; toggling Location Services is not enough")
        }
    }

    // MARK: - 概率估算

    private static func logEstimate(_ report: Report) {
        var score = 5
        var factors: [String] = []

        if report.proxyEnabled {
            if report.globalProxy {
                score += 25
                factors.append("proxy global +25")
            } else {
                score += 15
                factors.append("proxy for apple domains +15")
            }
        }
        if !report.vpnInterfaces.isEmpty {
            score += 20
            factors.append("vpn utun +20")
        }
        if !report.ipCountryCode.isEmpty && report.ipCountryCode != "SA" {
            score += 30
            factors.append("ip outside Saudi +30")
        }
        if report.distanceKm > 50 {
            score += 15
            factors.append("ip vs spoof > 50 km +15")
        }
        score = min(95, score)

        let detail = factors.isEmpty ? "no extra exposure found" : factors.joined(separator: ", ")
        DiagLog.add("[Check] detection estimate: \(score)% (base 5 for CoreLocation spoof, \(detail))")
    }

    private static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return r * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}

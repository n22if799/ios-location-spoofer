import Foundation
import CFNetwork
import Darwin

/// 反检测自检:在设置页点一下,把"别的 App(比如 آمـر)能读到的、会暴露定位伪装的信号"写进诊断日志。
/// 纯读取,不改任何网络配置;只是把当前 VPN 必然带出来的暴露面列给你看。
enum ExposureCheck {

    static func run() {
        DiagLog.add("[Check] ===== self-exposure check (what another app can read) =====")
        reportProxy()
        reportInterfaces()
        reportDNS()
        DiagLog.add("[Check] cert: iOS 没有公开 API 可枚举用户安装的根证书(SecTrustCopyAnchorCertificates 在 iOS 不可用),CA 名称不会暴露给 App")
        DiagLog.add("[Check] ===== end =====")
    }

    /// 1) 系统代理。PacketTunnel 的 proxySettings 会出现在 CFNetworkCopySystemProxySettings() 的字典里,
    ///    别的 App 一行代码就能看到 127.0.0.1:8888 —— 这是本方案最大的暴露面。
    private static func reportProxy() {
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
        DiagLog.add("[Check] proxy: http=\(httpOn) \(httpHost):\(httpPort) https=\(httpsOn) \(httpsHost):\(httpsPort)")
    }

    /// 2) VPN 虚拟网卡。PacketTunnel 开着时一定有 utunN,getifaddrs 一眼可见。
    private static func reportInterfaces() {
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
        DiagLog.add("[Check] interfaces: vpn-like=\(vpnLike.joined(separator: ",")) (有 utun = VPN 开启)")
    }

    /// 3) DNS。/etc/resolv.conf 多数 iOS 版本可读,能看出隧道 DNS 是不是"异常/外国"的解析器。
    private static func reportDNS() {
        let text = (try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8)) ?? ""
        let servers = text
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("nameserver") }
        if servers.isEmpty {
            DiagLog.add("[Check] dns: /etc/resolv.conf unreadable/empty")
        } else {
            DiagLog.add("[Check] dns: \(servers.joined(separator: "; "))")
        }
    }
}

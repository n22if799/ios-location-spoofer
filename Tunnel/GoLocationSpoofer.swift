import Darwin
import Foundation
import os.log

class GoLocationSpoofer {
    private var proxyHandle: UInt?

    private let caCertKey = "LOCATIONSPOOFER_CA_Certificate"
    private let caKeyKey = "LOCATIONSPOOFER_CA_PrivateKey"

    init() {
        self.proxyHandle = nil
        golocationspoofer_init()
    }

    func hello() {
        golocationspoofer_hello()
    }

    func version() -> String {
        let cString = golocationspoofer_version()
        guard let cString = cString else {
            return "unknown"
        }

        let version = String(cString: cString)
        free(cString)

        return version
    }

    private func getStoredCertificates() -> (cert: String, key: String)? {
        let userDefaults = UserDefaults(suiteName: "group.dev.duti.location-spoofer")!

        guard let cert = userDefaults.string(forKey: caCertKey),
            let key = userDefaults.string(forKey: caKeyKey)
        else {
            return nil
        }

        return (cert: cert, key: key)
    }

    private func storeCertificates(cert: String, key: String) {
        let userDefaults = UserDefaults(suiteName: "group.dev.duti.location-spoofer")!
        userDefaults.set(cert, forKey: caCertKey)
        userDefaults.set(key, forKey: caKeyKey)
        userDefaults.synchronize()
    }

    private func generateAndStoreCertificates() -> (cert: String, key: String)? {
        let result = golocationspoofer_generateca()
        guard let certPtr = result.r0, let keyPtr = result.r1 else {
            return nil
        }

        let cert = String(cString: certPtr)
        let key = String(cString: keyPtr)

        free(certPtr)
        free(keyPtr)

        storeCertificates(cert: cert, key: key)

        return (cert: cert, key: key)
    }

    func getCACertificate() -> String? {
        if let stored = getStoredCertificates() {
            return stored.cert
        }

        if let generated = generateAndStoreCertificates() {
            return generated.cert
        }

        return nil
    }

    /// 启动 Go 代理。upstream 为沙特上游 HTTP 代理(host:port 或 http://user:pass@host:port),
    /// 由 Go 侧 setupUpstream 直接注入 goproxy(带 Basic 认证)——不能用环境变量,
    /// 因为 Go 的 os.Getenv 在 iOS 上只读进程启动时的环境快照。空字符串 = 直连。
    /// movementMode: 0 = 固定坐标, 1 = 温和漂移(±30m), 2 = 步行速度(绕圈), 3 = 路线 A→B。
    func startProxy(lat: Double?, lon: Double?, upstream: String?, movementMode: Int) -> Bool {
        let certificates: (cert: String, key: String)

        if let stored = getStoredCertificates() {
            certificates = stored
        } else if let generated = generateAndStoreCertificates() {
            certificates = generated
        } else {
            return false
        }

        let trimmedUpstream = (upstream ?? "").trimmingCharacters(in: .whitespaces)
        let mode = max(0, min(3, movementMode))

        let handle = certificates.cert.withCString { certPtr in
            certificates.key.withCString { keyPtr in
                trimmedUpstream.withCString { upstreamPtr in
                    golocationspoofer_startproxy(
                        UnsafeMutablePointer<CChar>(mutating: certPtr),
                        UnsafeMutablePointer<CChar>(mutating: keyPtr),
                        lat ?? 0.0,
                        lon ?? 0.0,
                        (lat != nil && lon != nil) ? 1 : 0,
                        UnsafeMutablePointer<CChar>(mutating: upstreamPtr),
                        C.int(mode)
                    )
                }
            }
        }

        if handle != 0 {
            self.proxyHandle = UInt(handle)
            os_log("Proxy handle: %u", log: OSLog.default, type: .info, handle)
            return true
        } else {
            return false
        }
    }

    /// تسليح مسار A→B في مكتبة Go (يُستدعى بعد startProxy عندما movementMode == 3).
    /// Go يسجل وقت التسليح نفسه ويحرك الموقع على الخط بين A وB بسرعة speedMps (ذاهبًا وعائدًا).
    func setRoute(aLat: Double, aLon: Double, bLat: Double, bLon: Double, speedMps: Double) -> Bool {
        guard proxyHandle != nil else { return false }
        let result = golocationspoofer_setroute(
            C.double(aLat), C.double(aLon),
            C.double(bLat), C.double(bLon),
            C.double(speedMps)
        )
        return result == 0
    }

    func stopProxy() -> Bool {
        guard let handle = self.proxyHandle else {
            return true
        }

        let result = golocationspoofer_stopproxy(UInt(handle))
        self.proxyHandle = nil

        return result == 0
    }

    func isRunning() -> Bool {
        return proxyHandle != nil
    }

    /// 读 Go 进程当前持有的坐标(从 spoofLat/spoofLon/spoofingEnabled 全局)。
    /// 用于 App 在弹"重启定位服务"教学前确认 Go 已加载新坐标,根治 UserDefaults 跨进程同步竞态。
    func getCurrentCoords() -> (lat: Double, lon: Double, enabled: Bool)? {
        guard proxyHandle != nil else { return nil }
        let result = golocationspoofer_getcoords()
        return (lat: Double(result.r0), lon: Double(result.r1), enabled: result.r2 != 0)
    }

    /// 拉取并清空 Go 端环形日志缓冲(handleLocationRequest 的逐次追踪)。
    /// 返回最近 maxLogEntries 条 logEvent 拼接的字符串;无日志/未启动返回 nil。
    func drainGoLogs() -> String? {
        guard proxyHandle != nil else { return nil }
        guard let cString = golocationspoofer_drainlogs() else { return nil }
        let logs = String(cString: cString)
        free(cString)
        return logs.isEmpty ? nil : logs
    }

}

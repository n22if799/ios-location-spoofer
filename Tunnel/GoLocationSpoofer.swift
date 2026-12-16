//
//  GoLocationSpoofer.swift
//  location-spoofer-tunnel
//
//  Swift wrapper for Go location spoofing library
//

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

    /// 设置上游 HTTP 代理(沙特境内),让服务端看到的来源 IP 变成沙特;传 nil/空 表示直连。
    /// 用 goproxy 自带的 dialerFromEnv(读 HTTPS_PROXY)和 http.ProxyFromEnvironment(读 HTTP(S)_PROXY),
    /// 走进程环境变量,不改 Go 代码。必须在 startProxy 之前调用。
    @discardableResult
    func setUpstreamProxy(_ address: String?) -> Bool {
        let trimmed = (address ?? "").trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            unsetenv("HTTP_PROXY")
            unsetenv("http_proxy")
            unsetenv("HTTPS_PROXY")
            unsetenv("https_proxy")
            os_log("Upstream proxy cleared (direct)", log: OSLog.default, type: .info)
            return true
        }
        var value = trimmed
        let lower = value.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            value = "http://" + value
        }
        guard URL(string: value)?.host != nil else {
            os_log("Upstream proxy rejected (invalid format)", log: OSLog.default, type: .error)
            return false
        }
        setenv("HTTP_PROXY", value, 1)
        setenv("http_proxy", value, 1)
        setenv("HTTPS_PROXY", value, 1)
        setenv("https_proxy", value, 1)
        os_log("Upstream proxy set via environment", log: OSLog.default, type: .info)
        return true
    }

    func startProxy(lat: Double?, lon: Double?) -> Bool {
        let certificates: (cert: String, key: String)

        if let stored = getStoredCertificates() {
            certificates = stored
        } else if let generated = generateAndStoreCertificates() {
            certificates = generated
        } else {
            return false
        }

        let handle = certificates.cert.withCString { certPtr in
            certificates.key.withCString { keyPtr in
                golocationspoofer_startproxy(
                    UnsafeMutablePointer<CChar>(mutating: certPtr),
                    UnsafeMutablePointer<CChar>(mutating: keyPtr),
                    lat ?? 0.0,
                    lon ?? 0.0,
                    (lat != nil && lon != nil) ? 1 : 0
                )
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

    func stopProxy() -> Bool {
        guard let handle = proxyHandle else {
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

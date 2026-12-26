//
//  LocationConfiguration.swift
//  location-spoofer
//
//  Shared configuration for location spoofing functionality
//

import Foundation
import os.log

struct Coordinates {
    let latitude: Double
    let longitude: Double
}

/// 本地代理的作用范围。
/// - appleOnly: 只让 Apple 定位域名走本地代理,其他 App(包括 آمـر)的流量走物理网络,
///   系统里不会出现"代理已开启";同时不设隧道路由和隧道 DNS。
/// - all: 旧行为,全设备 HTTP(S) 走本地代理;只有这个模式能配合"沙特上游代理"改掉服务端看到的出口 IP。
enum ProxyScope: String {
    case appleOnly = "apple_only"
    case all = "all"
}

class LocationConfiguration: ObservableObject {
    static let shared = LocationConfiguration()
    
    private let userDefaults: UserDefaults
    private let suiteName = "group.dev.duti.location-spoofer"
    
    private enum Keys {
        static let latitude = "spoofed_latitude"
        static let longitude = "spoofed_longitude"
        static let proxyScope = "proxy_scope"
        static let upstreamProxy = "proxy_upstream"
        static let savedUpstreams = "proxy_upstream_saved"
        static let movementMode = "movement_mode"
        static let routeBLat = "route_b_lat"
        static let routeBLon = "route_b_lon"
        static let routeSpeedKmh = "route_speed_kmh"
    }
    
    private init() {
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Failed to create UserDefaults with suite name: \(suiteName)")
        }
        self.userDefaults = defaults
        userDefaults.synchronize()
    }
    
    var currentCoordinates: Coordinates? {
        let lat = userDefaults.double(forKey: Keys.latitude)
        let lon = userDefaults.double(forKey: Keys.longitude)
        
        guard userDefaults.object(forKey: Keys.latitude) != nil,
              userDefaults.object(forKey: Keys.longitude) != nil else {
            return nil
        }
        
        return Coordinates(latitude: lat, longitude: lon)
    }
    
    func setCoordinates(latitude: Double, longitude: Double) {
        userDefaults.set(latitude, forKey: Keys.latitude)
        userDefaults.set(longitude, forKey: Keys.longitude)
        userDefaults.synchronize()

        os_log("Coordinates updated: %.6f, %.6f", log: OSLog.default, type: .info, latitude, longitude)
    }

    func clearCoordinates() {
        userDefaults.removeObject(forKey: Keys.latitude)
        userDefaults.removeObject(forKey: Keys.longitude)
        userDefaults.synchronize()

        os_log("Coordinates cleared - transparent mode", log: OSLog.default, type: .info)
    }
    
    func synchronize() {
        userDefaults.synchronize()
    }

    /// 代理作用范围,默认 appleOnly(隐身)。
    var proxyScope: ProxyScope {
        get {
            let raw = userDefaults.string(forKey: Keys.proxyScope) ?? ""
            return ProxyScope(rawValue: raw) ?? .appleOnly
        }
        set {
            userDefaults.set(newValue.rawValue, forKey: Keys.proxyScope)
            userDefaults.synchronize()
        }
    }

    /// 上游 HTTP 代理(沙特),格式 host:port 或 http://user:pass@host:port;空字符串 = 直连。
    var upstreamProxy: String {
        get { userDefaults.string(forKey: Keys.upstreamProxy) ?? "" }
        set {
            userDefaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Keys.upstreamProxy)
            userDefaults.synchronize()
        }
    }

    /// 已保存的上游代理列表(最近添加在前)。
    var savedUpstreamProxies: [String] {
        get { userDefaults.stringArray(forKey: Keys.savedUpstreams) ?? [] }
        set {
            userDefaults.set(newValue, forKey: Keys.savedUpstreams)
            userDefaults.synchronize()
        }
    }

    func addSavedUpstreamProxy(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var list = savedUpstreamProxies
        list.removeAll { $0 == trimmed }
        list.insert(trimmed, at: 0)
        savedUpstreamProxies = list
    }

    func removeSavedUpstreamProxy(_ value: String) {
        savedUpstreamProxies = savedUpstreamProxies.filter { $0 != value }
    }

    /// محاكاة الحركة: 0 = ثابت, 1 = انحراف لطيف (±30م), 2 = مشي بسرعة واقعية, 3 = مسار A→B.
    /// يُقرأ في Tunnel عند بدء startProxy ويُمرر لمكتبة Go.
    var movementMode: Int {
        get {
            let v = userDefaults.integer(forKey: Keys.movementMode)
            return (0...3).contains(v) ? v : 0
        }
        set {
            let clamped = max(0, min(3, newValue))
            userDefaults.set(clamped, forKey: Keys.movementMode)
            userDefaults.synchronize()

            os_log("Movement mode updated: %d", log: OSLog.default, type: .info, clamped)
        }
    }

    /// نقطة B للمسار (خط عرض/طول)؛ 0 = غير محددة.
    var routeBLat: Double {
        get { userDefaults.double(forKey: Keys.routeBLat) }
        set { userDefaults.set(newValue, forKey: Keys.routeBLat); userDefaults.synchronize() }
    }

    var routeBLon: Double {
        get { userDefaults.double(forKey: Keys.routeBLon) }
        set { userDefaults.set(newValue, forKey: Keys.routeBLon); userDefaults.synchronize() }
    }

    /// سرعة المسار كم/ساعة، الافتراضي 40.
    var routeSpeedKmh: Double {
        get {
            let v = userDefaults.double(forKey: Keys.routeSpeedKmh)
            return v > 0 ? v : 40.0
        }
        set { userDefaults.set(max(1, newValue), forKey: Keys.routeSpeedKmh); userDefaults.synchronize() }
    }

    /// يحفظ إعدادات المسار دفعة واحدة.
    func setRoute(bLat: Double, bLon: Double, speedKmh: Double) {
        routeBLat = bLat
        routeBLon = bLon
        routeSpeedKmh = speedKmh
    }
}

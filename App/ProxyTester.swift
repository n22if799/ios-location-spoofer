import Foundation
import CFNetwork
import os.log

/// 上游代理测试:候选代理经由本地上游中继(UpstreamRelay)走一遍 HTTPS 到 ipapi.co,
/// 确认能连通,并看出口国家是不是沙特。Settings 的 "Test & Save" 用它。
enum ProxyTester {

    struct Result {
        let ok: Bool
        let countryCode: String
        let country: String
        let city: String
        let ip: String
        let message: String
    }

    static func test(upstream: String, completion: @escaping (Result) -> Void) {
        let trimmed = upstream.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            completion(Result(ok: false, countryCode: "", country: "", city: "", ip: "", message: "empty proxy"))
            return
        }
        guard UpstreamRelay.shared.start(upstream: trimmed) else {
            completion(Result(ok: false, countryCode: "", country: "", city: "", ip: "", message: "invalid format"))
            return
        }
        guard let url = URL(string: "https://ipapi.co/json/") else {
            UpstreamRelay.shared.stop()
            completion(Result(ok: false, countryCode: "", country: "", city: "", ip: "", message: "bad url"))
            return
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        config.connectionProxyDictionary = [
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": Int(UpstreamRelay.shared.listenPort),
        ]
        let session = URLSession(configuration: config)
        session.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                UpstreamRelay.shared.stop()
                if let error = error {
                    completion(Result(ok: false, countryCode: "", country: "", city: "", ip: "", message: error.localizedDescription))
                    return
                }
                guard let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    completion(Result(ok: false, countryCode: "", country: "", city: "", ip: "", message: "unexpected response"))
                    return
                }
                let code = (json["country_code"] as? String) ?? "?"
                let country = (json["country_name"] as? String) ?? "?"
                let city = (json["city"] as? String) ?? "?"
                let ip = (json["ip"] as? String) ?? "?"
                let ok = code == "SA"
                completion(Result(
                    ok: ok,
                    countryCode: code,
                    country: country,
                    city: city,
                    ip: ip,
                    message: ok ? "Saudi exit confirmed" : "exit country is \(country) (\(code))"
                ))
            }
        }.resume()
    }
}

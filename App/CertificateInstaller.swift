import Foundation
import UIKit

enum CertificateInstaller {

    /// 证书下载走本机直连:http://127.0.0.1:8888/cert 由隧道进程里的 Go 代理直接返回证书,
    /// 不依赖 VPN 的域名拦截(mitm.it/rendoor.cert 需要系统代理设置生效,部分 iOS 版本上不可靠)。
    /// 前提:VPN 已连接(Go 代理跑在隧道进程里)。
    private static let certURL = "http://127.0.0.1:8888/cert"

    /// 唤起 Safari 打开本机证书下载页(直连 Go 代理,无需拦截)
    /// 返回 true 表示成功唤起 Safari
    static func installCertificate(completion: @escaping (Bool, String?) -> Void) {
        guard let url = URL(string: certURL) else {
            completion(false, "Failed to construct URL")
            return
        }

        DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { success in
                if success {
                    completion(true, nil)
                } else {
                    completion(false, "Unable to open Safari. Please make sure the VPN is connected and try again.")
                }
            }
        }
    }
}

import Foundation
import Network
import os.log

/// 本地上游中继:goproxy 的 HTTPS_PROXY 拨号器(NewConnectDialToProxy)不会发 Proxy-Authorization,
/// 而很多沙特 HTTP 代理需要 Basic 认证。本类监听本地端口,收到 CONNECT 后带上 Basic 认证
/// 转发给真正的沙特上游代理,再把双向字节原样转运。只处理 CONNECT(HTTPS)。
/// (Tunnel 进程已改为把上游直接注入 goproxy,不再用本类;App 内的 ProxyTester 用它测候选代理。)
final class UpstreamRelay {

    /// 共享实例(端口 8890)—— Tunnel 进程用它;App 进程测试请用独立端口实例,避免端口冲突。
    static let shared = UpstreamRelay()

    let listenPort: UInt16

    private let queue: DispatchQueue
    private var listener: NWListener?
    private var upstreamHost = ""
    private var upstreamPort: UInt16 = 80
    private var proxyAuthHeader: String?

    /// port: 本地监听端口。App 内测试用 8891,避免与 Tunnel 进程的 8890 冲突。
    init(listenPort: UInt16 = 8890) {
        self.listenPort = listenPort
        self.queue = DispatchQueue(label: "dev.duti.upstream-relay.\(listenPort)")
    }

    /// 配置并启动中继。upstream 格式:host:port 或 http://user:pass@host:port。返回是否成功。
    @discardableResult
    func start(upstream: String) -> Bool {
        guard let parsed = Self.parse(upstream) else {
            os_log("Relay: invalid upstream", log: OSLog.default, type: .error)
            return false
        }
        upstreamHost = parsed.host
        upstreamPort = parsed.port
        proxyAuthHeader = parsed.auth
        if listener != nil { return true }

        guard let port = NWEndpoint.Port(rawValue: listenPort) else {
            return false
        }
        do {
            let newListener = try NWListener(using: .tcp, on: port)
            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            newListener.start(queue: queue)
            listener = newListener
            if parsed.auth == nil {
                os_log("Relay: listening (no auth)", log: OSLog.default, type: .info)
            } else {
                os_log("Relay: listening (basic auth)", log: OSLog.default, type: .info)
            }
            return true
        } catch {
            os_log("Relay: listen failed", log: OSLog.default, type: .error)
            return false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - 解析 upstream

    private static func parse(_ upstream: String) -> (host: String, port: UInt16, auth: String?)? {
        var s = upstream.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            s = "http://" + s
        }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
        let port = UInt16(url.port ?? (url.scheme == "https" ? 443 : 80))
        var auth: String?
        if let user = url.user, !user.isEmpty {
            let pass = url.password ?? ""
            let token = Data("\(user):\(pass)".utf8).base64EncodedString()
            auth = "Basic \(token)"
        }
        return (host: host, port: port, auth: auth)
    }

    // MARK: - 连接处理

    private func accept(_ client: NWConnection) {
        client.start(queue: queue)
        receiveHead(from: client, buffer: Data()) { [weak self] head, leftover in
            guard let self = self else {
                client.cancel()
                return
            }
            guard let head = head,
                  let text = String(data: head, encoding: .utf8) else {
                client.cancel()
                return
            }
            let firstLine = text.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2, parts[0].uppercased() == "CONNECT" else {
                let response = "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\n\r\n"
                client.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    client.cancel()
                })
                return
            }
            let target = String(parts[1])
            self.openUpstream(target: target, client: client, clientLeftover: leftover ?? Data())
        }
    }

    /// 读到 \r\n\r\n 为止,返回不含结束符的头,以及头后已到的字节。
    private func receiveHead(from connection: NWConnection,
                             buffer: Data,
                             completion: @escaping (Data?, Data?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            var buf = buffer
            if let data = data { buf.append(data) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = buf.subdata(in: 0..<range.lowerBound)
                let leftover = buf.subdata(in: range.upperBound..<buf.count)
                completion(head, leftover)
                return
            }
            if error != nil || isComplete || buf.count > 65536 {
                completion(nil, nil)
                return
            }
            self?.receiveHead(from: connection, buffer: buf, completion: completion)
        }
    }

    private func openUpstream(target: String, client: NWConnection, clientLeftover: Data) {
        guard let port = NWEndpoint.Port(rawValue: upstreamPort), !upstreamHost.isEmpty else {
            client.cancel()
            return
        }
        let upstream = NWConnection(host: NWEndpoint.Host(upstreamHost), port: port, using: .tcp)
        upstream.start(queue: queue)

        var request = "CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\nProxy-Connection: keep-alive\r\n"
        if let auth = proxyAuthHeader {
            request += "Proxy-Authorization: \(auth)\r\n"
        }
        request += "\r\n"

        upstream.send(content: Data(request.utf8), completion: .contentProcessed { [weak self] error in
            if error != nil {
                client.cancel()
                upstream.cancel()
                return
            }
            self?.receiveHead(from: upstream, buffer: Data()) { upstreamHead, upstreamLeftover in
                guard let upstreamHead = upstreamHead else {
                    client.cancel()
                    upstream.cancel()
                    return
                }
                var response = upstreamHead
                response.append(Data("\r\n\r\n".utf8))
                if let extra = upstreamLeftover, !extra.isEmpty {
                    response.append(extra)
                }
                client.send(content: response, completion: .contentProcessed { sendError in
                    if sendError != nil {
                        client.cancel()
                        upstream.cancel()
                        return
                    }
                    self?.pump(from: client, to: upstream, initial: clientLeftover)
                    self?.pump(from: upstream, to: client, initial: Data())
                })
            }
        })
    }

    /// 双向泵:把 source 收到的字节原样发给 destination,直到任一端结束。
    private func pump(from source: NWConnection, to destination: NWConnection, initial: Data) {
        if !initial.isEmpty {
            destination.send(content: initial, completion: .contentProcessed { error in
                if error != nil {
                    source.cancel()
                    destination.cancel()
                }
            })
        }
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            if let data = data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { sendError in
                    if sendError != nil {
                        source.cancel()
                        destination.cancel()
                        return
                    }
                    self?.pump(from: source, to: destination, initial: Data())
                })
                return
            }
            if error != nil || isComplete {
                destination.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { _ in
                    source.cancel()
                    destination.cancel()
                })
                return
            }
            self?.pump(from: source, to: destination, initial: Data())
        }
    }
}

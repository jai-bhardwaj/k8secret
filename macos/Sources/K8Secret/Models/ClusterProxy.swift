import Foundation
import Network
import Security

/// `proxy-url` of a cluster: the HTTP proxy every connection to it goes through.
///
/// The app asks the proxy for a tunnel (CONNECT) and speaks TLS with the cluster
/// inside it. The proxy learns the cluster's address and, if the kubeconfig has
/// them, the proxy's own name and password. It never sees the login.
struct ClusterProxy: Equatable, Sendable {
    let host: String
    let port: UInt16
    /// The connection to the proxy itself is encrypted (`https://`).
    let encrypted: Bool
    let username: String?
    let password: String?

    /// For people to read. Never the name or password.
    var label: String {
        "\(encrypted ? "https" : "http")://\(host.contains(":") ? "[\(host)]" : host):\(port)"
    }

    /// Reads the setting, or says what is wrong with it. The text itself is not
    /// repeated in an error, as it can hold a password.
    init(_ raw: String, cluster: String) throws {
        let start = "Cluster \"\(cluster)\" sets proxy-url"
        let end = " \(AppConstants.appName) did not connect."
        let broken = K8sError.networkError("\(start), but its value is not a full address such as "
                                           + "http://proxy.example.com:3128.\(end)")
        // The scheme is read by hand, so an address that is broken further on
        // still gets the right reason.
        guard let mark = raw.range(of: "://") else { throw broken }
        let scheme = raw[..<mark.lowerBound].lowercased()
        guard !scheme.isEmpty, scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) })
        else { throw broken }
        guard scheme == "http" || scheme == "https" else {
            throw K8sError.networkError("\(start) to a proxy of the kind \"\(scheme)\". \(AppConstants.appName) works "
                                        + "with http and https proxies only.\(end)")
        }
        guard let parts = URLComponents(string: raw, encodingInvalidCharacters: false),
              let host = parts.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), !host.isEmpty,
              let port = UInt16(exactly: parts.port ?? (scheme == "https" ? 443 : 80)), port > 0
        else { throw broken }
        self.host = host
        self.port = port
        encrypted = scheme == "https"
        username = parts.user
        password = parts.password
    }

    // MARK: - Which clusters can be reached through it

    /// macOS sends some requests past a proxy that is set for them, without a
    /// word: everything to this Mac, by any of its addresses, or to a link-local
    /// address, and plain http (seen on macOS 14.5). For those the proxy would be ignored and the
    /// connection made directly, so they are refused.
    static func canCarry(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return false }
        return !staysOffTheProxy(host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")))
    }

    private static func staysOffTheProxy(_ host: String) -> Bool {
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        if name == "localhost" || name.hasSuffix(".localhost") { return true }

        // Read the way the system reads it: 127.1 and 2130706433 are 127.0.0.1.
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &found) == 0, let address = found?.pointee.ai_addr else { return false }
        defer { freeaddrinfo(found) }

        let bytes = Self.bytes(of: address)
        return special(bytes) || ownAddresses().contains(bytes)
    }

    /// Loopback, link-local and "no address".
    private static func special(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 4 { return bytes[0] == 127 || bytes[0] == 0 || (bytes[0] == 169 && bytes[1] == 254) }
        guard bytes.count == 16 else { return true }
        return bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80 || bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] <= 1
    }

    /// The addresses this Mac has now, on every network it is in.
    private static func ownAddresses() -> Set<[UInt8]> {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        return Set(sequence(first: first, next: { $0?.pointee.ifa_next }).prefix { $0 != nil }.compactMap {
            $0?.pointee.ifa_addr.map(bytes)
        }.filter { !$0.isEmpty })
    }

    private static func bytes(of address: UnsafeMutablePointer<sockaddr>) -> [UInt8] {
        switch Int32(address.pointee.sa_family) {
        case AF_INET:
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) }
            }
        case AF_INET6:
            let bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
            }
            // IPv4 written as IPv6, ::ffff:127.0.0.1, is the IPv4 address.
            let isV4 = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
            return isV4 ? Array(bytes[12...]) : bytes
        default: return []
        }
    }

    static func refusal(cluster: String, server: String) -> K8sError {
        let address = URL(string: server).flatMap { url in url.host.map { "\(url.scheme ?? "")://\($0)" } }
        return .networkError("Cluster \"\(cluster)\" sets proxy-url, but macOS does not use a proxy for "
                             + "\(address ?? "this address"): it would connect directly. "
                             + "\(AppConstants.appName) did not connect. Remove proxy-url from this cluster, or give "
                             + "the cluster an https:// address that is not on this Mac.")
    }

    // MARK: - Use

    /// The proxy for a URLSession.
    ///
    /// `allowFailover` stays off, which is Apple's default and is said here
    /// because it matters: with it, a dead proxy means a direct connection.
    ///
    /// Do not set `connectionProxyDictionary` next to this, not even to an empty
    /// one: that switches this proxy off, and the connection is made directly.
    func configuration(caData: Data?, refuse: @escaping @Sendable (String) -> Void) -> ProxyConfiguration {
        var proxy = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: tls(caData: caData, refuse: refuse))
        proxy.allowFailover = false
        if let username { proxy.applyCredential(username: username, password: password ?? "") }
        return proxy
    }

    private var endpoint: NWEndpoint { .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!) }

    /// TLS with the proxy itself. Its certificate must be valid for its own name
    /// and come from an authority this Mac trusts, or from the cluster's own,
    /// which is the one kubectl accepts here. `insecure-skip-tls-verify` is about
    /// the cluster and changes nothing here. No client certificate is offered.
    private func tls(caData: Data?, refuse: @escaping @Sendable (String) -> Void) -> NWProtocolTLS.Options? {
        guard encrypted else { return nil }
        let options = NWProtocolTLS.Options()
        let anchors = caData.map(K8sTLSDelegate.certificates) ?? []
        sec_protocol_options_set_verify_block(options.securityProtocolOptions, { [host, label] _, peer, done in
            let trust = sec_trust_copy_ref(peer).takeRetainedValue()
            SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString))
            if !anchors.isEmpty {
                SecTrustSetAnchorCertificates(trust, anchors as CFArray)
                SecTrustSetAnchorCertificatesOnly(trust, false)
            }
            var problem: CFError?
            let valid = SecTrustEvaluateWithError(trust, &problem)
            if !valid {
                refuse("the certificate of the proxy \(label) (proxy-url in your kubeconfig) did not verify — "
                       + ((problem.flatMap { CFErrorCopyDescription($0) as String? }) ?? "no reason given"))
            }
            done(valid)
        }, .global())
        return options
    }

    /// Ask the proxy once for a tunnel to the cluster, and close it again.
    ///
    /// URLSession hides a proxy's answer: a refusal reads as "the network
    /// connection was lost", and a proxy that wants a password makes it wait
    /// until the time limit. Here the answer is read and named. Only the
    /// cluster's address and the proxy's own login are sent.
    func check(server: URL, caData: Data?, timeout: TimeInterval = 20) async throws {
        guard let host = server.host(percentEncoded: false) else { return }
        let target = (host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host) + ":\(server.port ?? 443)"
        let login = username.map {
            "Proxy-Authorization: Basic " + Data("\($0):\(password ?? "")".utf8).base64EncodedString() + "\r\n"
        }
        let request = "CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\(login ?? "")\r\n"
        let answer = OneAnswer()
        let parameters = NWParameters(tls: tls(caData: caData) { answer.give(.failure("\(AppConstants.appName) closed the connection: \($0).")) })
        // To the proxy itself, not by way of one in System Settings.
        parameters.preferNoProxies = true
        let connection = NWConnection(to: endpoint, using: parameters)
        defer { connection.cancel() }

        let unreachable = "The proxy \(label) (proxy-url in your kubeconfig) could not be reached"
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
                Self.readStatus(connection, Data()) { status in
                    answer.give(status.map { .status($0) } ?? .failure("The proxy \(label) (proxy-url in your kubeconfig) "
                        + "gave no usable answer. Check that it is an HTTP proxy."))
                }
            case .waiting(let error), .failed(let error):
                answer.give(.failure("\(unreachable): \(error.localizedDescription)"))
            default: break
            }
        }
        connection.start(queue: .global())
        let limit = Task {
            try await Task.sleep(for: .seconds(timeout))
            answer.give(.failure("The proxy \(label) (proxy-url in your kubeconfig) did not answer in time."))
        }
        defer { limit.cancel() }

        switch await answer.wait() {
        case .status(200...299): return
        case .status(407):
            throw K8sError.networkError("The proxy \(label) (proxy-url in your kubeconfig) "
                + (username == nil ? "asks for a name and password, and proxy-url has none."
                                   : "did not accept the name and password in proxy-url."))
        case .status(let code):
            throw K8sError.networkError("The proxy \(label) (proxy-url in your kubeconfig) refused to connect to \(target) "
                                        + "(HTTP \(code)).")
        case .failure(let message): throw K8sError.networkError(message)
        }
    }

    private static func readStatus(_ connection: NWConnection, _ read: Data, _ done: @escaping @Sendable (Int?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, finished, error in
            let read = read + (data ?? Data())
            if let end = read.range(of: Data("\r\n".utf8)) {
                let words = String(decoding: read[..<end.lowerBound], as: UTF8.self).split(separator: " ")
                return done(words.count > 1 && words[0].hasPrefix("HTTP/1.") ? Int(words[1]) : nil)
            }
            guard error == nil, !finished, read.count < 8192 else { return done(nil) }
            readStatus(connection, read, done)
        }
    }

    /// The first answer counts; the rest are ignored.
    private final class OneAnswer: @unchecked Sendable {
        enum Answer { case status(Int), failure(String) }
        private let lock = NSLock()
        private var answer: Answer?
        private var waiting: CheckedContinuation<Answer, Never>?

        func give(_ new: Answer) {
            lock.lock()
            guard answer == nil else { return lock.unlock() }
            answer = new
            let waiting = waiting
            self.waiting = nil
            lock.unlock()
            waiting?.resume(returning: new)
        }

        func wait() async -> Answer {
            await withCheckedContinuation { continuation in
                lock.lock()
                if let answer { lock.unlock(); return continuation.resume(returning: answer) }
                waiting = continuation
                lock.unlock()
            }
        }
    }
}

extension Result where Failure == Error {
    init(_ work: () async throws -> Success) async {
        do { self = .success(try await work()) } catch { self = .failure(error) }
    }
}

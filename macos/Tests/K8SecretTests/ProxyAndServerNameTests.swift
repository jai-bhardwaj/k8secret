import dnssd
import XCTest
@testable import K8Secret

/// `tls-server-name` and `proxy-url`, against real TLS servers and proxies on
/// 127.0.0.1 (scripts/test-servers/servers.py). They write down what they receive,
/// so a test can say what a proxy saw and whether a cluster was reached at all.
///
/// macOS never uses a proxy for `localhost`. The clusters here therefore have
/// names that only this Mac knows, for as long as the test runs, and that lead to
/// 127.0.0.1. A direct connection to them works, which is the point: a test for
/// "never directly" proves nothing where going directly is impossible.
final class ProxyAndServerNameTests: XCTestCase {
    private static let token = "lab-token-0123456789"
    private static let direct = "lanternhex-lab-\(getpid()).local"
    private static var names: LocalNames?
    private static var certificates: URL!
    private var folder: URL!
    private var servers: [Server] = []
    private let kubeconfigBefore = ProcessInfo.processInfo.environment["KUBECONFIG"]

    override class func setUp() {
        super.setUp()
        names = LocalNames([direct])
        certificates = try? makeCertificates()
    }

    override class func tearDown() {
        names = nil
        if let certificates { try? FileManager.default.removeItem(at: certificates) }
        super.tearDown()
    }

    override func setUpWithError() throws {
        try XCTSkipIf(Self.certificates == nil, "needs /usr/bin/openssl")
        try XCTSkipIf(Self.names == nil, "could not make a local name")
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("proxy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        servers.forEach { $0.stop() }
        if let kubeconfigBefore { setenv("KUBECONFIG", kubeconfigBefore, 1) } else { unsetenv("KUBECONFIG") }
        if let folder { try FileManager.default.removeItem(at: folder) }
    }

    // MARK: - tls-server-name

    func testTheCertificateIsCheckedAgainstTheNameInTheKubeconfig() async throws {
        let cluster = try start("cluster", file("internal.pem"))
        for address in ["127.0.0.1", "localhost", Self.direct] {
            try useClusters([.init(server: "https://\(address):\(cluster.port)", serverName: "kubernetes.internal")])
            let client = K8sClient()
            _ = try await client.connect()
            let names = try await client.listNamespaces().map(\.name)
            XCTAssertEqual(names, ["default"])
        }
        XCTAssertTrue(cluster.requests.allSatisfy { $0.authorization == "Bearer \(Self.token)" })
    }

    func testAWrongNameIsRefusedBeforeAnythingIsSent() async throws {
        let cluster = try start("cluster", file("internal.pem"))
        for wrong in ["wrong.internal", "internal", "internal.kubernetes.internal", nil] {
            try useClusters([.init(server: "https://127.0.0.1:\(cluster.port)", serverName: wrong)])
            let message = await refusal()
            XCTAssertTrue(message.contains("did not verify against this cluster's certificate-authority-data"), message)
            if let wrong {
                XCTAssertTrue(message.contains("tls-server-name"), message)
                XCTAssertTrue(message.contains("\"\(wrong)\""), message)
            }
        }
        XCTAssertGreaterThan(cluster.connections, 0)
        XCTAssertEqual(cluster.requests.count, 0, "no request and no token may go out")
    }

    /// The name takes the place of the address. It takes the place of nothing else.
    func testTheRightNameDoesNotExcuseABadCertificate() async throws {
        for (what, certificate, authority) in [("another authority", "internal.pem", "other-ca.crt"),
                                               ("expired", "expired.pem", "cluster-ca.crt"),
                                               ("no authority given", "internal.pem", nil)] {
            let cluster = try start("cluster", file(certificate))
            try useClusters([.init(server: "https://127.0.0.1:\(cluster.port)", authority: authority,
                                   serverName: "kubernetes.internal")])
            let message = await refusal()
            XCTAssertTrue(message.contains("did not verify"), "\(what): \(message)")
            XCTAssertEqual(cluster.requests.count, 0, what)
        }
    }

    /// What we tell people about servers that choose a certificate by name.
    func testMacOSSendsTheAddressAndNotTheNameInTheHandshake() async throws {
        let cluster = try start("cluster", file("internal.pem"))
        try useClusters([.init(server: "https://localhost:\(cluster.port)", serverName: "kubernetes.internal")])
        _ = try await K8sClient().connect()
        XCTAssertEqual(Set(cluster.events.compactMap { $0["sni"] as? String }), ["localhost"],
                       "if this changes, the README and the error text can promise more")
    }

    // MARK: - proxy-url

    func testEveryConnectionGoesThroughTheProxyAndTheProxySeesNoLogin() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let proxy = try start("proxy")
        try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
        let client = K8sClient()
        _ = try await client.connect()
        _ = try await client.listNamespaces()
        _ = try? await client.watchPods(namespace: "default", resourceVersion: "1") { _ in }
        let lines = Lines()
        try await client.streamPodLogs(namespace: "default", name: "p", container: nil) { lines.add($0) }
        await client.traceHandshake()

        XCTAssertEqual(lines.all, ["line one", "line two"])
        let paths = cluster.requests.map(\.path)
        for wanted in ["/namespaces?", "watch=true", "follow=true", "/version"] {
            XCTAssertTrue(paths.contains { $0.contains(wanted) }, "\(wanted) is missing in \(paths)")
        }
        XCTAssertTrue(cluster.requests.contains { $0.authorization == "Bearer \(Self.token)" })

        XCTAssertEqual(Set(proxy.lines), ["CONNECT \(Self.direct):\(cluster.port) HTTP/1.1"])
        XCTAssertEqual(cluster.connections, proxy.lines.count, "a connection reached the cluster without the proxy")
        XCTAssertTrue(cluster.events.allSatisfy { $0["proxyauth"] == nil || $0["proxyauth"] is NSNull })
        cluster.stop() // ends every tunnel, and the proxy writes down what it saw
        try await sawNoLogin(proxy)
    }

    func testADeadProxyNeverLeadsToADirectConnection() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let server = "https://\(Self.direct):\(cluster.port)"

        try useClusters([.init(server: server)])
        _ = try await K8sClient().connect()
        XCTAssertGreaterThan(cluster.requests.count, 0, "the cluster can be reached directly, or this proves nothing")
        let before = cluster.connections

        let dead = try closedPort()
        try useClusters([.init(server: server, proxy: "http://127.0.0.1:\(dead)")])
        let message = await refusal()
        XCTAssertTrue(message.contains("The proxy http://127.0.0.1:\(dead) (proxy-url in your kubeconfig) could not be reached"), message)
        XCTAssertEqual(cluster.connections, before)

        // The same without the first look at the proxy, which would hide it.
        let url = URL(string: server + "/version")!
        let setting = try ClusterProxy("http://127.0.0.1:\(dead)", cluster: "c")
        let configuration = PrivateNetworking.configuration()
        configuration.proxyConfigurations = [setting.configuration(caData: nil) { _ in }]
        let session = URLSession(configuration: configuration, delegate: TrustAll(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do { _ = try await session.data(from: url); XCTFail("connected") } catch {}
        XCTAssertEqual(cluster.connections, before)
    }

    func testAProxyThatDiesLaterDoesNotLeadToADirectConnection() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let proxy = try start("proxy")
        try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
        let client = K8sClient()
        _ = try await client.connect()
        proxy.stop()
        let before = cluster.connections
        do {
            _ = try await client.listNamespaces()
            XCTFail("listed without a proxy")
        } catch {
            XCTAssertTrue(error.localizedDescription.hasPrefix("Through the proxy http://127.0.0.1:\(proxy.port): "),
                          error.localizedDescription)
        }
        XCTAssertEqual(cluster.connections, before)
    }

    func testTheClustersCertificateIsCheckedThroughTheProxyToo() async throws {
        let proxy = try start("proxy")
        for (certificate, name) in [("other.pem", nil), ("internal.pem", nil), ("internal.pem", "wrong.internal"),
                                    ("expired.pem", "kubernetes.internal")] as [(String, String?)] {
            let cluster = try start("cluster", file(certificate))
            try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)", serverName: name,
                                   proxy: "http://127.0.0.1:\(proxy.port)")])
            let message = await refusal()
            XCTAssertTrue(message.contains("did not verify against this cluster's certificate-authority-data"), message)
            XCTAssertEqual(cluster.requests.count, 0)
        }
        let cluster = try start("cluster", file("internal.pem"))
        try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)", serverName: "kubernetes.internal",
                               proxy: "http://127.0.0.1:\(proxy.port)")])
        _ = try await K8sClient().connect()
        XCTAssertGreaterThan(cluster.requests.count, 0, "both settings work together")
    }

    func testAnEncryptedProxyMustProveItselfAndIsOfferedNoClientCertificate() async throws {
        let cluster = try start("cluster", file("local.pem"), file("cluster-ca.crt"))
        let proxy = try start("proxy", "cert=\(file("local.pem"))", "clientca=\(file("cluster-ca.crt"))")
        try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)",
                               proxy: "https://localhost:\(proxy.port)", clientCertificate: true)])
        _ = try await K8sClient().connect()
        XCTAssertEqual(Set(cluster.events.compactMap { $0["client"] as? String }), ["client"], "the cluster gets it")
        XCTAssertEqual(Set(proxy.events.compactMap { $0["client"] as? Bool }), [false], "the proxy asked and did not get it")

        let impostor = try start("proxy", "cert=\(file("other.pem"))")
        let misnamed = try start("proxy", "cert=\(file("internal.pem"))")
        for (proxy, skip) in [(impostor, false), (misnamed, false), (impostor, true)] {
            try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)",
                                   proxy: "https://alice:pw-in-url@localhost:\(proxy.port)", skipVerify: skip)])
            let before = cluster.connections
            let message = await refusal()
            XCTAssertTrue(message.contains("the certificate of the proxy https://localhost:\(proxy.port)"), message)
            XCTAssertEqual(proxy.lines, [], "nothing may be said to it")
            XCTAssertEqual(cluster.connections, before)

            // The first check above is not the only one: every connection of the
            // session does it again, for a proxy that is exchanged later.
            let configuration = URLSessionConfiguration.ephemeral
            configuration.proxyConfigurations = [
                try ClusterProxy("https://alice:pw-in-url@localhost:\(proxy.port)", cluster: "c")
                    .configuration(caData: nil, refuse: { _ in })
            ]
            configuration.timeoutIntervalForRequest = 5
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            do {
                _ = try await session.data(from: URL(string: "https://\(Self.direct):\(cluster.port)/")!)
                XCTFail("an answer came through a proxy that did not prove itself")
            } catch {}
            XCTAssertEqual(proxy.lines, [], "nothing may be said to it")
            XCTAssertEqual(cluster.connections, before)
        }
    }

    func testTheProxysOwnLogin() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let proxy = try start("proxy", "user=alice:p@ss/word")
        let server = "https://\(Self.direct):\(cluster.port)"
        try useClusters([.init(server: server, proxy: "http://alice:p%40ss%2Fword@127.0.0.1:\(proxy.port)")])
        _ = try await K8sClient().connect()
        let reached = cluster.connections
        XCTAssertGreaterThan(reached, 0)
        XCTAssertTrue(cluster.events.allSatisfy { $0["proxyauth"] == nil || $0["proxyauth"] is NSNull },
                      "the proxy's login is not for the cluster")

        try useClusters([.init(server: server, proxy: "http://alice:pw-in-url@127.0.0.1:\(proxy.port)")])
        var message = await refusal()
        XCTAssertTrue(message.contains("did not accept the name and password in proxy-url"), message)
        try useClusters([.init(server: server, proxy: "http://127.0.0.1:\(proxy.port)")])
        message = await refusal()
        XCTAssertTrue(message.contains("asks for a name and password, and proxy-url has none"), message)
        XCTAssertEqual(cluster.connections, reached)
    }

    /// A 403 from the proxy is not the cluster's 403, which means "logged in, but
    /// may not list namespaces". And a proxy cannot send the app elsewhere.
    func testARefusalByTheProxyIsNamedAsTheProxys() async throws {
        let cluster = try start("cluster", file("local.pem"))
        for options in [["answer=403 Forbidden"], ["answer=302 Found", "header=Location: https://\(Self.direct):\(cluster.port)/"]] {
            let proxy = try start("proxy", options)
            try useClusters([.init(server: "https://\(Self.direct):\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
            let message = await refusal()
            let code = options[0].split(separator: "=")[1].prefix(3)
            XCTAssertTrue(message.contains("refused to connect to \(Self.direct):\(cluster.port) (HTTP \(code))"), message)
        }
        XCTAssertEqual(cluster.connections, 0)
    }

    /// macOS would go past the proxy for these, without a word.
    func testAnAddressMacOSUsesNoProxyForIsRefused() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let proxy = try start("proxy")
        for host in ["localhost", "127.0.0.1", "LOCALHOST", "localhost.", "127.1", "2130706433", "[::1]", "[::ffff:127.0.0.1]"] {
            try useClusters([.init(server: "https://\(host):\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
            let message = await refusal()
            XCTAssertTrue(message.contains("macOS does not use a proxy for https://"), "\(host): \(message)")
        }
        // Plain http is for this Mac only, and never goes through a proxy.
        try useClusters([.init(server: "http://127.0.0.1:\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
        var message = await refusal()
        XCTAssertTrue(message.contains("macOS does not use a proxy for http://"), message)
        try useClusters([.init(server: "http://\(Self.direct):\(cluster.port)", proxy: "http://127.0.0.1:\(proxy.port)")])
        message = await refusal()
        XCTAssertTrue(message.contains("plain http://"), message)
        XCTAssertEqual(cluster.connections, 0)
        XCTAssertEqual(proxy.connections, 0)

        for address in ["https://169.254.1.1", "https://[fe80::1]", "https://0.0.0.0", "http://10.0.0.1", "https://", "ftp://x"] {
            XCTAssertFalse(ClusterProxy.canCarry(URL(string: address)!), address)
        }
        for address in ["https://10.0.0.1", "https://api.example.com:6443", "https://[2001:db8::1]:6443", "https://localhost.example.com"] {
            XCTAssertTrue(ClusterProxy.canCarry(URL(string: address)!), address)
        }
    }

    /// This Mac's own address in a network is this Mac as well.
    func testThisMacsOwnAddressesAreRefused() throws {
        var first: UnsafeMutablePointer<ifaddrs>?
        XCTAssertEqual(getifaddrs(&first), 0)
        defer { freeifaddrs(first) }
        var checked = 0
        var next = first
        while let entry = next?.pointee {
            next = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST)
            XCTAssertFalse(ClusterProxy.canCarry(URL(string: "https://\(String(cString: text)):6443")!))
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }

    /// If macOS ever goes past the proxy for an address we do not know about.
    func testGoingPastTheProxyIsNoticed() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let proxy = try start("proxy")
        let setting = try ClusterProxy("http://127.0.0.1:\(proxy.port)", cluster: "c")
        for (host, past) in [(Self.direct, false), ("localhost", true)] {
            let delegate = K8sTLSDelegate(caData: try Data(contentsOf: URL(fileURLWithPath: file("cluster-ca.crt"))),
                                          clientCertData: nil, clientKeyData: nil, insecure: false, proxy: setting)
            let configuration = PrivateNetworking.configuration()
            configuration.proxyConfigurations = [setting.configuration(caData: nil) { _ in }]
            let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            _ = try await session.data(for: URLRequest(url: URL(string: "https://\(host):\(cluster.port)/version")!), delegate: delegate)
            XCTAssertEqual(delegate.wentPastProxy, past, host)
        }
    }

    func testARedirectCannotLeaveTheProxy() throws {
        let setting = try ClusterProxy("http://127.0.0.1:1", cluster: "c")
        for (proxy, address, followed) in [(setting, "https://localhost/", false), (setting, "http://localhost/", false),
                                           (setting, "https://api.example.com/", true), (nil, "http://localhost/", true)]
            as [(ClusterProxy?, String, Bool)] {
            let delegate = K8sTLSDelegate(caData: nil, clientCertData: nil, clientKeyData: nil, insecure: false, proxy: proxy)
            var next: URLRequest?
            let task = URLSession.shared.dataTask(with: URL(string: "https://api.example.com/")!)
            delegate.urlSession(.shared, task: task, willPerformHTTPRedirection: HTTPURLResponse(),
                                newRequest: URLRequest(url: URL(string: address)!)) { next = $0 }
            task.cancel()
            XCTAssertEqual(next != nil, followed, "\(address) \(proxy == nil ? "without" : "with") a proxy")
        }
    }

    func testAnUnsupportedOrBrokenProxyIsRefusedByName() async throws {
        let cluster = try start("cluster", file("local.pem"))
        let server = "https://\(Self.direct):\(cluster.port)"
        for (value, reason) in [("socks5://alice:pw-in-url@127.0.0.1:1080", "of the kind \"socks5\""),
                                ("socks5h://127.0.0.1", "of the kind \"socks5h\""),
                                ("proxy.example.com:3128", "not a full address"),
                                ("alice:pw-in-url@proxy.example.com", "not a full address"),
                                ("http://", "not a full address"),
                                ("http://alice:pw-in-url@", "not a full address"),
                                ("http://alice:pw-in-url@proxy.example.com:99999", "not a full address"),
                                ("http://alice:pw-in-url@proxy example.com", "not a full address"),
                                ("http://alice:pw-in-url/x@proxy.example.com", "not a full address"),
                                ("pw-in-url ://proxy", "not a full address")] {
            try useClusters([.init(server: server, proxy: value)])
            let message = await refusal()
            XCTAssertTrue(message.contains(reason) && message.contains("proxy-url") && message.contains("\"c0\""), "\(value): \(message)")
        }
        // Not a single value: skipping it would mean connecting without it.
        try useClusters([.init(server: server, extra: "proxy-url: [http://127.0.0.1:1]")])
        let message = await refusal()
        XCTAssertTrue(message.contains("not a full address"), message)
        XCTAssertEqual(cluster.connections, 0)

        for empty in ["proxy-url: \"\"", "proxy-url:"] {
            try useClusters([.init(server: server, extra: empty)])
            _ = try await K8sClient().connect()
        }
    }

    func testWhatIsReadFromTheSetting() throws {
        let plain = try ClusterProxy("http://proxy.example.com", cluster: "c")
        XCTAssertEqual([plain.host, String(plain.port), plain.label], ["proxy.example.com", "80", "http://proxy.example.com:80"])
        let full = try ClusterProxy("HTTPS://alice:p%40ss@[2001:db8::1]/", cluster: "c")
        XCTAssertEqual([full.host, String(full.port), full.label], ["2001:db8::1", "443", "https://[2001:db8::1]:443"])
        XCTAssertEqual([full.username, full.password], ["alice", "p@ss"])
        XCTAssertTrue(full.encrypted)
    }

    // MARK: - Switching

    func testNoSettingIsCarriedToTheNextCluster() async throws {
        let internalOnly = try start("cluster", file("internal.pem"))
        let ordinary = try start("cluster", file("local.pem"))
        let proxy = try start("proxy")
        try useClusters([
            .init(server: "https://127.0.0.1:\(internalOnly.port)", serverName: "kubernetes.internal"),
            .init(server: "https://127.0.0.1:\(internalOnly.port)"),
            .init(server: "https://\(Self.direct):\(ordinary.port)", proxy: "http://127.0.0.1:\(proxy.port)"),
            .init(server: "https://\(Self.direct):\(ordinary.port)"),
        ])
        let client = K8sClient()
        for _ in 0..<2 {
            _ = try await client.connect(context: "c0")
            let before = internalOnly.requests.count
            do { _ = try await client.connect(context: "c1"); XCTFail("c0's name was used for c1") } catch {}
            XCTAssertEqual(internalOnly.requests.count, before)

            let tunnels = proxy.lines.count, connections = ordinary.connections
            _ = try await client.connect(context: "c2")
            XCTAssertGreaterThan(proxy.lines.count, tunnels)
            XCTAssertEqual(ordinary.connections - connections, proxy.lines.count - tunnels)

            let after = proxy.connections, direct = ordinary.connections
            _ = try await client.connect(context: "c3")
            _ = try await client.listNamespaces()
            XCTAssertEqual(proxy.connections, after, "c2's proxy was used for c3")
            XCTAssertGreaterThan(ordinary.connections, direct)
        }
    }

    // MARK: - Helpers

    private struct Cluster {
        var server: String
        var authority: String? = "cluster-ca.crt"
        var serverName: String?
        var proxy: String?
        var clientCertificate = false
        var skipVerify = false
        var extra: String?
    }

    /// Contexts c0, c1, … each with a cluster and user of the same name.
    private func useClusters(_ clusters: [Cluster]) throws {
        func inline(_ name: String) throws -> String {
            try Data(contentsOf: URL(fileURLWithPath: file(name))).base64EncodedString()
        }
        var yaml = "apiVersion: v1\nkind: Config\ncurrent-context: c0\nclusters:\n"
        for (i, c) in clusters.enumerated() {
            yaml += "- name: c\(i)\n  cluster:\n    server: \(c.server)\n"
            if c.skipVerify { yaml += "    insecure-skip-tls-verify: true\n" }
            if let authority = c.authority { yaml += "    certificate-authority-data: \(try inline(authority))\n" }
            if let name = c.serverName { yaml += "    tls-server-name: \(name)\n" }
            if let proxy = c.proxy { yaml += "    proxy-url: \"\(proxy)\"\n" }
            if let extra = c.extra { yaml += "    \(extra)\n" }
        }
        yaml += "contexts:\n"
        for i in clusters.indices { yaml += "- name: c\(i)\n  context:\n    cluster: c\(i)\n    user: c\(i)\n" }
        yaml += "users:\n"
        for (i, c) in clusters.enumerated() {
            yaml += "- name: c\(i)\n  user:\n"
            yaml += c.clientCertificate
                ? "    client-certificate-data: \(try inline("client.crt"))\n    client-key-data: \(try inline("client.key"))\n"
                : "    token: \(Self.token)\n"
        }
        let config = folder.appendingPathComponent("config")
        try yaml.write(to: config, atomically: true, encoding: .utf8)
        setenv("KUBECONFIG", config.path, 1)
    }

    /// Connecting must fail. Returns what the user is told, which never has the
    /// proxy's login or the token in it.
    private func refusal(line: UInt = #line) async -> String {
        do {
            _ = try await K8sClient().connect()
            XCTFail("connected", line: line)
            return ""
        } catch {
            let message = error.localizedDescription
            for login in ["alice", "pw-in-url", Self.token] {
                XCTAssertFalse(message.contains(login), "the message shows \(login): \(message)", line: line)
                XCTAssertFalse("\(error)".contains(login), line: line)
            }
            return message
        }
    }

    /// Every byte the proxy received, before the tunnel and inside it.
    private func sawNoLogin(_ proxy: Server) async throws {
        for _ in 0..<500 where proxy.seen.count < proxy.lines.count { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(proxy.seen.count, proxy.lines.count)
        for bytes in proxy.seen {
            XCTAssertNil(bytes.range(of: Data(Self.token.utf8)))
            XCTAssertNil(bytes.range(of: Data("uthorization".utf8)))
            let head = try XCTUnwrap(bytes.range(of: Data("\r\n\r\n".utf8)))
            let inside = bytes[head.upperBound...]
            if let first = inside.first { XCTAssertEqual(first, 0x16, "the tunnel starts with a TLS handshake") }
        }
    }

    private func file(_ name: String) -> String { Self.certificates.appendingPathComponent(name).path }

    private func start(_ role: String, _ arguments: String...) throws -> Server { try start(role, arguments) }

    private func start(_ role: String, _ arguments: [String]) throws -> Server {
        let server = try Server(role, arguments, log: folder.appendingPathComponent("\(servers.count).log"))
        servers.append(server)
        return server
    }

    private func closedPort() throws -> UInt16 {
        let server = try start("proxy")
        server.stop()
        return server.port
    }

    private static func makeCertificates() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lab-certs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // `openssl ca` only for the one certificate with dates in the past.
        let script = """
        set -e
        O=/usr/bin/openssl
        for c in cluster-ca other-ca; do $O req -x509 -newkey rsa:2048 -nodes -keyout $c.key -out $c.crt -days 2 -subj /CN=$c; done
        leaf() {
          $O req -newkey rsa:2048 -nodes -keyout $1.key -out $1.csr -subj /CN=$1
          printf "[x]\\nsubjectAltName=$3\\nextendedKeyUsage=$4\\n" > $1.cnf
          $O x509 -req -in $1.csr -CA $2.crt -CAkey $2.key -CAcreateserial -out $1.crt -days 2 -extfile $1.cnf -extensions x
          cat $1.crt $1.key > $1.pem
        }
        local="DNS:localhost,IP:127.0.0.1,DNS:\(direct)"
        leaf local cluster-ca "$local" serverAuth
        leaf other other-ca "$local" serverAuth
        leaf internal cluster-ca DNS:kubernetes.internal serverAuth
        leaf client cluster-ca DNS:client clientAuth
        mkdir new; : > index; echo 01 > serial
        printf "[ca]\\ndefault_ca=d\\n[d]\\ndir=.\\ndatabase=index\\nnew_certs_dir=new\\nserial=serial\\ndefault_md=sha256\\npolicy=p\\n[p]\\ncommonName=supplied\\n" > ca.cnf
        $O ca -batch -config ca.cnf -cert cluster-ca.crt -keyfile cluster-ca.key -in internal.csr -out expired.crt \
          -startdate 20260101000000Z -enddate 20260201000000Z -extfile internal.cnf -extensions x -notext
        cat expired.crt internal.key > expired.pem
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", script]
        process.currentDirectoryURL = folder
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return folder
    }
}

private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

/// Accepts any certificate, so that only the route decides whether it connects.
private final class TrustAll: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        (.useCredential, challenge.protectionSpace.serverTrust.map(URLCredential.init(trust:)))
    }
}

/// One of scripts/test-servers/servers.py, and what it wrote down.
private final class Server {
    struct Request { let path: String; let authorization: String? }
    let port: UInt16
    private let process = Process()
    private let log: URL
    private let ended = DispatchSemaphore(value: 0)

    init(_ role: String, _ arguments: [String], log: URL) throws {
        self.log = log
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/test-servers/servers.py")
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [script.path, role, log.path] + arguments
        process.standardOutput = out
        process.terminationHandler = { [ended] _ in ended.signal() }
        try process.run()
        let line = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self)
        guard let port = UInt16(line.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            process.terminate()
            throw CocoaError(.executableLoad, userInfo: [NSLocalizedDescriptionKey: "the test server did not start"])
        }
        self.port = port
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        // Not waitUntilExit: it can miss the end on a thread of an async test.
        _ = ended.wait(timeout: .now() + 5)
    }

    var events: [[String: Any]] {
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
        }
    }
    var connections: Int { events.filter { $0["accepted"] != nil }.count }
    var requests: [Request] {
        events.compactMap { event in
            (event["path"] as? String).map { Request(path: $0, authorization: event["authorization"] as? String) }
        }
    }
    /// What a proxy was asked for.
    var lines: [String] { events.compactMap { $0["line"] as? String } }
    var seen: [Data] { events.compactMap { ($0["seen"] as? String).flatMap { Data(base64Encoded: $0) } } }
}

/// Names for 127.0.0.1 that exist on this Mac only, until this object goes. They
/// are not announced to the network, and /etc/hosts is not touched.
private final class LocalNames {
    private var service: DNSServiceRef?

    init?(_ names: [String]) {
        guard DNSServiceCreateConnection(&service) == kDNSServiceErr_NoError else { return nil }
        var address = inet_addr("127.0.0.1")
        for name in names {
            var record: DNSRecordRef?
            let error = DNSServiceRegisterRecord(service, &record, DNSServiceFlags(kDNSServiceFlagsUnique),
                                                 UInt32(truncatingIfNeeded: kDNSServiceInterfaceIndexLocalOnly), name,
                                                 UInt16(kDNSServiceType_A), UInt16(kDNSServiceClass_IN), 4, &address, 60,
                                                 { _, _, _, _, _ in }, nil)
            guard error == kDNSServiceErr_NoError, DNSServiceProcessResult(service) == kDNSServiceErr_NoError else { return nil }
        }
    }

    deinit { if let service { DNSServiceRefDeallocate(service) } }
}

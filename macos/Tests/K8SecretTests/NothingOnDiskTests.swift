import XCTest
import Network
@testable import K8Secret

/// Versions up to 0.7.1 saved what they read from a cluster, unencrypted, in
/// `~/Library/Caches/<bundle id>`. These tests talk to a server inside the test
/// process, with made-up data, and look at what is left behind. Every folder used
/// here is a temporary one, and no test uses the app's real name.
final class NothingOnDiskTests: XCTestCase {

    private var dir: URL!
    private var server: CookieCluster!
    private var cacheBefore: URLCache!
    private let kubeconfigBefore = ProcessInfo.processInfo.environment["KUBECONFIG"]

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("on-disk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheBefore = URLCache.shared
        // The standard settings write to the shared cache. Pointing that at a
        // temporary folder shows what they would have written.
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 20_000_000,
                                   directory: dir.appendingPathComponent("cache"))
        server = try await CookieCluster.start()
    }

    override func tearDown() async throws {
        server.stop()
        URLCache.shared = cacheBefore
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where cookie.name == CookieCluster.cookieName {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
        if let kubeconfigBefore { setenv("KUBECONFIG", kubeconfigBefore, 1) } else { unsetenv("KUBECONFIG") }
        try? FileManager.default.removeItem(at: dir)
    }

    private func useKubeconfig(server: String) throws {
        let yaml = """
        apiVersion: v1
        kind: Config
        current-context: fake
        clusters:
        - name: fake
          cluster:
            server: \(server)
        contexts:
        - name: fake
          context:
            cluster: fake
            user: fake
        users:
        - name: fake
          user:
            token: \(CookieCluster.token)
        """
        let file = dir.appendingPathComponent("kubeconfig")
        try yaml.write(to: file, atomically: true, encoding: .utf8)
        setenv("KUBECONFIG", file.path, 1)
    }

    /// Files under `folder` that contain any of the made-up values.
    private func leaks(in folder: URL) -> [String] {
        let needles = [CookieCluster.secret, CookieCluster.token, CookieCluster.cookieValue].map { Data($0.utf8) }
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        return (files?.allObjects as? [URL] ?? []).filter { file in
            guard let data = try? Data(contentsOf: file) else { return false }
            return needles.contains { data.range(of: $0) != nil }
        }.map(\.lastPathComponent)
    }

    // MARK: - New data

    /// Proves the next test can fail: the same request with the standard settings
    /// does leave the secret, the token and the cookie behind.
    func testTheStandardSettingsWouldSaveThem() async throws {
        let session = URLSession(configuration: .default)
        var request = URLRequest(url: URL(string: server.url + "/api/v1/namespaces/payments/secrets/app")!)
        request.setValue("Bearer \(CookieCluster.token)", forHTTPHeaderField: "Authorization")
        _ = try await session.data(for: request)

        var found: [String] = []
        for _ in 0..<50 where found.isEmpty {   // the cache is written in the background
            try await Task.sleep(for: .milliseconds(100))
            found = leaks(in: dir.appendingPathComponent("cache"))
        }
        XCTAssertFalse(found.isEmpty, "the fake cluster no longer reproduces the fault")
        XCTAssertTrue((HTTPCookieStorage.shared.cookies ?? []).contains { $0.name == CookieCluster.cookieName })
    }

    func testReadingASecretLeavesNothingBehind() async throws {
        try useKubeconfig(server: server.url)
        let client = K8sClient()
        _ = try await client.connect()
        let data = try await client.getSecretData(namespace: "payments", name: "app")
        XCTAssertFalse("\(data)".isEmpty)
        XCTAssertTrue(server.sawToken, "the request must have been a real, logged-in one")
        try await Task.sleep(for: .seconds(2))

        XCTAssertEqual(leaks(in: dir.appendingPathComponent("cache")), [])
        XCTAssertFalse((HTTPCookieStorage.shared.cookies ?? []).contains { $0.name == CookieCluster.cookieName })
        XCTAssertEqual(server.cookiesReceived, 0, "cookies are not kept in memory either")
    }

    func testSettingsHaveNoCacheAndNoCookies() {
        let config = PrivateNetworking.configuration()
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertNil(PrivateNetworking.session.configuration.urlCache)
    }

    /// One session made the usual way is enough to bring the fault back.
    func testEverySessionInTheAppUsesThoseSettings() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/K8Secret")
        var checked = 0
        for case let file as URL in FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        where file.pathExtension == "swift" && file.lastPathComponent != "PrivateNetworking.swift" {
            checked += 1
            let code = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            for banned in ["URLSession.shared", "URLSessionConfiguration", "configuration: .", "AsyncImage",
                           "WKWebView", "NSURLConnection", "HTTPCookieStorage"] {
                XCTAssertFalse(code.contains(banned), "\(file.lastPathComponent) uses \(banned); "
                               + "use PrivateNetworking instead")
            }
        }
        XCTAssertGreaterThan(checked, 30)
    }

    // MARK: - What the text promises

    func testTheReadmeDoesNotPromiseWhatTheAppDoesNotDo() throws {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: repo.appendingPathComponent("README.md"), encoding: .utf8)
        for claim in ["signed release manifest", "latest signed", "App Transport Security is on", "audit notes",
                      "Universal Clipboard doesn't", "falls back to `kubectl` on `PATH`"] {
            XCTAssertFalse(readme.contains(claim), "README.md claims: \(claim)")
        }
        // Wherever the kind of signature is named, so is the missing notarization.
        for path in ["README.md", "release/notes/0.7.2.md"] {
            let text = try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
            for line in text.split(separator: "\n") where line.contains("ad-hoc signed") {
                XCTAssertTrue(line.contains("not notarized"), "\(path): \(line)")
            }
        }
    }

    /// The installer looks for a running copy by program name, capitals included.
    /// With the wrong name it replaced the file and left the old version running.
    func testTheInstallerLooksForTheRealProgramName() throws {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(
            from: Data(contentsOf: repo.appendingPathComponent("macos/release/Info.plist.template")),
            format: nil) as? [String: Any])
        let program = try XCTUnwrap(plist["CFBundleExecutable"] as? String)
        let installer = try String(contentsOf: repo.appendingPathComponent("release/install.sh"), encoding: .utf8)
        XCTAssertTrue(installer.contains("\nPROCESS_NAME=\"\(program)\"\n"))
        XCTAssertTrue(installer.contains("-x \"$PROCESS_NAME\""))
    }

    // MARK: - Old data

    func testDeletesTheOldStoresAndNothingElse() throws {
        let id = "test.k8secret-fix.example"
        let mine = ["Caches/\(id)/Cache.db", "Caches/\(id)/fsCachedData/A",
                    "HTTPStorages/\(id)/httpstorages.sqlite", "HTTPStorages/\(id).binarycookies"]
        let others = ["Caches/\(id).dev/Cache.db", "Caches/other.app/Cache.db",
                      "HTTPStorages/\(id).dev/httpstorages.sqlite", "HTTPStorages/\(id).dev.binarycookies",
                      "Preferences/\(id).plist"]
        for path in mine + others {
            let file = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data("made up".utf8).write(to: file)
        }

        XCTAssertEqual(PrivateNetworking.removeStoredData(bundleIdentifier: id, library: dir), [])

        let exists = { (p: String) in FileManager.default.fileExists(atPath: self.dir.appendingPathComponent(p).path) }
        XCTAssertEqual(mine.filter(exists), [])
        XCTAssertEqual(others.filter { !exists($0) }, [])
        XCTAssertFalse(exists("Caches/\(id)"))
        // A second start finds nothing, and that is not a failure.
        XCTAssertEqual(PrivateNetworking.removeStoredData(bundleIdentifier: id, library: dir), [])
    }

    func testDeletesNothingWithoutAProperName() throws {
        let file = dir.appendingPathComponent("Caches/keep")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        for id in [nil, "", ".", "..", "../..", "a/../../b.c", "K8Secret", ".hidden.name", "a..b"] {
            PrivateNetworking.removeStoredData(bundleIdentifier: id, library: dir)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: - Unencrypted connections

    func testPlainHTTPIsForThisMacOnly() {
        for ok in ["http://localhost:8001", "http://127.0.0.1:8001", "http://127.1.2.3", "http://[::1]:8001",
                   "HTTP://LOCALHOST", "https://example.com", "https://10.0.0.1:6443"] {
            XCTAssertTrue(PlaintextRule.allows(URL(string: ok)!), ok)
        }
        for bad in ["http://example.com", "HTTP://example.com", "http://10.0.0.1:8080", "http://192.168.1.5",
                    "http://127.0.0.1.example.com", "http://localhost.example.com", "http://128.0.0.1",
                    "http://cluster.local", "http://[fe80::1]"] {
            XCTAssertFalse(PlaintextRule.allows(URL(string: bad)!), bad)
        }
    }

    func testRefusesAPlainHTTPClusterBeforeSendingAnything() async throws {
        try useKubeconfig(server: "http://cluster.invalid:8080")
        do {
            _ = try await K8sClient().connect()
            XCTFail("should have refused")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("unencrypted"), error.localizedDescription)
        }
    }

    /// A refused switch must not leave the client working in the old cluster.
    func testARefusedSwitchToPlainHTTPLeavesTheOldCluster() async throws {
        try useKubeconfig(server: server.url)
        let client = K8sClient()
        _ = try await client.connect()
        try useKubeconfig(server: "http://cluster.invalid:8080")
        do { _ = try await client.connect(); XCTFail("should have refused") } catch {}
        do {
            _ = try await client.getSecretData(namespace: "payments", name: "app")
            XCTFail("still connected to the old cluster")
        } catch {}
    }

    func testDoesNotFollowARedirectToPlainHTTPElsewhere() async throws {
        try useKubeconfig(server: server.url)
        let client = K8sClient()
        _ = try await client.connect()
        do {
            _ = try await client.getSecretData(namespace: "payments", name: "moved")
            XCTFail("should have failed")
        } catch K8sError.requestFailed(let code, _) {
            XCTAssertEqual(code, 302)
        }
        do {
            try await client.streamPodLogs(namespace: "payments", name: "moved", container: nil) { _ in }
            XCTFail("should have failed")
        } catch K8sError.requestFailed(let code, _) {
            XCTAssertEqual(code, 302)
        }
    }

    // MARK: - Exported .env files

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    func testExportIsReadableByTheUserOnly() throws {
        let file = dir.appendingPathComponent("new.env")
        try OwnerOnlyFile.write("A=1\n", to: file)
        XCTAssertEqual(try mode(file), 0o600)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "A=1\n")
    }

    func testExportOverAReadableFileMakesItPrivate() throws {
        let file = dir.appendingPathComponent("old.env")
        try Data("LONGER=than the new one\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try OwnerOnlyFile.write("A=1\n", to: file)
        XCTAssertEqual(try mode(file), 0o600)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "A=1\n")
    }

    /// Not even for a moment: watch the file while a large export is written.
    func testExportIsNeverReadableByOthersWhileItIsWritten() throws {
        let text = String(repeating: "KEY=made up value\n", count: 4_000_000)
        for existing in [false, true] {
            let file = dir.appendingPathComponent("watched-\(existing).env")
            if existing {
                try Data().write(to: file)
                try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            }
            let done = expectation(description: "written")
            let path = file.path
            DispatchQueue.global().async {
                try? OwnerOnlyFile.write(text, to: URL(fileURLWithPath: path))
                done.fulfill()
            }
            var seen = 0, open = 0
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline {
                var info = stat()
                guard stat(path, &info) == 0, info.st_size > 0 else { continue }
                seen += 1
                if info.st_mode & 0o077 != 0 { open += 1 }
                if Int(info.st_size) >= text.utf8.count { break }
            }
            wait(for: [done], timeout: 20)
            XCTAssertGreaterThan(seen, 0)
            XCTAssertEqual(open, 0, "others could read the file while it was written")
        }
    }

    func testExportToAFolderThatIsNotThereFails() {
        XCTAssertThrowsError(try OwnerOnlyFile.write("A=1", to: dir.appendingPathComponent("no/such.env")))
    }
}

/// A plain-HTTP stand-in for an API server, on this Mac only, with made-up data.
private final class CookieCluster: @unchecked Sendable {
    static let secret = "bWFkZS11cC1zZWNyZXQtdmFsdWU="
    static let token = "made-up-login-token-4711"
    static let cookieName = "made-up-cookie"
    static let cookieValue = "made-up-cookie-value-0815"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-cluster")
    private var token = false
    private var cookies = 0
    var sawToken: Bool { queue.sync { token } }
    var cookiesReceived: Int { queue.sync { cookies } }
    var url: String { "http://127.0.0.1:\(listener.port!.rawValue)" }

    private init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    static func start() async throws -> CookieCluster {
        let server = try CookieCluster()
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            server.listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            server.listener.newConnectionHandler = { [weak server] in server?.serve($0) }
            server.listener.start(queue: server.queue)
        }
        return server
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self)
            if request.contains(Self.token) { self.token = true }
            if request.contains(Self.cookieValue) { self.cookies += 1 }
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""

            var status = "200 OK", extra = "", body = #"{"kind":"NamespaceList","items":[]}"#
            if path.contains("/moved") {
                status = "302 Found"
                extra = "Location: http://elsewhere.invalid/\r\n"
                body = "{}"
            } else if path.contains("/secrets/app") {
                body = #"{"metadata":{"name":"app","namespace":"payments","resourceVersion":"1"},"#
                    + #""type":"Opaque","data":{"PASSWORD":"\#(Self.secret)"}}"#
            }
            let response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\n\(extra)"
                + "Cache-Control: max-age=3600\r\n"
                + "Set-Cookie: \(Self.cookieName)=\(Self.cookieValue); Max-Age=3600; Path=/\r\n"
                + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

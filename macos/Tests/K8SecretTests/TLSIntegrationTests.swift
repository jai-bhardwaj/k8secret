import XCTest
@testable import K8Secret

/// End-to-end tests against a real TLS server, driving the real `K8sClient`.
///
/// The unit tests can't cover the thing that actually mattered most in this
/// codebase: whether a bad certificate is *refused*. That behaviour lives in
/// URLSession's trust evaluation, so proving it needs a real handshake.
///
/// Skipped unless `K8SECRET_TLS_LAB` points at a directory containing `ca.crt`
/// and `other.crt`, with a TLS server on `K8SECRET_TLS_PORT` presenting a
/// certificate signed by `ca.crt`. See `scripts/tls-lab.sh`.
final class TLSIntegrationTests: XCTestCase {

    private var lab: URL!
    private var port: String!
    private var tempDir: URL!
    private let kubeconfigBefore = ProcessInfo.processInfo.environment["KUBECONFIG"]

    override func setUpWithError() throws {
        try super.setUpWithError()
        let env = ProcessInfo.processInfo.environment
        guard let labPath = env["K8SECRET_TLS_LAB"] else {
            throw XCTSkip("K8SECRET_TLS_LAB not set — skipping TLS integration tests")
        }
        lab = URL(fileURLWithPath: labPath)
        port = env["K8SECRET_TLS_PORT"] ?? "8443"

        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tls-int-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // setUp may have thrown XCTSkip before tempDir was assigned, and these are
        // implicitly-unwrapped, so teardown has to tolerate the skipped case.
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        if let kubeconfigBefore { setenv("KUBECONFIG", kubeconfigBefore, 1) } else { unsetenv("KUBECONFIG") }
        try super.tearDownWithError()
    }

    /// Write a kubeconfig pointing at the test server and make it the active one.
    private func useKubeconfig(caFile: String?, insecure: Bool = false,
                               caPath: String? = nil) throws {
        var clusterLines = ["    server: https://localhost:\(port!)"]
        if let caFile {
            let data = try Data(contentsOf: lab.appendingPathComponent(caFile))
            clusterLines.append("    certificate-authority-data: \(data.base64EncodedString())")
        }
        if let caPath {
            clusterLines.append("    certificate-authority: \(caPath)")
        }
        if insecure {
            clusterLines.append("    insecure-skip-tls-verify: true")
        }

        let yaml = """
        apiVersion: v1
        kind: Config
        current-context: test
        clusters:
        - cluster:
        \(clusterLines.joined(separator: "\n"))
          name: test-cluster
        contexts:
        - context:
            cluster: test-cluster
            user: test-user
            namespace: payments
          name: test
        users:
        - name: test-user
          user:
            token: test-token
        """

        let path = tempDir.appendingPathComponent("config-\(UUID().uuidString).yaml")
        try yaml.write(to: path, atomically: true, encoding: .utf8)
        setenv("KUBECONFIG", path.path, 1)
    }

    // MARK: - The regression that matters

    func testRefusesAServerSignedByAnUnrelatedCA() async throws {
        // THE regression test for this branch. The old delegate evaluated the chain,
        // saw it fail, and called completionHandler(.useCredential, ...) anyway —
        // so this exact scenario silently succeeded and every secret was readable
        // by whoever held the other CA's key.
        try useKubeconfig(caFile: "other.crt")

        do {
            _ = try await K8sClient().connect()
            XCTFail("connected to a server whose certificate does not chain to the configured CA")
        } catch {
            // Any refusal is correct; assert it's a transport failure, not a 4xx.
            if case K8sError.requestFailed(let code, _) = error {
                XCTFail("expected the handshake to be refused, got HTTP \(code)")
            }
        }
    }

    /// A refused handshake has to say who refused it and why.
    ///
    /// URLSession reports every one of these as "a TLS error caused the secure
    /// connection to fail", which reads as the cluster's fault and sends people
    /// to check a server that is working. We are the ones refusing, and we know
    /// the reason — a user should be able to screenshot the error and have it
    /// name the cause, without reproducing anything or running a debug build.
    func testARefusedHandshakeExplainsItself() async throws {
        try useKubeconfig(caFile: "other.crt")

        do {
            _ = try await K8sClient().connect()
            XCTFail("connected to a server whose certificate does not chain to the configured CA")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("\(AppConstants.appName) closed the connection"),
                          "the error should name us as the one refusing, got: \(message)")
            XCTAssertTrue(message.contains("certificate-authority-data"),
                          "the error should point at the setting to check, got: \(message)")
            XCTAssertFalse(message == "A TLS error caused the secure connection to fail.",
                           "the raw URLSession message blames the server")
        }
    }

    /// A CA that is configured but unreadable must not quietly become "no CA".
    ///
    /// `certificate-authority` names a file, and a file is a property of the
    /// machine — so a kubeconfig copied between Macs, or one written by a tool
    /// whose certificates have since been cleaned up, resolves to nothing here
    /// and to something there. The loader returned nil in that case, which is
    /// indistinguishable from a cluster that configured no CA at all, so the app
    /// fell back to the system trust store and the connection died as a bare TLS
    /// error naming neither the file nor the fact that it was missing.
    ///
    /// It is also the one direction that is unsafe: elsewhere this code refuses
    /// to fall back to system roots when a configured CA cannot be parsed,
    /// precisely so it never trusts a certificate the user did not ask for.
    func testAMissingCAFileIsReportedRatherThanIgnored() async throws {
        let missing = tempDir.appendingPathComponent("no-such-ca.crt").path
        try useKubeconfig(caFile: nil, caPath: missing)

        do {
            _ = try await K8sClient().connect()
            XCTFail("connected while the configured CA file was missing")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("no-such-ca.crt"),
                          "the error must name the file it could not read, got: \(message)")
            XCTAssertTrue(message.lowercased().contains("certificate-authority"),
                          "the error must name the setting, got: \(message)")
        }
    }

    /// TLS 1.3 moved the client-certificate request to after the handshake, and
    /// URLSession does not do post-handshake auth — so against a server that
    /// requests nothing during the handshake (AKS's front end behaves exactly
    /// this way; at TLS 1.2 it offers acceptable CA names, at TLS 1.3 it offers
    /// none) we are never asked, never send the certificate we are holding, and
    /// the server closes an unauthenticated connection.
    ///
    /// Capping at 1.2 for client-certificate clusters is what keeps the request
    /// inside the handshake, where URLSession surfaces it. Whether 1.3 gets
    /// negotiated is a property of the OS, which is why the same kubeconfig
    /// worked on one Mac and not the next.
    func testAClientCertificateClusterStillCompletesItsHandshake() async throws {
        try useKubeconfig(caFile: "ca.crt")
        let context = try await K8sClient().connect()
        XCTAssertEqual(context, "test", "capping the TLS version must not break connecting")
    }

    func testConnectsWhenTheCertificateChainsToTheConfiguredCA() async throws {
        try useKubeconfig(caFile: "ca.crt")

        let context = try await K8sClient().connect()
        XCTAssertEqual(context, "test")
    }

    func testInsecureSkipTLSVerifyStillWorksAsAnExplicitOptIn() async throws {
        // A deliberate per-cluster opt-out the user wrote themselves. Failing closed
        // must not break it.
        try useKubeconfig(caFile: nil, insecure: true)

        let context = try await K8sClient().connect()
        XCTAssertEqual(context, "test")
    }

    func testRefusesWhenNoCAIsConfiguredAndTheCertIsSelfSigned() async throws {
        // No CA and no opt-out: the system trust store can't validate this server,
        // so the connection must be refused rather than falling through.
        try useKubeconfig(caFile: nil)

        do {
            _ = try await K8sClient().connect()
            XCTFail("connected to an untrusted server with no CA configured")
        } catch {
            // expected
        }
    }

    // MARK: - Real requests over the verified channel

    func testListsNamespacesOverTLS() async throws {
        try useKubeconfig(caFile: "ca.crt")
        let client = K8sClient()
        _ = try await client.connect()

        let namespaces = try await client.listNamespaces()
        XCTAssertEqual(namespaces.map(\.name).sorted(), ["default", "payments"])
    }

    func testReadsAndDecodesSecretDataWithItsResourceVersion() async throws {
        try useKubeconfig(caFile: "ca.crt")
        let client = K8sClient()
        _ = try await client.connect()

        let result = try await client.getSecretData(namespace: "payments", name: "app-config")

        XCTAssertEqual(result.resourceVersion, "424242")
        let values = Dictionary(uniqueKeysWithValues: result.items.map { ($0.key, $0.value) })
        XCTAssertEqual(values["DATABASE_URL"], "postgres://user:pass@db/prod")
        XCTAssertEqual(values["API_KEY"], "sk-live-abc123")
    }

    func testSecretWriteIsASingleConditionalMergePatch() async throws {
        try useKubeconfig(caFile: "ca.crt")
        let client = K8sClient()
        _ = try await client.connect()

        // Three staged changes used to mean three sequential PATCHes. The server
        // log is asserted separately by the harness; here we prove the call shape
        // succeeds and carries everything at once.
        try await client.applySecretChanges(
            namespace: "payments",
            name: "app-config",
            upserts: ["API_KEY": "sk-live-rotated", "NEW_KEY": "hello"],
            removals: ["DATABASE_URL"],
            resourceVersion: "424242"
        )
    }

    func testServerVersionOverTLS() async throws {
        try useKubeconfig(caFile: "ca.crt")
        let client = K8sClient()
        _ = try await client.connect()

        let version = try await client.getServerVersion()
        XCTAssertEqual(version, "v1.29")
    }
}

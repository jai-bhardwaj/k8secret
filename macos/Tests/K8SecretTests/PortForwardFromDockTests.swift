import XCTest
@testable import K8Secret

/// Opened from the Dock, the app has the PATH /usr/bin:/bin:/usr/sbin:/sbin. It
/// found login helpers in five folders all the same, but the kubectl it started
/// did not, and all it said was "Process terminated unexpectedly".
///
/// kubectl here is a shell script. No real kubectl and no cluster is involved.
@MainActor
final class PortForwardFromDockTests: XCTestCase {
    private static let dockPath = "/usr/bin:/bin:/usr/sbin:/sbin"
    private var folder: URL!
    private var before: [String: String?] = [:]
    private var opened: [URL] = []
    private let manager = PortForwardManager()

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("dock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["PATH", "KUBECONFIG"] { before[name] = ProcessInfo.processInfo.environment[name] }
        setenv("PATH", Self.dockPath, 1)
        manager.openURL = { [unowned self] in opened.append($0) }
    }

    override func tearDown() async throws {
        manager.stopAll()
        for (name, value) in before { if let value { setenv(name, value, 1) } else { unsetenv(name) } }
        try FileManager.default.removeItem(at: folder)
    }

    private func useKubectl(_ script: String) throws {
        let file = folder.appendingPathComponent("kubectl")
        try ("#!/bin/sh\n" + script + "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        manager.kubectl = { file.path }
    }

    private func useLogin(_ user: String) throws {
        let file = folder.appendingPathComponent("config")
        try """
        apiVersion: v1
        clusters:
        - name: c
          cluster:
            server: https://127.0.0.1:1
        contexts:
        - name: c
          context: {cluster: c, user: u}
        users:
        - name: u
          user:
            \(user)
        """.write(to: file, atomically: true, encoding: .utf8)
        setenv("KUBECONFIG", file.path, 1)
    }

    private func forward(until done: (PortForward) -> Bool = { $0.status == .failed }) async throws -> PortForward {
        manager.forwardService(context: "c", namespace: "n", serviceName: "s", remotePort: 80)
        for _ in 0..<1000 {
            if let forward = manager.forwards.first, done(forward) { return forward }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "did not get there: \(manager.forwards)"])
    }

    // MARK: - PATH

    func testKubectlGetsTheFoldersTheAppLooksInBehindItsOwnPath() async throws {
        try useKubectl("echo \"error: $PATH\" >&2; exit 1")
        let shown = try await forward().error ?? ""
        XCTAssertTrue(shown.hasPrefix(Self.dockPath + ":"), "the app's own PATH stays, and first: \(shown)")
        for folder in CommandFolders.usual {
            XCTAssertTrue(shown.split(separator: ":").contains(Substring(folder)), "\(folder) is missing in \(shown)")
        }
    }

    func testAProgramThePathFindsTodayIsStillTheOneFound() {
        let home = NSHomeDirectory()
        XCTAssertEqual(CommandFolders.extendedPath("\(home)/bin:/opt/homebrew/bin:/opt/x"),
                       "\(home)/bin:/opt/homebrew/bin:/opt/x:/usr/local/bin:/usr/bin:\(home)/.local/bin")
        XCTAssertEqual(CommandFolders.extendedPath(nil).hasPrefix(Self.dockPath + ":"), true)
        XCTAssertEqual(CommandFolders.extendedPath(""), CommandFolders.extendedPath(nil))
        let whole = CommandFolders.extendedPath("/opt/x")
        XCTAssertEqual(CommandFolders.extendedPath(whole), whole, "nothing is added twice")
    }

    func testThePodShellAddsTheSameFoldersBehindTheProfilesPath() throws {
        let script = PodShell.script(kubectl: "/usr/bin/true", kubeconfig: "/k", context: "c",
                                     namespace: "n", pod: "p", container: nil)
            .replacingOccurrences(of: "\nclear\n", with: "\n").components(separatedBy: "printf").first! + "echo \"$PATH\"\n"
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, folder.appendingPathComponent("none").path]
        process.environment = ["PATH": "/profile/bin:/usr/bin:/bin"]
        process.standardOutput = out
        try process.run()
        let path = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(path, "/profile/bin:/usr/bin:/bin:" + CommandFolders.usual.joined(separator: ":") + "\n")
    }

    // MARK: - kubectl's own words

    /// The text and the end arrive together, which used to lose the text.
    func testTheReasonIsShownWhenItComesJustBeforeTheEnd() async throws {
        try useKubectl("echo 'Unable to connect to the server: getting credentials: exec: executable lab-helper not found' >&2; exit 1")
        for _ in 0..<20 {
            let forward = try await forward()
            XCTAssertEqual(forward.error, "Unable to connect to the server: getting credentials: exec: executable lab-helper not found")
            manager.stop(id: forward.id)
        }
    }

    /// The same without luck in it: nothing has read the pipe when kubectl ends.
    func testWhatIsStillInThePipeIsRead() throws {
        let pipe = Pipe()
        let text = PipeText(pipe)
        try pipe.fileHandleForWriting.write(contentsOf: Data("error: the reason".utf8))
        text.finish()
        XCTAssertEqual(text.text, "error: the reason")
    }

    func testAReasonInSeveralPiecesIsShownWhole() async throws {
        try useKubectl("echo 'error: first' >&2; sleep 0.2; echo 'second' >&2; exit 1")
        let forward = try await forward { $0.error?.contains("second") == true }
        XCTAssertEqual(forward.error, "first\nsecond")
        XCTAssertEqual(forward.status, .failed)
    }

    func testASilentEndSaysSo() async throws {
        try useKubectl("exit 3")
        let shown = try await forward().error
        XCTAssertEqual(shown, "kubectl ended without giving a reason (exit code 3).")
    }

    func testNoKubectlSaysSo() async throws {
        manager.kubectl = { "kubectl" }
        let shown = try await forward().error
        XCTAssertEqual(shown, "kubectl was not found. Port-forwarding needs it.")
    }

    /// A helper may live on after kubectl and hold the pipe open.
    func testAHelperThatLivesOnDoesNotHoldUpTheMessage() async throws {
        try useKubectl("sleep 4 & echo 'error: gone' >&2; exit 1")
        let start = Date()
        let shown = try await forward { $0.error == "gone" }.error
        XCTAssertEqual(shown, "gone")
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testAWorkingForwardStillOpensOnce() async throws {
        try useKubectl("echo 'Forwarding from 127.0.0.1:18099 -> 80'; echo 'Forwarding from [::1]:18099 -> 80'; exec sleep 5")
        let forward = try await forward { $0.status == .active }
        XCTAssertEqual(forward.localPort, 18099)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(opened.map(\.absoluteString), ["http://localhost:18099"])
    }

    // MARK: - No login in the text

    func testNoLoginIsShown() async throws {
        try useLogin("token: plain-word-token")
        try useKubectl("""
        cat >&2 <<'TEXT'
        error: helper said plain-word-token
        proxy http://alice:s3cret-pw@proxy.example:3128 refused
        Authorization: Bearer abcdefghijklmnop123
        got eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiJ4In0.c2ln and k8s-aws-v1.aHR0cHM6Ly9zdHM
        {"token": "abcd1234", "password":"hunter22"}
        TEXT
        exit 1
        """)
        let shown = try await forward().error ?? ""
        for login in ["plain-word-token", "alice", "s3cret-pw", "abcdefghijklmnop123", "eyJ", "c2ln", "aHR0", "abcd1234", "hunter22"] {
            XCTAssertFalse(shown.contains(login), "\(login) is shown in: \(shown)")
        }
        XCTAssertTrue(shown.contains("proxy http://proxy.example:3128 refused"), "the rest stays readable: \(shown)")
    }

    /// Copied from kubectl 1.3x with a helper that does not exist.
    func testRepeatedLogEntriesAreLeftOut() {
        let entry = """
        E1226 06:20:56.869465    1687 memcache.go:265] "Unhandled Error" err=<
        \tcouldn't get current server API group list: getting credentials: exec: executable lab-helper not found
        \t
        \tInstall it from example
         >

        """
        let last = """
        Unable to connect to the server: getting credentials: exec: executable lab-helper not found

        It looks like you are trying to use a client-go credential plugin that is not installed.

        To learn more about this feature, consult the documentation available at:
              https://kubernetes.io/docs/reference/access-authn-authz/authentication/#client-go-credential-plugins

        Install it from example
        """
        XCTAssertEqual(KubectlMessage.readable(entry + entry + last), """
        Unable to connect to the server: getting credentials: exec: executable lab-helper not found
        Install it from example
        """)
        XCTAssertEqual(KubectlMessage.readable("E1226 06:20:56.927786    1689 memcache.go:265] \"Unhandled Error\" err=\"proxyconnect tcp: refused\"\n"),
                       "proxyconnect tcp: refused", "if the log is all there is, it is shown")
        XCTAssertNil(KubectlMessage.readable("\n \n"))
        XCTAssertEqual(KubectlMessage.readable(String(repeating: "x", count: 5000))?.count, KubectlMessage.maxLength + 1)
    }

    func testOrdinarySentencesAreNotHidden() {
        for text in ["getting token: exec: not found", "the server requires basic authentication",
                     "invalid bearer token", "secrets \"api-key\" not found", "https://127.0.0.1:6443/api?timeout=32s"] {
            XCTAssertEqual(KubectlMessage.readable(text), text)
        }
    }
}

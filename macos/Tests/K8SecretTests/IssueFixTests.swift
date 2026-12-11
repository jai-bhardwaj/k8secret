import XCTest
@testable import K8Secret

// MARK: - #7 · the feedback link opened GitHub with no title

/// GitHub will not create an issue without a title, and the app was prefilling
/// only the body. What people did was type the whole report into the title and
/// leave the body — with the diagnostics in it — empty. Issue #7 was itself
/// filed that way, which is how the bug got noticed.
final class FeedbackTitleTests: XCTestCase {

    private func title(_ s: String) -> String { FeedbackSheet.title(from: s) }

    func testAShortMessageIsTheTitleAsWritten() {
        XCTAssertEqual(title("Events tab shows nothing"), "Events tab shows nothing")
    }

    func testTheFirstLineIsTheTitleWhenThereAreSeveral() {
        let message = """
        Replica editor gets stuck

        Steps: open a deployment, type 5, press return, cancel the dialog.
        Now Apply does nothing at all.
        """
        XCTAssertEqual(title(message), "Replica editor gets stuck")
    }

    func testTheFirstSentenceIsTheTitleWhenItIsAllOneLine() {
        let message = "Port forward should let me set a path. Right now it always opens the root."
        XCTAssertEqual(title(message), "Port forward should let me set a path")
    }

    /// A full stop inside an abbreviation is not the end of a sentence, and
    /// cutting there would title the issue "e.g".
    func testItDoesNotCutAtAnEarlyAbbreviation() {
        XCTAssertEqual(title("e.g. the events tab is empty for me"),
                       "e.g. the events tab is empty for me")
    }

    func testALongTitleIsTrimmedOnAWordBoundary() {
        let message = "port forward in services should allow customization that would allow "
                    + "us to add a path to the forwarded port so it opens there by default"
        let result = title(message)
        XCTAssertLessThanOrEqual(result.count, 73, "too long for a title: \(result)")
        XCTAssertTrue(result.hasSuffix("…"), "a trimmed title should say so: \(result)")
        XCTAssertFalse(result.contains("  "), result)
        // Trimmed on a space, so the last word is whole.
        let body = result.dropLast()
        XCTAssertFalse(body.hasSuffix(" "), "trailing space before the ellipsis: \(result)")
    }

    func testAnEmptyMessageStillProducesAUsableTitle() {
        XCTAssertEqual(title("   \n  "), "Feedback")
    }

    /// The whole point: whatever the user typed still reaches the body, so
    /// summarising for the title never loses information.
    func testTitleIsDerivedNotSubstituted() {
        let message = "First line\n\nSecond paragraph with the real detail."
        XCTAssertEqual(title(message), "First line")
        XCTAssertNotEqual(title(message), message)
    }
}

// MARK: - #6 · a forwarded port should be able to land on a path

/// A forwarded port is rarely useful at its root — a dashboard lives at
/// /admin/queues — so every open landed on / and the user retyped the rest.
final class PortForwardPathTests: XCTestCase {

    func testAPlainPathGetsItsLeadingSlash() {
        XCTAssertEqual(PortForward.normalize("admin"), "/admin")
        XCTAssertEqual(PortForward.normalize("/admin"), "/admin")
    }

    func testEmptyAndRootMeanNoPath() {
        XCTAssertEqual(PortForward.normalize(""), "")
        XCTAssertEqual(PortForward.normalize("   "), "")
        XCTAssertEqual(PortForward.normalize("/"), "")
    }

    func testQueryStringsAndFragmentsSurvive() {
        XCTAssertEqual(PortForward.normalize("/admin/queues?state=failed"),
                       "/admin/queues?state=failed")
        XCTAssertEqual(PortForward.normalize("docs#section"), "/docs#section")
    }

    /// The one thing this must never do is send the browser somewhere other
    /// than the tunnel. A pasted absolute URL is refused, not repaired.
    func testAnAbsoluteURLIsRefusedRatherThanAppended() {
        XCTAssertEqual(PortForward.normalize("https://example.com/admin"), "")
        XCTAssertEqual(PortForward.normalize("//example.com/admin"), "")
    }

    func testSpacesAreEncodedSoTheURLStaysValid() {
        let result = PortForward.normalize("/my dashboard")
        XCTAssertFalse(result.contains(" "), result)
        XCTAssertTrue(result.hasPrefix("/"), result)
    }

    func testTheLocalURLCarriesThePath() {
        var pf = PortForward(context: "colima", namespace: "payments",
                             target: "svc/api", displayName: "api",
                             remotePort: 80, localPort: 18080)
        XCTAssertEqual(pf.localURL, "http://localhost:18080")

        pf.path = "admin/queues"
        XCTAssertEqual(pf.localURL, "http://localhost:18080/admin/queues")
    }

    /// Two forwards of the same-named service in different clusters are
    /// different targets — a path set on staging must not open on production.
    @MainActor
    func testPathsAreKeyedPerClusterAndNamespace() {
        let mgr = PortForwardManager.shared
        defer {
            mgr.setPath("", context: "staging", namespace: "web", target: "svc/api", remotePort: 80)
            mgr.setPath("", context: "prod", namespace: "web", target: "svc/api", remotePort: 80)
        }

        mgr.setPath("/staging-admin", context: "staging", namespace: "web",
                    target: "svc/api", remotePort: 80)

        XCTAssertEqual(mgr.savedPath(context: "staging", namespace: "web",
                                     target: "svc/api", remotePort: 80), "/staging-admin")
        XCTAssertEqual(mgr.savedPath(context: "prod", namespace: "web",
                                     target: "svc/api", remotePort: 80), "",
                       "a path set on one cluster must not leak into another")
    }

    @MainActor
    func testClearingAPathForgetsIt() {
        let mgr = PortForwardManager.shared
        mgr.setPath("/docs", context: "colima", namespace: "d", target: "svc/x", remotePort: 8080)
        XCTAssertEqual(mgr.savedPath(context: "colima", namespace: "d",
                                     target: "svc/x", remotePort: 8080), "/docs")
        mgr.setPath("  ", context: "colima", namespace: "d", target: "svc/x", remotePort: 8080)
        XCTAssertEqual(mgr.savedPath(context: "colima", namespace: "d",
                                     target: "svc/x", remotePort: 8080), "")
    }
}

// MARK: - #5 · the replica editor went permanently dead

/// The stepper armed `lastRequestedReplicas` before showing its confirmation and
/// only ever disarmed when the cluster reached that number. Cancel the dialog —
/// or have the scale refused — and the control stayed armed for that value, so
/// Apply silently did nothing for it, forever.
///
/// The view's own `@State` can't be reached from here; what these pin is the
/// plumbing the fix depends on, which is where the bug actually lived.
@MainActor
final class ConfirmationCancelTests: XCTestCase {

    func testCancellingRunsTheCancelHandler() {
        let state = AppState()
        var cancelled = false
        state.confirm(title: "Scale deployment", message: "from 1 to 9",
                      confirmLabel: "Scale", onCancel: { cancelled = true }) {}

        XCTAssertNotNil(state.confirmAction)
        state.cancelConfirmation()

        XCTAssertTrue(cancelled, "the caller must hear that its request was declined")
        XCTAssertNil(state.confirmAction)
    }

    func testConfirmingDoesNotRunTheCancelHandler() {
        let state = AppState()
        var cancelled = false
        state.confirm(title: "t", message: "m", confirmLabel: "Go",
                      onCancel: { cancelled = true }) {}

        // What the confirm button does: take the work, clear, run it.
        state.confirmAction = nil
        XCTAssertFalse(cancelled)
    }

    /// A second request while one is pending is dropped — and being dropped is
    /// itself an answer the caller has to hear, or it stays armed for a dialog
    /// that is never coming.
    func testADroppedDuplicateIsToldItWasDropped() {
        let state = AppState()
        state.confirm(title: "first", message: "m", confirmLabel: "Go") {}

        var secondCancelled = false
        state.confirm(title: "second", message: "m", confirmLabel: "Go",
                      onCancel: { secondCancelled = true }) {}

        XCTAssertTrue(secondCancelled, "the dropped request must be disarmed")
        XCTAssertEqual(state.confirmAction?.title, "first",
                       "the pending dialog must not be replaced")
    }

    func testCancellingWithNoHandlerIsHarmless() {
        let state = AppState()
        state.confirm(title: "t", message: "m", confirmLabel: "Go") {}
        state.cancelConfirmation()
        XCTAssertNil(state.confirmAction)
    }

    /// Scaling to a number the cluster already reports needs no confirmation and
    /// no dialog — the guard in the view returns early, and this pins that the
    /// no-confirmation path is genuinely reached rather than silently dialogged.
    func testAModestScaleDoesNotAskForConfirmation() {
        let state = AppState()
        let dep = K8sDeployment(id: "d/web", name: "web", namespace: "d",
                                replicas: 2, readyReplicas: 2, availableReplicas: 2,
                                updatedReplicas: 2, images: [], strategy: "RollingUpdate",
                                createdAt: Date(), labels: [:], conditions: [])
        state.requestScale(dep, to: 3)
        XCTAssertNil(state.confirmAction,
                     "a one-pod change in a non-production context should just happen")
    }
}

// MARK: - #5 (as reported) · editing state survived changing deployment

/// The replica editor's `@State` lives in a single `DeploymentDetailView`
/// instance — `dep` is read from `state.selectedDeployment` inside the body —
/// so selecting a different deployment does not give it fresh state. The only
/// reset was `.onChange(of: dep.replicas)`, and these pin why that was never
/// enough: the reset has to key on *which deployment*, not on its count.
final class DeploymentIdentityTests: XCTestCase {

    private func dep(_ ns: String, _ name: String, replicas: Int) -> K8sDeployment {
        K8sDeployment(id: "\(ns)/\(name)", name: name, namespace: ns,
                      replicas: replicas, readyReplicas: replicas,
                      availableReplicas: replicas, updatedReplicas: replicas,
                      images: [], strategy: "RollingUpdate", createdAt: Date(),
                      labels: [:], conditions: [])
    }

    /// The bug in one assertion. Two different deployments routinely have the
    /// same replica count — it is the single most common count there is — so a
    /// reset that watches the count never fired, and the value typed for one
    /// deployment stayed on screen for the next. Apply stayed enabled, and it
    /// would have scaled the newly selected deployment to it.
    func testTwoDeploymentsCanShareAReplicaCountButNeverAnIdentity() {
        let a = dep("payments", "api", replicas: 3)
        let b = dep("payments", "worker", replicas: 3)

        XCTAssertEqual(a.replicas, b.replicas,
                       "the count is not a reset trigger — this is the case that broke")
        XCTAssertNotEqual(a.id, b.id, "identity is, and must differ")
    }

    /// Same name in two namespaces is a real arrangement, and the editor must
    /// treat them as different deployments.
    func testTheSameNameInAnotherNamespaceIsADifferentDeployment() {
        XCTAssertNotEqual(dep("staging", "api", replicas: 2).id,
                          dep("production", "api", replicas: 2).id)
    }

    /// The other half of keying on identity: it must be stable, or the poll
    /// would reset the field every second while the user was typing into it.
    func testIdentityIsStableAcrossRefreshesAndScaling() {
        let before = dep("payments", "api", replicas: 3)
        let afterPoll = dep("payments", "api", replicas: 3)
        let afterScaling = dep("payments", "api", replicas: 9)

        XCTAssertEqual(before.id, afterPoll.id, "a refresh must not look like a new deployment")
        XCTAssertEqual(before.id, afterScaling.id,
                       "scaling changes the count, not which deployment this is")
    }

    /// A pod's identity carries the same guarantee, which is what lets the log
    /// pane clear a container choice that belongs to the pod you just left.
    func testPodIdentityDistinguishesPodsWithMatchingShape() {
        func pod(_ name: String) -> K8sPod {
            K8sPod(id: "d/\(name)", name: name, namespace: "d", phase: "Running",
                   readyCount: 1, totalCount: 1, restarts: 0, nodeName: "n1",
                   podIP: "10.0.0.1", hostIP: "10.0.0.2", createdAt: Date(),
                   labels: [:], containers: [], ownerKind: "ReplicaSet",
                   ownerName: "web")
        }
        XCTAssertNotEqual(pod("web-1").id, pod("web-2").id,
                          "two pods of the same deployment are still different pods")
    }
}

// MARK: - #10 · a retried port forward should come back on the same port

/// Retrying a forward — automatically after a disconnect, or with the Retry
/// button after a failure — picked a fresh random port, so every open tab,
/// bookmark and client pointed at the old one broke.
@MainActor
final class PortForwardRetryPortTests: XCTestCase {

    /// Holds a loopback port open, the way another process would.
    private final class Listener {
        let fd: Int32
        let port: Int

        init?() {
            // Work on a local descriptor and set the stored properties last:
            // the closures below can't capture `self` before init completes.
            let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            guard sock >= 0 else { return nil }
            var addr = sockaddr_in()
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = 0
            addr.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
            // `Darwin.` because the enclosing XCTestCase inherits NSObject's
            // bind(_:to:withKeyPath:options:), which hides the socket call here.
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0, listen(sock, 1) == 0 else { close(sock); return nil }
            var out = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &out) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(sock, $0, &len) }
            }
            guard named == 0 else { close(sock); return nil }
            fd = sock
            port = Int(UInt16(bigEndian: out.sin_port))
        }

        func stop() { close(fd) }
    }

    func testAPortSomeoneIsListeningOnIsNotFree() throws {
        let listener = try XCTUnwrap(Listener())
        XCTAssertFalse(PortForwardManager.isPortFree(listener.port))
        listener.stop()
        XCTAssertTrue(PortForwardManager.isPortFree(listener.port),
                      "a released port should be usable again straight away")
    }

    func testOutOfRangePortsAreNeverFree() {
        XCTAssertFalse(PortForwardManager.isPortFree(0))
        XCTAssertFalse(PortForwardManager.isPortFree(70000))
    }

    func testARetryReusesThePreviousPortWhenItIsStillFree() throws {
        let mgr = PortForwardManager.shared
        let listener = try XCTUnwrap(Listener())
        let port = listener.port
        listener.stop()

        mgr.rememberPort(port, context: "colima", namespace: "jobs",
                         target: "svc/dashboard", remotePort: 3000)

        XCTAssertEqual(mgr.preferredLocalPort(context: "colima", namespace: "jobs",
                                              target: "svc/dashboard", remotePort: 3000),
                       port)
    }

    /// Reusing a port something else has taken would make the retry fail for
    /// a reason that has nothing to do with the original disconnect.
    func testARetryMovesOnWhenThePreviousPortHasBeenTaken() throws {
        let mgr = PortForwardManager.shared
        let listener = try XCTUnwrap(Listener())
        defer { listener.stop() }

        mgr.rememberPort(listener.port, context: "colima", namespace: "jobs",
                         target: "svc/busy", remotePort: 3000)

        let chosen = mgr.preferredLocalPort(context: "colima", namespace: "jobs",
                                            target: "svc/busy", remotePort: 3000)
        XCTAssertNotEqual(chosen, listener.port)
        XCTAssertGreaterThan(chosen, 0)
    }

    /// The remembered port is per target: forwarding another service, or the
    /// same one in another cluster, must not inherit it.
    func testTheRememberedPortBelongsToOneTarget() throws {
        let mgr = PortForwardManager.shared
        let listener = try XCTUnwrap(Listener())
        let port = listener.port
        listener.stop()

        mgr.rememberPort(port, context: "staging", namespace: "web",
                         target: "svc/api", remotePort: 80)

        XCTAssertNotEqual(mgr.preferredLocalPort(context: "prod", namespace: "web",
                                                 target: "svc/api", remotePort: 80),
                          port)
    }
}

// MARK: - #8 · the ⌘K palette should forgive typos

final class PaletteFuzzyMatchTests: XCTestCase {

    private func matches(_ query: String, _ name: String) -> Bool {
        FuzzyMatch.score(query, in: name) != nil
    }

    func testTyposStillFindTheResource() {
        XCTAssertTrue(matches("paymnets", "payments-api"))    // swapped letters
        XCTAssertTrue(matches("api-gatway", "api-gateway"))  // dropped letter
        XCTAssertTrue(matches("redsi", "redis-master"))      // swap at the end
        XCTAssertTrue(matches("postgras", "postgres-0"))     // wrong letter
    }

    func testLettersInOrderMatch() {
        XCTAssertTrue(matches("pmtapi", "payments-api"))
    }

    func testUnrelatedNamesDoNotMatch() {
        XCTAssertFalse(matches("payments", "nginx-ingress"))
        XCTAssertFalse(matches("redis", "kafka-broker"))
    }

    func testShortQueriesAreNotTypoTolerant() {
        // One edit from three letters matches nearly anything.
        XCTAssertFalse(matches("xyz", "api"))
        XCTAssertFalse(matches("dbz", "web"))
    }

    func testCaseIsIgnored() {
        XCTAssertTrue(matches("payments", "Payments-API"))
    }

    func testEmptyQueryMatchesEverything() {
        XCTAssertEqual(FuzzyMatch.score("", in: "anything"), 0)
    }

    func testLiteralMatchesOutrankTypoMatches() {
        func score(_ name: String) -> Int { FuzzyMatch.score("payments", in: name) ?? -1 }
        XCTAssertGreaterThan(score("payments"), score("payments-api"))       // exact > prefix
        XCTAssertGreaterThan(score("payments-api"), score("legacy-payments")) // prefix > word
        XCTAssertGreaterThan(score("legacy-payments"), score("xpayments"))    // word > substring
        XCTAssertGreaterThan(score("xpayments"), score("p-a-y-m-e-n-t-s"))    // substring > in-order
        XCTAssertGreaterThan(score("p-a-y-m-e-n-t-s"), score("paymnets"))     // in-order > typo
        XCTAssertGreaterThan(score("paymnets"), -1)
    }

    func testFewerTyposRankHigher() {
        let one = FuzzyMatch.score("kubernetes", in: "kubernetis")!
        let two = FuzzyMatch.score("kubernetes", in: "kubernotis")!
        XCTAssertGreaterThan(one, two)
    }
}

// MARK: - #11 · starred namespaces and resources stay at the top of their lists

@MainActor
final class FavouritesTests: XCTestCase {
    private let context = "favourites-test-\(UUID().uuidString)"

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: Favourites.defaultsKey(for: context))
        super.tearDown()
    }

    private func secret(_ name: String, in namespace: String = "default") -> K8sSecret {
        K8sSecret(id: "\(namespace)/\(name)", name: name, namespace: namespace,
                  type: "Opaque", createdAt: Date())
    }

    func testTogglingStarsAndUnstars() {
        var f = Favourites()
        f.toggle(.secret, namespace: "default", name: "db")
        XCTAssertTrue(f.contains(.secret, namespace: "default", name: "db"))
        f.toggle(.secret, namespace: "default", name: "db")
        XCTAssertFalse(f.contains(.secret, namespace: "default", name: "db"))
    }

    func testAStarBelongsToOneKindAndNamespace() {
        var f = Favourites()
        f.toggle(.secret, namespace: "staging", name: "api")
        XCTAssertFalse(f.contains(.secret, namespace: "prod", name: "api"))
        XCTAssertFalse(f.contains(.configmap, namespace: "staging", name: "api"))
    }

    func testStarredItemsComeFirstAndKeepTheirOrder() {
        var f = Favourites()
        f.toggle(.namespace, namespace: "", name: "payments")
        f.toggle(.namespace, namespace: "", name: "auth")
        let names = ["auth-old", "payments", "default", "auth", "kube-system"]
        let pinned = f.pinned(names, .namespace, namespace: { _ in "" }, name: { $0 })
        XCTAssertEqual(pinned, ["payments", "auth", "auth-old", "default", "kube-system"])
    }

    func testStarsAreSavedPerCluster() {
        let defaults = UserDefaults(suiteName: "favourites-tests-\(UUID().uuidString)")!
        var f = Favourites()
        f.toggle(.deployment, namespace: "web", name: "frontend")
        f.save(for: "prod", to: defaults)
        XCTAssertEqual(Favourites.load(for: "prod", from: defaults), f)
        XCTAssertEqual(Favourites.load(for: "staging", from: defaults), Favourites())

        f.toggle(.deployment, namespace: "web", name: "frontend")
        f.save(for: "prod", to: defaults)
        XCTAssertNil(defaults.object(forKey: Favourites.defaultsKey(for: "prod")),
                     "unstarring the last item clears the saved list")
    }

    func testStarredSecretsArePinnedEvenWhileFiltering() {
        let s = AppState()
        s.context = context
        s.secrets = [secret("api-key"), secret("db-password"), secret("api-token")]
        s.toggleFavourite(.secret, namespace: "default", name: "api-token")

        XCTAssertEqual(s.filteredSecrets.map(\.name), ["api-token", "api-key", "db-password"])
        s.secretSearch = "api"
        XCTAssertEqual(s.filteredSecrets.map(\.name), ["api-token", "api-key"])
    }

    func testStarsFollowTheContext() {
        let s = AppState()
        s.context = context
        s.toggleFavourite(.namespace, name: "payments")
        s.context = context + "-other"
        XCTAssertFalse(s.isFavourite(.namespace, name: "payments"))
        s.context = context
        XCTAssertTrue(s.isFavourite(.namespace, name: "payments"))
    }
}

// MARK: - #4 · the namespace picker says what it is and what is selected

@MainActor
final class NamespaceScopeNameTests: XCTestCase {
    func testAllNamespacesIsSpelledOut() {
        let s = AppState()
        s.allNamespaces = true
        XCTAssertEqual(s.namespaceScopeName, "All namespaces")
    }

    func testASingleNamespaceShowsItsName() {
        let s = AppState()
        s.allNamespaces = false
        s.selectedNamespace = K8sNamespace(id: "payments", name: "payments", status: "Active")
        XCTAssertEqual(s.namespaceScopeName, "payments")
    }
}

// MARK: - #9 · open a shell in a pod

final class PodShellTests: XCTestCase {
    private func run(_ script: String) throws -> [String] {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("podshell-\(UUID().uuidString).command")
        try script.replacingOccurrences(of: "\nclear\n", with: "\n")
            .write(to: file, atomically: true, encoding: .utf8)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [file.path]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "the script should delete itself")
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return text.components(separatedBy: "\n").filter { !$0.isEmpty }.dropFirst().map { $0 }
    }

    func testExecTargetsTheRightClusterNamespacePodAndContainer() throws {
        let script = PodShell.script(kubectl: "KUBECTL", kubeconfig: "/k", context: "prod",
                                     namespace: "payments", pod: "api-7d9f", container: "app")
        XCTAssertTrue(script.contains("'exec' '-it' '--context' 'prod' '-n' 'payments' 'api-7d9f' '-c' 'app' '--' 'sh' '-c'"))
    }

    func testWithoutAContainerKubectlPicksTheDefault() {
        let script = PodShell.script(kubectl: "k", kubeconfig: "/k", context: "c",
                                     namespace: "n", pod: "p", container: nil)
        XCTAssertTrue(script.contains("'p' '--' 'sh' '-c'"))
    }

    func testTheShellUsesTheAppsKubeconfigNotTheProfiles() throws {
        // Terminal's profile may export its own KUBECONFIG; the script must win.
        let script = PodShell.script(kubectl: "/usr/bin/printenv", kubeconfig: "/app/config",
                                     context: "c", namespace: "n", pod: "p", container: nil)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("podshell-env-\(UUID().uuidString).command")
        try script.replacingOccurrences(of: "\nclear\n", with: "\n")
            .replacingOccurrences(of: "'/usr/bin/printenv' 'exec'", with: "printenv KUBECONFIG; : 'exec'")
            .write(to: file, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [file.path]
        p.environment = ["KUBECONFIG": "/profile/config", "PATH": "/usr/bin:/bin"]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        let lines = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("/app/config"))
        XCTAssertFalse(lines.contains("/profile/config"))
    }

    func testTheAppsKubeconfigIsCarriedOver() {
        let script = PodShell.script(kubectl: "k", kubeconfig: "/a/one:/b/two", context: "c",
                                     namespace: "n", pod: "p", container: nil)
        XCTAssertTrue(script.contains("export KUBECONFIG='/a/one:/b/two'"))
    }

    func testHostileNamesReachKubectlIntact() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("podshell-bin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // A stand-in kubectl that prints one argument per line, so the test sees
        // exactly the argv Terminal would hand the real one.
        let fake = dir.appendingPathComponent("kubectl")
        try "#!/bin/sh\nfor a in \"$@\"; do printf '%s\\n' \"$a\"; done\n"
            .write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)

        let context = "it's $(touch /tmp/pwned) `id`; rm -rf ~"
        let args = try run(PodShell.script(kubectl: fake.path, kubeconfig: "/k", context: context,
                                           namespace: "n s", pod: "p", container: "c"))
        XCTAssertEqual(args, ["exec", "-it", "--context", context, "-n", "n s", "p", "-c", "c",
                              "--", "sh", "-c", PodShell.remoteShell])
    }
}

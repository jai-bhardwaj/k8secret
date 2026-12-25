import XCTest
@testable import K8Secret

/// A request belongs to the cluster it was made for, and the window names the
/// cluster it works in (faults 1, 2, 5 and 10 of 26 December 2026).
@MainActor
final class ClusterSwitchTests: FakeClusterTestCase {

    // MARK: - 1. A change must not follow the user to another cluster

    func testAChangeIsNotRepeatedInTheClusterSwitchedTo() async throws {
        let staging = try fake { method, path in
            method == "GET" ? FakeCluster.openCluster(method, path) : .silence
        }
        let production = try fake()
        try useContexts([("staging", staging.server, nil), ("production", production.server, nil)])
        let client = K8sClient()
        _ = try await client.connect(context: "staging")

        let scale = Task { try await client.scaleDeployment(namespace: "shop", name: "web", replicas: 0) }
        try await eventually("the change to reach staging") { staging.writes.count == 1 }
        _ = try await client.connect(context: "production")

        do {
            try await scale.value
            XCTFail("an unanswered change must not be reported as made")
        } catch {
            XCTAssertEqual(error.localizedDescription,
                           "You switched cluster; check whether the change was made.")
        }
        XCTAssertEqual(production.writes.count, 0, "production received a change meant for staging")
        XCTAssertEqual(staging.writes.count, 1)
    }

    func testAChangeWaitingToTryAgainIsNotSentAfterASwitch() async throws {
        let staging = try fake { method, path in
            method == "GET" ? FakeCluster.openCluster(method, path) : .json(503, ["message": "busy"])
        }
        let production = try fake()
        try useContexts([("staging", staging.server, nil), ("production", production.server, nil)])
        let client = K8sClient()
        _ = try await client.connect(context: "staging")

        let restart = Task { try await client.restartDeployment(namespace: "shop", name: "web") }
        try await eventually("the first try") { staging.writes.count == 1 }
        _ = try await client.connect(context: "production")

        _ = try? await restart.value
        XCTAssertEqual(production.writes.count, 0)
    }

    /// The editor's question is answered after the window has moved on.
    func testAYAMLApplyIsNotSentToTheClusterSwitchedTo() async throws {
        let object: [String: Any] = ["apiVersion": "v1", "kind": "Secret",
                                     "metadata": ["name": "app", "namespace": "shop"], "data": ["A": "YQ=="]]
        func cluster() throws -> FakeCluster {
            try fake { method, path in
                path.hasSuffix("/secrets/app") ? .json(200, object) : FakeCluster.openCluster(method, path)
            }
        }
        let staging = try cluster(), production = try cluster()
        try useContexts([("staging", staging.server, nil), ("production", production.server, nil)])
        let state = AppState(initialContext: "staging")
        await state.connect()
        XCTAssertEqual(state.connectionState, .connected)

        await state.loadRawYAML(apiPath: "/api/v1/namespaces/shop/secrets/app")
        state.showYAMLEditor = true
        let edited = state.rawYAML.replacingOccurrences(of: "YQ==", with: "Yg==")
        XCTAssertNotEqual(edited, state.rawYAML)
        state.requestApplyRawYAML(text: edited)
        let question = try XCTUnwrap(state.confirmAction)

        await state.switchContext("production")
        XCTAssertEqual(state.connectionState, .connected)
        XCTAssertFalse(state.showYAMLEditor)
        XCTAssertNil(state.confirmAction)
        await question.action()
        let applied = await state.applyRawYAML(edited)
        XCTAssertFalse(applied)
        XCTAssertEqual(production.writes.count, 0)
        XCTAssertEqual(staging.writes.count, 0)

        // Back where it belongs, it does go through.
        await state.switchContext("staging")
        await state.loadRawYAML(apiPath: "/api/v1/namespaces/shop/secrets/app")
        XCTAssertEqual(state.yamlDraft?.text, edited)
        _ = await state.applyRawYAML(edited)
        XCTAssertEqual(staging.writes.count, 1)
        XCTAssertEqual(production.writes.count, 0)
    }

    func testRunNowDoesNotStartAJobReadInAnotherCluster() async throws {
        let cronJob: [String: Any] = ["metadata": ["name": "bill"], "spec": ["jobTemplate": ["spec": [:] as [String: Any]]]]
        let staging = try fake { method, path in
            path.hasSuffix("/cronjobs/bill") ? .late(0.4, cronJob) : FakeCluster.openCluster(method, path)
        }
        let production = try fake { method, path in
            path.hasSuffix("/cronjobs/bill") ? .json(200, cronJob) : FakeCluster.openCluster(method, path)
        }
        try useContexts([("staging", staging.server, nil), ("production", production.server, nil)])
        let client = K8sClient()
        _ = try await client.connect(context: "staging")

        let run = Task { try await client.triggerCronJob(namespace: "shop", name: "bill") }
        try await eventually("the cronjob to be read") { staging.paths.contains { $0.hasSuffix("/cronjobs/bill") } }
        _ = try await client.connect(context: "production")

        _ = try? await run.value
        XCTAssertEqual(production.writes.count, 0)
    }

    func testAFailedSwitchLeavesTheOldCluster() async throws {
        let staging = try fake()
        try useContexts([("staging", staging.server, nil)])
        let client = K8sClient()
        _ = try await client.connect(context: "staging")

        _ = try? await client.connect(context: "gone")
        _ = try? await client.scaleDeployment(namespace: "shop", name: "web", replicas: 0)

        XCTAssertEqual(staging.writes.count, 0, "the window no longer names staging")
    }

    func testAnOpenQuestionIsWithdrawnBySwitching() async throws {
        let a = try fake(), b = try fake()
        try useContexts([("a", a.server, nil), ("b", b.server, nil)])
        let state = AppState(initialContext: "a")
        await state.connect()
        state.confirm(title: "Delete pod?", message: "", confirmLabel: "Delete") {}

        await state.switchContext("b")
        XCTAssertNil(state.confirmAction, "asked about a, it must not be answered in b")
    }

    // MARK: - 2. The name on the window

    func testTheWindowNamesTheLastClusterPicked() async throws {
        let slow = try fake { method, path in
            path == "/api/v1/namespaces" ? .late(0.6, FakeCluster.namespaces("only-in-a"))
                : FakeCluster.openCluster(method, path)
        }
        let quick = try fake()
        try useContexts([("a", slow.server, nil), ("b", quick.server, nil)])
        let state = AppState()

        let first = Task { await state.switchContext("a") }
        try await eventually("a to be asked") { !slow.requests.isEmpty }
        await state.switchContext("b")
        await first.value
        try await Task.sleep(for: .seconds(1))

        XCTAssertEqual(state.context, "b")
        XCTAssertEqual(state.connectionState, .connected)
        XCTAssertEqual(state.namespaces.map(\.name), ["default", "shop"])
        XCTAssertEqual(UserDefaults.standard.string(forKey: Self.lastContextKey), "b")
        XCTAssertEqual(Set(quick.requests.map(\.authorization)), ["Bearer token-b"],
                       "a's login must never reach b")
    }

    func testAnOldClusterFailingLateDoesNotDisconnectTheNewOne() async throws {
        let slow = try fake { _, _ in .silence }
        let quick = try fake()
        try useContexts([("a", slow.server, nil), ("b", quick.server, nil)])
        let state = AppState()

        let first = Task { await state.switchContext("a") }
        try await eventually("a to be asked") { !slow.requests.isEmpty }
        await state.switchContext("b")
        await first.value

        XCTAssertEqual(state.context, "b")
        XCTAssertEqual(state.connectionState, .connected)
    }

    func testSwitchingWhileShowingAllNamespacesLoadsTheOpenList() async throws {
        let a = try fake()
        let b = try fake { method, path in
            path == "/apis/apps/v1/deployments"
                ? .json(200, FakeCluster.list([FakeCluster.deployment("web", in: "shop")]))
                : FakeCluster.openCluster(method, path)
        }
        try useContexts([("a", a.server, nil), ("b", b.server, nil)])
        let state = AppState(initialContext: "a")
        await state.connect()
        await state.selectDestination(.resource(.deployments))
        XCTAssertTrue(state.allNamespaces)

        await state.switchContext("b")
        XCTAssertEqual(state.deployments.map(\.name), ["web"])
    }

    // MARK: - 5. Run now

    func testRunNowIsSentOnceWhenTheAnswerIsLost() async throws {
        let cluster = try fake { method, path in
            if method == "POST" { return .hangUp }
            if path.hasSuffix("/cronjobs/bill") {
                return .json(200, ["metadata": ["name": "bill"], "spec": ["jobTemplate": ["spec": [:] as [String: Any]]]])
            }
            return FakeCluster.openCluster(method, path)
        }
        try useContexts([("a", cluster.server, nil)])
        let client = K8sClient()
        _ = try await client.connect()

        do {
            _ = try await client.triggerCronJob(namespace: "shop", name: "bill")
            XCTFail("a lost answer is not a started job")
        } catch {
            XCTAssertEqual(error.localizedDescription, "No answer; check the jobs list before trying again.")
        }
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(cluster.writes.count, 1, "each try starts another job")
    }

    // MARK: - 10. A cluster that is gone

    func testARememberedClusterThatIsGoneIsNotReplaced() async throws {
        let other = try fake()
        try useContexts([("other", other.server, nil)])
        UserDefaults.standard.set("removed", forKey: Self.lastContextKey)

        let state = AppState()
        await state.connect()

        XCTAssertEqual(other.requests.count, 0, "nobody asked for this cluster")
        guard case .disconnected(let message) = state.connectionState else {
            return XCTFail("expected to stay disconnected, got \(state.connectionState)")
        }
        XCTAssertTrue(message.contains("removed"), message)
        XCTAssertEqual(state.missingContext, "removed", "asked as a question, not shown as a failure")
        XCTAssertEqual(state.availableContexts, ["other"], "the user still gets the choice")

        await state.connect()   // Retry
        XCTAssertEqual(other.requests.count, 0)
        await state.switchContext("other")
        XCTAssertEqual(state.connectionState, .connected)
        XCTAssertNil(state.missingContext)
    }

    func testAFileWhoseCurrentClusterIsGoneIsNotReplaced() async throws {
        let other = try fake()
        try useContexts([("other", other.server, nil)], current: "removed")
        _ = try? await K8sClient().connect()
        XCTAssertEqual(other.requests.count, 0)
    }

    func testALogWindowForAClusterThatIsGoneDoesNotConnect() async throws {
        let other = try fake()
        try useContexts([("other", other.server, nil)])
        let logs = LogStreamState(id: LogStreamID(context: "removed", namespace: "shop", pod: "web-1", container: ""))
        await logs.start()

        XCTAssertEqual(other.requests.count, 0)
        XCTAssertTrue(logs.error?.contains("removed") ?? false)
        logs.stop()
    }

    func testRetryStaysWithThisWindowsCluster() async throws {
        var up = false
        let mine = try fake { method, path in up ? FakeCluster.openCluster(method, path) : .json(401, [:]) }
        let other = try fake()
        try useContexts([("other", other.server, nil), ("mine", mine.server, nil)])
        UserDefaults.standard.set("other", forKey: Self.lastContextKey)

        let state = AppState(initialContext: "mine")
        await state.connect()
        up = true
        await state.connect()   // Retry

        XCTAssertEqual(state.context, "mine")
        XCTAssertEqual(state.connectionState, .connected)
        XCTAssertEqual(other.requests.count, 0)
    }
}

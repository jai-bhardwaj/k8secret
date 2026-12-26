import SwiftUI
import XCTest
@testable import K8Secret

/// An account that may work in one namespace but not list them all.
@MainActor
final class LimitedRightsTests: FakeClusterTestCase {

    /// Answers inside the named namespaces only; everything cluster-wide is 403.
    private func limited(to allowed: String...) throws -> FakeCluster {
        try fake { method, path in
            if path == "/version" { return FakeCluster.openCluster(method, path) }
            for ns in allowed where path.contains("/namespaces/\(ns)/") {
                if path.hasSuffix("/deployments") {
                    return .json(200, FakeCluster.list([FakeCluster.deployment("web-\(ns)", in: ns)]))
                }
                if path.hasSuffix("/events") {
                    return .json(200, FakeCluster.list([["metadata": ["name": "e-\(ns)"], "reason": "Started"]]))
                }
                return .json(200, FakeCluster.list())
            }
            return FakeCluster.forbidden
        }
    }

    /// Everything asked for that is neither inside a namespace nor harmless.
    /// The one namespace-list request is how the app learns it is refused.
    private func clusterWide(_ cluster: FakeCluster) -> [String] {
        var paths = cluster.paths.filter { !$0.contains("/namespaces/") && $0 != "/version" && !$0.hasSuffix("/nodes") }
        if let first = paths.firstIndex(of: "/api/v1/namespaces") { paths.remove(at: first) }
        return paths
    }

    func testConnectsInTheNamespaceOfTheContext() async throws {
        let full = try fake()
        let cluster = try limited(to: "shop")
        // Not the file's current context: its namespace must still be the one used.
        try useContexts([("full", full.server, "wrong"), ("limited", cluster.server, "shop")])
        let state = AppState(initialContext: "limited")
        await state.connect()

        XCTAssertEqual(state.connectionState, .connected)
        XCTAssertTrue(state.namespaceListRefused)
        XCTAssertEqual(state.namespaceScopeName, "shop")
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-shop"])
        XCTAssertTrue(state.overviewHealthKnown)
    }

    /// A cluster also answers 403 to somebody it doesn't know at all. The name
    /// in the answer is the difference between a limited login and none.
    func testARefusedLoginIsNotALimitedOne() async throws {
        for (user, connects) in [("ada", true), ("system:anonymous", false)] {
            let cluster = try fake { method, path in
                path == "/version" ? FakeCluster.openCluster(method, path) : .json(403, [
                    "kind": "Status", "code": 403, "reason": "Forbidden",
                    "message": "namespaces is forbidden: User \"\(user)\" cannot list resource \"namespaces\"",
                ])
            }
            try useContexts([("one", cluster.server, "shop")])
            let client = K8sClient()
            do {
                _ = try await client.connect(context: "one")
                XCTAssertTrue(connects, user)
                let refused = await client.namespaceListRefused
                XCTAssertTrue(refused)
            } catch {
                XCTAssertFalse(connects, "\(user): \(error)")
                XCTAssertTrue(error.localizedDescription.contains("did not accept your login"), "\(error)")
                let refused = await client.namespaceListRefused
                XCTAssertFalse(refused)
            }
        }
    }

    /// "No Deployments" is a claim about the namespace; a refused list is not.
    func testARefusedListIsNotShownAsEmpty() async throws {
        let cluster = try fake { method, path in
            path == "/version" || path.hasSuffix("/namespaces/shop/secrets")
                ? FakeCluster.openCluster(method, path) : FakeCluster.forbidden
        }
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        XCTAssertNil(state.toastMessage, "the preselected list is not on screen, so its failure is not news")

        for type in ResourceType.allCases {
            await state.selectDestination(.resource(type))
            await state.loadResourcesForCurrentType(restartWatch: false)
            if type == .secrets {
                XCTAssertNil(state.listFailure(for: type))
                XCTAssertEqual(state.listSubtitle(for: type), "0 in shop")
            } else {
                XCTAssertEqual(state.listFailure(for: type), "permission denied (403)", type.rawValue)
                XCTAssertEqual(state.listSubtitle(for: type), "not readable in shop", type.rawValue)
                XCTAssertNil(state.sidebarCount(for: type), type.rawValue)
            }
            XCTAssertNil(state.toastMessage, "the pane says it already")
        }
        state.stopDestinationPolling()
        state.stopMetricsPolling()
    }

    /// Rows of the namespace just left must not stand under the next one's name.
    func testRowsOfAReadableNamespaceDoNotStayInARefusedOne() async throws {
        let cluster = try limited(to: "shop")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        await state.selectDestination(.resource(.deployments))
        await state.loadResourcesForCurrentType(restartWatch: false)
        XCTAssertEqual(state.deployments.map(\.name), ["web-shop"])

        await state.openNamespace(named: "bank")
        XCTAssertEqual(state.deployments.count, 0)
        XCTAssertEqual(state.listFailure(for: .deployments), "permission denied (403)")
        await state.openNamespace(named: "shop")
        XCTAssertNil(state.listFailure(for: .deployments))
        XCTAssertEqual(state.deployments.map(\.name), ["web-shop"])
        state.stopDestinationPolling()
        state.stopMetricsPolling()
    }

    /// A refresh that fails keeps the rows, and says so in words, not JSON.
    func testAFailedRefreshKeepsTheRowsAndSaysSo() async throws {
        nonisolated(unsafe) var broken = false
        let cluster = try fake { method, path in
            path.hasSuffix("/deployments") && broken ? FakeCluster.forbidden
                : path.hasSuffix("/deployments") ? .json(200, FakeCluster.list([FakeCluster.deployment("web", in: "shop")]))
                : FakeCluster.openCluster(method, path)
        }
        try useContexts([("open", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        await state.selectDestination(.resource(.deployments))
        await state.loadResourcesForCurrentType(restartWatch: false)
        broken = true
        await state.loadResourcesForCurrentType(restartWatch: false)
        XCTAssertEqual(state.deployments.map(\.name), ["web"])
        XCTAssertNil(state.listFailure(for: .deployments))
        XCTAssertEqual(state.toastMessage,
                       "Couldn't refresh Deployments: permission denied (403). This is the last list that was read.")
        let status = #"{"kind":"Status","apiVersion":"v1","message":"pods is forbidden"}"#
        XCTAssertEqual(K8sError.requestFailed(403, status).localizedDescription, "HTTP 403: pods is forbidden")
        XCTAssertEqual(K8sError.requestFailed(502, "Bad gateway").localizedDescription, "HTTP 502: Bad gateway")
        state.stopDestinationPolling()
        state.stopMetricsPolling()
    }

    /// After one jump, ⌘K found neither deployments nor pods until Overview was opened.
    func testAJumpFromThePaletteKeepsWhatThePaletteSearches() async throws {
        let cluster = try limited(to: "shop", "billing")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-shop"])

        await CommandPaletteView.jump(state, ns: "shop", type: .services) {}
        XCTAssertEqual(state.selectedResourceType, .services)
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-shop"])

        // Another namespace does empty them; opening ⌘K there reads its own.
        await state.openNamespace(named: "billing")
        XCTAssertEqual(state.overviewDeployments, [])
        let stamp = state.lastUpdated
        await state.loadOverview()
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-billing"])
        XCTAssertEqual(state.lastUpdated, stamp, "the open list was not read again")
        state.stopDestinationPolling()
        state.stopMetricsPolling()
    }

    /// Every deployment said "no usage", also where the cluster measures it.
    func testDeploymentsShowWhatTheirPodsUse() async throws {
        func pod(_ name: String, _ ns: String) -> [String: Any] {
            ["metadata": ["name": name, "namespace": ns, "ownerReferences": [["kind": "ReplicaSet", "name": "web-abc"]]],
             "spec": ["containers": [["name": "web"]]], "status": ["phase": "Running"]]
        }
        func reading(_ name: String, _ ns: String, _ cpu: String) -> [String: Any] {
            ["metadata": ["name": name, "namespace": ns], "containers": [["name": "web", "usage": ["cpu": cpu, "memory": "10Mi"]]]]
        }
        nonisolated(unsafe) var measured = true
        let cluster = try fake { method, path in
            if path == "/apis/metrics.k8s.io/v1beta1/pods" {
                // The same pod name in two namespaces, as "db-0" often is.
                return measured ? .json(200, FakeCluster.list([reading("web-abc-1", "shop", "20m"), reading("web-abc-2", "shop", "5m"),
                                                               reading("web-abc-1", "bank", "700m")])) : FakeCluster.forbidden
            }
            if path.hasSuffix("/pods") {
                return .json(200, FakeCluster.list([pod("web-abc-1", "shop"), pod("web-abc-2", "shop"), pod("web-abc-1", "bank")]))
            }
            if path.hasSuffix("/deployments") {
                return .json(200, FakeCluster.list([FakeCluster.deployment("web", in: "shop"), FakeCluster.deployment("web", in: "bank")]))
            }
            return FakeCluster.openCluster(method, path)
        }
        try useContexts([("open", cluster.server, nil)])
        let state = AppState()
        await state.connect()
        await state.selectDestination(.resource(.deployments))
        XCTAssertEqual(state.deployments.count, 2)
        let used = Dictionary(uniqueKeysWithValues: state.deployments.map { ($0.namespace, state.aggregateMetrics(of: $0)) })
        XCTAssertEqual(used["shop"]??.cpu, "25m")
        XCTAssertEqual(used["shop"]??.mem, "20Mi")
        XCTAssertEqual(used["bank"]??.cpu, "700m")

        measured = false
        await state.refreshCurrentResource()
        XCTAssertNil(state.aggregateMetrics(of: state.deployments[0]), "an old figure is not shown as today's")
        XCTAssertNil(state.toastMessage, "a cluster that doesn't measure is no fault")
        state.stopMetricsPolling()
        state.stopDestinationPolling()
    }

    /// "Reconnecting…" stood on every screen for ever after one refused pod list.
    func testARefusedPodListDoesNotClaimToReconnect() async throws {
        nonisolated(unsafe) var refused = true
        let cluster = try fake { method, path in
            path.hasSuffix("/pods") && refused ? FakeCluster.forbidden : FakeCluster.openCluster(method, path)
        }
        cluster.refusesWatch = true
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        await state.selectNamespaceScope(all: false)
        await state.selectDestination(.resource(.pods))
        try await eventually("the watch gives up") { state.liveUpdatesRefused }
        XCTAssertEqual(state.liveUpdatesProblem, "Not updating")
        let asked = cluster.paths.filter { $0.hasSuffix("/pods") }.count
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertEqual(cluster.paths.filter { $0.hasSuffix("/pods") }.count, asked, "a refusal is not asked again")

        let before = Date()
        await state.selectDestination(.resource(.secrets))
        XCTAssertNil(state.liveUpdatesProblem)
        XCTAssertGreaterThan(try XCTUnwrap(state.lastUpdated), before)

        // Rights given meanwhile: a refresh is enough to start again. This
        // login may list but not watch, which is no fault to report either.
        await state.selectDestination(.resource(.pods))
        try await eventually("refused again") { state.liveUpdatesRefused }
        refused = false
        await state.refreshCurrentResource()
        XCTAssertNil(state.listFailure(for: .pods))
        let listed = cluster.paths.filter { $0.hasSuffix("/pods") }.count
        try await eventually("it tries to watch") {
            cluster.paths.filter { $0.hasSuffix("/pods") }.count >= listed + 2 }
        let settled = cluster.paths.filter { $0.hasSuffix("/pods") }.count
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertNil(state.liveUpdatesProblem)
        XCTAssertEqual(cluster.paths.filter { $0.hasSuffix("/pods") }.count, settled, "one list every ten seconds")
        state.stopMetricsPolling()
        state.stopDestinationPolling()
    }

    /// The API puts the reason at the end, which three lines cut off.
    func testALongErrorIsShownToItsEnd() {
        let message = "Failed to apply YAML — your edits are still in the editor. HTTP 403: secrets \"payment-provider-credentials\" is forbidden: User \"system:serviceaccount:payments:limited-login\" cannot update resource \"secrets\" in API group \"\" in the namespace \"payments\""
        func size(_ message: String, error: Bool) -> CGSize {
            NSHostingController(rootView: ToastView(message: message, isError: error, onClose: {}))
                .sizeThatFits(in: CGSize(width: 360, height: 1000))
        }
        let line = size("Saved", error: true).height
        XCTAssertGreaterThan(size(message, error: true).height, line + 5 * 14, "six lines or more")
        XCTAssertLessThan(size(message, error: false).height, line + 3 * 16)
        if let out = ProcessInfo.processInfo.environment["TOAST_PNG"] {
            let view = NSHostingView(rootView: VStack(alignment: .trailing, spacing: 20) {
                ToastView(message: message, isError: true, onClose: {})
                ToastView(message: "Created configmap web", isError: false)
            }.padding(20))
            view.frame = NSRect(x: 0, y: 0, width: 440, height: 260)
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        }
    }

    func testUsesDefaultWhenTheContextNamesNoNamespace() async throws {
        let cluster = try limited(to: "default")
        try useContexts([("limited", cluster.server, nil)])
        let state = AppState()
        await state.connect()

        XCTAssertEqual(state.namespaceScopeName, "default")
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-default"])
    }

    func testEveryScreenKeepsToTheOneNamespace() async throws {
        let cluster = try limited(to: "shop")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()

        for type in ResourceType.allCases { await state.selectDestination(.resource(type)) }
        await state.selectDestination(.events)
        XCTAssertEqual(state.clusterEvents.map(\.id), ["e-shop"])
        await state.selectDestination(.overview)
        await state.loadNamespacePodCounts()
        await state.loadSidebarCounts()
        await state.selectNamespaceScope(all: true)
        XCTAssertFalse(state.allNamespaces, "there is no all-namespaces view to go to")
        state.stopDestinationPolling()
        state.stopMetricsPolling()

        XCTAssertEqual(clusterWide(cluster), [], "these can only fail")
        XCTAssertEqual(cluster.paths.filter { $0.hasSuffix("/nodes") }.count, 1, "node figures are asked for once")
    }

    func testTypingAnotherNamespaceMovesEveryScreen() async throws {
        let cluster = try limited(to: "shop", "billing")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()

        let opened = await state.openNamespace(named: "  billing ")
        XCTAssertTrue(opened)
        XCTAssertEqual(state.namespaceScopeName, "billing")
        XCTAssertEqual(state.namespaces.map(\.name), ["shop", "billing"], "both stay in the menu")
        XCTAssertEqual(state.overviewDeployments.map(\.name), ["web-billing"])
        await state.selectDestination(.resource(.deployments))
        XCTAssertEqual(state.deployments.map(\.name), ["web-billing"])
        await state.selectDestination(.events)
        XCTAssertEqual(state.clusterEvents.map(\.id), ["e-billing"])
        XCTAssertEqual(clusterWide(cluster), [])
    }

    func testANamespaceThatIsRefusedSaysSoAndShowsNothingOld() async throws {
        let cluster = try limited(to: "shop")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()

        await state.openNamespace(named: "secretive")
        XCTAssertFalse(state.overviewHealthKnown)
        XCTAssertEqual(state.overviewDeployments, [])
        await state.selectDestination(.events)
        XCTAssertEqual(state.clusterEvents, [])
        XCTAssertEqual(state.clusterEventsError, "permission denied (403)")
    }

    func testANameThatCannotBeANamespaceIsNotOpened() async throws {
        let cluster = try limited(to: "shop")
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()

        for bad in ["", "Shop", "a/b", "-a", "a-", "a b", String(repeating: "a", count: 64)] {
            let opened = await state.openNamespace(named: bad)
            XCTAssertFalse(opened, bad)
        }
        XCTAssertEqual(state.namespaceScopeName, "shop")
    }

    func testSwitchingFromAFullClusterAndBack() async throws {
        let full = try fake()
        let cluster = try limited(to: "shop")
        try useContexts([("full", full.server, nil), ("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        XCTAssertTrue(state.allNamespaces)
        XCTAssertFalse(state.namespaceListRefused)

        await state.switchContext("limited")
        XCTAssertFalse(state.allNamespaces)
        XCTAssertEqual(state.namespaceScopeName, "shop")
        XCTAssertEqual(clusterWide(cluster), [])

        await state.switchContext("full")
        XCTAssertFalse(state.namespaceListRefused)
        XCTAssertTrue(state.allNamespaces)
        XCTAssertEqual(state.namespaces.map(\.name), ["default", "shop"])
    }

    func testARefusedLoginStillDoesNotConnect() async throws {
        let cluster = try fake { _, _ in .json(401, ["message": "Unauthorized"]) }
        try useContexts([("a", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        guard case .disconnected = state.connectionState else { return XCTFail("401 is not limited rights") }
    }
}

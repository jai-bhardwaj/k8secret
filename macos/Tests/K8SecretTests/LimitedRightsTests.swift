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

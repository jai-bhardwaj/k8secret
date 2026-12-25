import XCTest
@testable import K8Secret

// MARK: - Secret masking

/// A covered value gives nothing away: no character of it, and no hint of its
/// length.
final class SecretMaskTests: XCTestCase {
    private let dots = String(repeating: "•", count: 12)

    func testEveryValueShowsTheSameDots() {
        for value in ["a", " ", "ab", "hunter2000!", "abcdefghijkl", "sk_live_51MZqLwFj3aB9dK2m",
                      "zwölf🔑\nZeilen", String(repeating: "a", count: 5000)] {
            XCTAssertEqual(KVRow.mask(value), dots)
        }
    }

    /// The export preview shows the keys; the copy itself holds the values.
    func testExportPreviewCoversValuesAndLength() {
        let short = [("API_KEY", "xy"), ("EMPTY", "")]
        let long = [("API_KEY", "sk_live_51MZqLwFj3aB9dK2m\nsecond line"), ("EMPTY", "")]
        XCTAssertEqual(EnvExport.coveredPreview(long, leftOut: ["STORE"]),
                       "# Left out, its value is binary and not text: STORE\nAPI_KEY=\(dots)\nEMPTY=(empty)")
        XCTAssertEqual(EnvExport.coveredPreview(short), EnvExport.coveredPreview(long))
        XCTAssertEqual(EnvExport.parse(EnvExport.render(long)).first?.1, long[0].1)
    }

    /// Searching must not find a binary value by its size.
    @MainActor
    func testSearchDoesNotTellABinaryValuesSize() {
        let state = AppState()
        state.secretData = [K8sKeyValue(id: "STORE", key: "STORE", value: "<binary — 5 bytes>", isBinary: true),
                            K8sKeyValue(id: "USER", key: "USER", value: "ada")]
        state.kvSearch = "5 bytes"
        XCTAssertTrue(state.displayedKVs.isEmpty)
        state.kvSearch = "stor"
        XCTAssertEqual(state.displayedKVs.map(\.key), ["STORE"])
    }

    func testEmptyValueSaysEmpty() {
        // An empty value masked as dots would claim a value exists.
        XCTAssertEqual(KVRow.mask(""), "(empty)")
    }
}

// MARK: - .env export

final class EnvExportTests: XCTestCase {

    func testBareValueStaysBare() {
        XCTAssertEqual(EnvExport.quote("redis://cache.internal:6379/0"),
                       "redis://cache.internal:6379/0")
    }

    func testSpacesAreQuoted() {
        XCTAssertEqual(EnvExport.quote("hello world"), "\"hello world\"")
    }

    func testHashWouldStartACommentSoItQuotes() {
        XCTAssertEqual(EnvExport.quote("abc#def"), "\"abc#def\"")
    }

    func testDollarWouldInterpolateSoItQuotes() {
        XCTAssertEqual(EnvExport.quote("pa$$word"), "\"pa$$word\"")
    }

    func testQuotesAndBackslashesAreEscaped() {
        XCTAssertEqual(EnvExport.quote(#"say "hi" \now"#), #""say \"hi\" \\now""#)
    }

    func testNewlinesBecomeEscapes() {
        // A bare newline would split one value into two lines — a different
        // .env than the secret it came from.
        XCTAssertEqual(EnvExport.quote("line1\nline2"), "\"line1\\nline2\"")
    }

    func testEmptyValueIsQuotedNotVanishing() {
        XCTAssertEqual(EnvExport.quote(""), "\"\"")
    }

    func testRenderJoinsPairsInOrder() {
        let out = EnvExport.render([("A", "1"), ("B", "two words")])
        XCTAssertEqual(out, "A=1\nB=\"two words\"")
    }
}

// MARK: - Navigation model

final class NavigationModelTests: XCTestCase {

    func testEveryResourceTypeHasASidebarSlot() {
        // A resource type without a nav slot is unreachable — the compiler
        // can't catch that, so this does.
        let listed = NavGroup.all.flatMap(\.items).compactMap { dest -> ResourceType? in
            if case .resource(let t) = dest { return t }
            return nil
        }
        XCTAssertEqual(Set(listed), Set(ResourceType.allCases))
        XCTAssertEqual(listed.count, ResourceType.allCases.count, "no duplicates either")
    }

    func testOverviewAndEventsAreDestinations() {
        let items = NavGroup.all.flatMap(\.items)
        XCTAssertTrue(items.contains(.overview))
        XCTAssertTrue(items.contains(.events))
    }

    func testOverviewComesFirst() {
        // "Is anything wrong?" is the front door by design.
        XCTAssertEqual(NavGroup.all.first?.items.first, .overview)
    }

    func testDestinationTitlesAndIconsAreDistinct() {
        let items = NavGroup.all.flatMap(\.items)
        XCTAssertEqual(Set(items.map(\.title)).count, items.count, "titles collide")
        XCTAssertEqual(Set(items.map(\.icon)).count, items.count, "icons collide")
    }
}

// MARK: - Pressure thresholds

final class PressureThresholdTests: XCTestCase {

    /// Healthy pressure carries no color at all. Painting it green made the
    /// one number on the canvas that read as "green text on a green theme",
    /// and "nothing is wrong" was never worth a color.
    func testQuietWhileHealthy() {
        XCTAssertEqual(Theme.pressure(0), Theme.text)
        XCTAssertEqual(Theme.pressure(60), Theme.text)
        XCTAssertNotEqual(Theme.pressure(0), Theme.ok)
    }

    func testWarnsAboveSixty() {
        XCTAssertEqual(Theme.pressure(61), Theme.warn)
        XCTAssertEqual(Theme.pressure(85), Theme.warn)
    }

    func testCriticalAboveEightyFive() {
        XCTAssertEqual(Theme.pressure(86), Theme.bad)
        XCTAssertEqual(Theme.pressure(300), Theme.bad)
    }
}

// MARK: - CronJob parsing

final class CronJobParseTests: XCTestCase {

    private func item(_ overrides: [String: Any] = [:]) -> [String: Any] {
        var base: [String: Any] = [
            "metadata": ["name": "nightly-reconcile", "namespace": "payments",
                         "creationTimestamp": "2026-08-01T02:00:00Z"],
            "spec": ["schedule": "0 2 * * *", "suspend": false],
            "status": ["lastScheduleTime": "2026-08-16T02:00:00Z",
                       "lastSuccessfulTime": "2026-08-16T02:00:41Z"],
        ]
        for (k, v) in overrides { base[k] = v }
        return base
    }

    func testParsesTheHappyPath() throws {
        let cj = try XCTUnwrap(K8sClient.parseCronJobStatic(item()))
        XCTAssertEqual(cj.name, "nightly-reconcile")
        XCTAssertEqual(cj.namespace, "payments")
        XCTAssertEqual(cj.schedule, "0 2 * * *")
        XCTAssertFalse(cj.suspended)
        XCTAssertEqual(cj.active, 0)
        XCTAssertTrue(cj.lastRunSucceeded)
    }

    func testSuspendedIsRead() throws {
        let cj = try XCTUnwrap(K8sClient.parseCronJobStatic(
            item(["spec": ["schedule": "* * * * *", "suspend": true]])))
        XCTAssertTrue(cj.suspended)
    }

    func testActiveJobsAreCounted() throws {
        let cj = try XCTUnwrap(K8sClient.parseCronJobStatic(
            item(["status": ["active": [["name": "a"], ["name": "b"]]]])))
        XCTAssertEqual(cj.active, 2)
    }

    func testScheduleWithoutSuccessMeansFailed() throws {
        // The controller records success *after* schedule; a schedule time with
        // no success time at/after it is a failed (or still-running) last run.
        let cj = try XCTUnwrap(K8sClient.parseCronJobStatic(
            item(["status": ["lastScheduleTime": "2026-08-16T02:00:00Z"]])))
        XCTAssertFalse(cj.lastRunSucceeded)
    }

    func testNeverRunIsNotFailed() throws {
        let cj = try XCTUnwrap(K8sClient.parseCronJobStatic(item(["status": [:]])))
        XCTAssertTrue(cj.lastRunSucceeded, "a cronjob that never ran hasn't failed")
        XCTAssertEqual(cj.lastRun, "never")
    }

    func testMissingScheduleIsRejected() {
        XCTAssertNil(K8sClient.parseCronJobStatic(
            item(["spec": [String: Any]()])), "a cronjob without a schedule isn't one")
    }

    func testMissingMetadataIsRejected() {
        XCTAssertNil(K8sClient.parseCronJobStatic(["spec": ["schedule": "* * * * *"]]))
    }
}

// MARK: - Ingress parsing

final class IngressParseTests: XCTestCase {

    private var full: [String: Any] {
        [
            "metadata": ["name": "api", "namespace": "payments",
                         "creationTimestamp": "2026-08-01T00:00:00Z"],
            "spec": [
                "ingressClassName": "nginx",
                "tls": [["hosts": ["api.payments.internal"]]],
                "rules": [[
                    "host": "api.payments.internal",
                    "http": ["paths": [
                        ["path": "/", "backend": ["service": ["name": "api", "port": ["number": 8080]]]],
                        ["path": "/webhooks", "backend": ["service": ["name": "api", "port": ["number": 8080]]]],
                    ]],
                ]],
            ],
        ]
    }

    func testParsesRulesFlat() throws {
        let ing = try XCTUnwrap(K8sClient.parseIngressStatic(full))
        XCTAssertEqual(ing.name, "api")
        XCTAssertEqual(ing.className, "nginx")
        XCTAssertEqual(ing.rules.count, 2)
        XCTAssertEqual(ing.rules[1].path, "/webhooks")
        XCTAssertEqual(ing.rules[0].serviceName, "api")
        XCTAssertEqual(ing.rules[0].servicePort, 8080)
        XCTAssertTrue(ing.tls)
        XCTAssertEqual(ing.primaryHost, "api.payments.internal")
    }

    func testNoTLSNoRules() throws {
        let ing = try XCTUnwrap(K8sClient.parseIngressStatic(
            ["metadata": ["name": "bare", "namespace": "default"], "spec": [String: Any]()]))
        XCTAssertFalse(ing.tls)
        XCTAssertTrue(ing.rules.isEmpty)
        XCTAssertEqual(ing.primaryHost, "—")
    }

    func testHostlessRuleBecomesWildcard() throws {
        let ing = try XCTUnwrap(K8sClient.parseIngressStatic([
            "metadata": ["name": "x", "namespace": "d"],
            "spec": ["rules": [["http": ["paths": [["path": "/",
                "backend": ["service": ["name": "s", "port": ["number": 80]]]]]]]]],
        ]))
        XCTAssertEqual(ing.rules.first?.host, "*")
    }
}

// MARK: - Destination behaviour on state

@MainActor
final class DestinationStateTests: XCTestCase {

    func testSelectingResourceKeepsDestinationInSync() async {
        let state = AppState()
        await state.selectResourceType(.cronjobs)
        XCTAssertEqual(state.selectedDestination, .resource(.cronjobs))
        XCTAssertEqual(state.selectedResourceType, .cronjobs)
    }

    /// The Mac's own time zone must not matter: it was off by exactly that much.
    func testNextRunFollowsTheClustersClock() {
        let iso = ISO8601DateFormatter()
        func next(_ schedule: String, _ zone: String? = nil, from: String = "2026-12-25T23:12:30Z") -> String? {
            K8sCronJob(id: "a/b", name: "b", namespace: "a", schedule: schedule, suspended: false, active: 0,
                       lastScheduleTime: nil, lastSuccessfulTime: nil, createdAt: Date(), timeZone: zone)
                .nextRun(after: iso.date(from: from)!).map(iso.string(from:))
        }
        XCTAssertEqual(next("0 3 1 1 *"), "2027-01-01T03:00:00Z")
        XCTAssertEqual(next("0 3 1 1 *", "Asia/Kolkata"), "2026-12-31T21:30:00Z")
        XCTAssertEqual(next("0 3 * * *", "America/New_York", from: "2026-07-01T00:00:00Z"), "2026-07-01T07:00:00Z")
        XCTAssertNil(next("0 3 * * *", "Not/AZone"))
        XCTAssertEqual(next("*/15 * * * *"), "2026-12-25T23:15:00Z")
        XCTAssertEqual(next("12 23 * * *"), "2026-12-26T23:12:00Z", "the minute under way has started already")
        XCTAssertEqual(next("0 0 */2 * *"), "2026-12-27T00:00:00Z", "every second day counts from the 1st")
        XCTAssertEqual(next("30 9 * * MON-FRI"), "2026-12-28T09:30:00Z")
        XCTAssertEqual(next("0 0 13 * 0"), "2026-12-27T00:00:00Z", "a day and a weekday mean either")
        XCTAssertEqual(next("5/20 8-10/2 * * *"), "2026-12-26T08:05:00Z")
        XCTAssertEqual(next("0 0 29 2 *"), "2028-02-29T00:00:00Z")
        XCTAssertEqual(next("@monthly"), "2027-01-01T00:00:00Z")
        for unreadable in ["", "* * * *", "61 * * * *", "x * * * *", "*/0 * * * *", "0 0 31 2 *", "5-1 * * * *"] {
            XCTAssertNil(next(unreadable), unreadable)
        }
        let parsed = K8sClient.parseCronJobStatic(["metadata": ["name": "b", "namespace": "a"],
                                                   "spec": ["schedule": "0 3 * * *", "timeZone": "Asia/Kolkata"]])
        XCTAssertEqual(parsed?.timeZone, "Asia/Kolkata")
    }

    func testSwitchingDestinationClearsSelections() async {
        let state = AppState()
        state.selectedCronJob = K8sCronJob(
            id: "a/b", name: "b", namespace: "a", schedule: "* * * * *",
            suspended: false, active: 0, lastScheduleTime: nil,
            lastSuccessfulTime: nil, createdAt: Date())
        await state.selectDestination(.overview)
        XCTAssertNil(state.selectedCronJob, "destination changes must not leak selections")
        XCTAssertEqual(state.selectedDestination, .overview)
    }

    func testScopedNamespaceNamesFollowScope() {
        let state = AppState()
        state.namespaces = [
            K8sNamespace(id: "a", name: "a", status: "Active"),
            K8sNamespace(id: "b", name: "b", status: "Active"),
        ]
        state.selectedNamespace = state.namespaces[0]
        XCTAssertEqual(state.scopedNamespaceNames, ["a"])
        state.allNamespaces = true
        XCTAssertEqual(state.scopedNamespaceNames, ["a", "b"])
    }

    func testSelectNamespaceLeavesAllScope() async {
        // Clicking a concrete namespace while in All must scope back down —
        // otherwise the checkmark says one thing and the lists say another.
        let state = AppState()
        state.allNamespaces = true
        let ns = K8sNamespace(id: "x", name: "x", status: "Active")
        state.namespaces = [ns]
        await state.selectNamespace(ns)
        XCTAssertFalse(state.allNamespaces)
    }

    /// Sidebar counts must describe the scope on screen. Arrays keep the last
    /// scope's rows until that type is revisited, so counting them blindly
    /// claimed 6 deployments in a namespace holding 2.
    func testSidebarCountIsNilForStaleScope() {
        let state = AppState()
        state.context = "ctx"
        state.selectedNamespace = K8sNamespace(id: "a", name: "alpha", status: "Active")
        state.deployments = [
            K8sDeployment(id: "alpha/one", name: "one", namespace: "alpha", replicas: 1,
                          readyReplicas: 1, availableReplicas: 1, updatedReplicas: 1,
                          images: [], strategy: "RollingUpdate", createdAt: Date(),
                          labels: [:], conditions: []),
        ]
        state.listScopeStamp[.deployments] = state.currentScopeKey
        XCTAssertEqual(state.sidebarCount(for: .deployments), 1)

        // Switching namespace invalidates the stamp: no number beats a wrong one.
        state.selectedNamespace = K8sNamespace(id: "b", name: "beta", status: "Active")
        XCTAssertNil(state.sidebarCount(for: .deployments),
                     "count must not describe a namespace the user left")

        // Unvisited types have no stamp at all.
        XCTAssertNil(state.sidebarCount(for: .pods))
    }

    /// The window must open in its cluster's color. The tint used to arrive
    /// with `connect()`, so the launch played in the default blue and then
    /// changed color underneath itself.
    func testCanvasWearsTheClusterColorBeforeConnecting() {
        let ctx = "tint-boot-\(UUID().uuidString)"
        let key = "clusterTint.\(ctx)"
        UserDefaults.standard.set(Theme.ClusterTint.rose.rawValue, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        let state = AppState(initialContext: ctx)
        XCTAssertEqual(state.context, ctx)
        XCTAssertEqual(state.clusterTint, .rose,
                       "a window opens in its cluster's color, never in the default")
    }

    func testClusterTintRoundTripsPerContext() {
        let state = AppState()
        state.context = "test-ctx-\(UUID().uuidString)"
        XCTAssertEqual(state.clusterTint, .ocean, "unset context defaults to ocean — the blue canvas is the app default")
        state.setClusterTint(.rose)
        state.clusterTint = .ocean         // simulate a stale in-memory value
        state.loadClusterTint()
        XCTAssertEqual(state.clusterTint, .rose)
        UserDefaults.standard.removeObject(forKey: "clusterTint.\(state.context)")
    }
}

// MARK: - Windows and onboarding

@MainActor
final class WindowIdentityTests: XCTestCase {
    /// SwiftUI keys a WindowGroup's windows by their value. When cluster
    /// windows were keyed by the bare context name, opening the same cluster
    /// twice only re-focused the first window — the serial is what makes ten
    /// windows onto one cluster possible.
    func testEveryOpenGetsItsOwnIdentity() {
        let a = ClusterRef.next("colima")
        let b = ClusterRef.next("colima")
        XCTAssertEqual(a.context, b.context)
        XCTAssertNotEqual(a, b, "two opens of one cluster must be two windows")
        XCTAssertNotEqual(a.hashValue, b.hashValue)
    }
}

@MainActor
final class AllNamespacesScopeTests: XCTestCase {
    private func secret(named name: String, in namespace: String) -> K8sSecret {
        K8sSecret(id: "\(namespace)/\(name)", name: name, namespace: namespace,
                  type: "Opaque", createdAt: Date(), keyCount: 2)
    }

    /// Browsing every namespace at once leaves the scope with no namespace of
    /// its own. Staleness used to be judged against that scope, falling back to
    /// "default", so every reply for a resource in any other namespace was
    /// discarded as stale: secrets opened empty, logs never arrived, events
    /// belonged to the wrong namespace, and saving a secret did nothing at all.
    /// Identity is the object's name *and* namespace.
    func testStillSelectedFollowsTheObjectNotTheScope() {
        let state = AppState()
        state.selectedNamespace = nil          // "all namespaces"
        state.selectedSecret = secret(named: "api", in: "payments")

        XCTAssertTrue(state.isStillSelected(kind: "Secret", name: "api", namespace: "payments"),
                      "a reply for the selected secret must be accepted with no scope namespace")
        XCTAssertFalse(state.isStillSelected(kind: "Secret", name: "api", namespace: "staging"),
                       "the same name in another namespace is a different secret")
        XCTAssertFalse(state.isStillSelected(kind: "Secret", name: "other", namespace: "payments"),
                       "another secret's reply must not land on this one")
    }

    /// And the scoped case keeps working — it used to agree only because the
    /// object happened to live in the scoped namespace.
    func testStillSelectedInAScopedNamespace() {
        let state = AppState()
        state.selectedNamespace = K8sNamespace(id: "payments", name: "payments", status: "Active")
        state.selectedSecret = secret(named: "api", in: "payments")

        XCTAssertTrue(state.isStillSelected(kind: "Secret", name: "api", namespace: "payments"))
    }
}

@MainActor
final class RecentClustersTests: XCTestCase {
    /// With a hundred contexts in a merged kubeconfig, alphabetical order
    /// buries the four anyone actually uses — so the switcher leads with the
    /// most recent, newest first, deduped, and bounded.
    func testRecentsAreMostRecentFirstAndBounded() {
        let key = AppState.recentContextsKey
        let previous = UserDefaults.standard.stringArray(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)

        for i in 1...10 { AppState.rememberRecentContext("ctx-\(i)") }
        XCTAssertEqual(AppState.recentContexts.first, "ctx-10", "newest first")
        XCTAssertEqual(AppState.recentContexts.count, 8, "the list stays bounded")

        AppState.rememberRecentContext("ctx-5")
        XCTAssertEqual(AppState.recentContexts.first, "ctx-5")
        XCTAssertEqual(AppState.recentContexts.filter { $0 == "ctx-5" }.count, 1,
                       "switching back must move it, not duplicate it")
    }
}

final class GuidedTourTests: XCTestCase {
    /// Toolbar controls are hosted by NSToolbar and cannot publish an anchor.
    /// Every stop must therefore either be measurable in the content or carry
    /// a titlebar fallback, or it silently disappears from the tour.
    func testEveryStopCanBeShown() {
        XCTAssertEqual(tourSteps.count, 5)
        for step in tourSteps {
            let measurable = step.spot != .namespaceScope && step.spot != .search
            XCTAssertTrue(measurable || step.inToolbar
                          || step.opensClusterSwitcher || step.opensNamespaceMenu,
                          "\(step.spot) can be neither measured nor placed")
            XCTAssertFalse(step.title.isEmpty)
            XCTAssertFalse(step.body.isEmpty)
        }
    }

    func testTourIsOfferedOnceAndRemembered() {
        let key = Welcome.tourVersionKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertTrue(Welcome.needsTour)
        Welcome.completeTour()
        XCTAssertFalse(Welcome.needsTour, "the tour does not replay within a release line")
    }

    /// A release that adds things worth pointing at earns the tour again; a
    /// patch does not. Anyone who took the old tour has no version recorded,
    /// so the release that introduces this offers it once.
    func testTourReplaysOnAFeatureReleaseButNotAPatch() {
        XCTAssertEqual(Welcome.featureLine(of: "0.6.1"), "0.6")
        XCTAssertEqual(Welcome.featureLine(of: "0.6.0"), Welcome.featureLine(of: "0.6.12"))
        XCTAssertNotEqual(Welcome.featureLine(of: "0.6.9"), Welcome.featureLine(of: "0.7.0"))
        XCTAssertNotEqual(Welcome.featureLine(of: "0.5.9"), Welcome.featureLine(of: "0.6.0"))
    }

    /// What's New only speaks after an update, never on a fresh install, where
    /// first run does the introducing.
    func testWhatsNewIsAnUpdateMomentOnly() {
        let seenKey = Welcome.seenVersionKey
        let firstRunKey = Welcome.firstRunKey
        let previousSeen = UserDefaults.standard.object(forKey: seenKey)
        let previousRun = UserDefaults.standard.object(forKey: firstRunKey)
        defer {
            if let previousSeen { UserDefaults.standard.set(previousSeen, forKey: seenKey) }
            else { UserDefaults.standard.removeObject(forKey: seenKey) }
            if let previousRun { UserDefaults.standard.set(previousRun, forKey: firstRunKey) }
            else { UserDefaults.standard.removeObject(forKey: firstRunKey) }
        }

        UserDefaults.standard.set(false, forKey: firstRunKey)
        XCTAssertFalse(Welcome.needsWhatsNew, "a fresh install gets first run, not release notes")

        UserDefaults.standard.set(true, forKey: firstRunKey)
        UserDefaults.standard.set("0.5.9", forKey: seenKey)
        XCTAssertTrue(Welcome.needsWhatsNew, "an older seen version means there is news")
    }
}

// MARK: - Launch smoke

final class AppearanceApplyTests: XCTestCase {
    /// SettingsView.apply runs inside App.init(), before AppKit populates the
    /// NSApp global — reaching for NSApp there crashed the app before its
    /// first frame. NSApplication.shared is the safe spelling; this pins that
    /// all three values survive being applied in a bare process context.
    func testApplyDoesNotCrashForAnyValue() {
        for value in ["light", "dark", "system", "garbage"] {
            SettingsView.apply(appearanceOverride: value)
        }
        SettingsView.apply(appearanceOverride: "system")   // leave neutral
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import K8Secret

/// The small faults found while testing the kit against 0.7.3.
@MainActor
final class SmallFaults074Tests: FakeClusterTestCase {

    // MARK: - 1. A deployment whose pods keep crashing was "Rolling, 0%"

    private static func deployment(_ name: String, ready: Int, of replicas: Int, failed: Bool = false) -> [String: Any] {
        ["metadata": ["name": name, "namespace": "shop", "creationTimestamp": "2026-01-01T00:00:00Z"],
         "spec": ["replicas": replicas],
         "status": ["replicas": replicas, "updatedReplicas": replicas, "readyReplicas": ready, "availableReplicas": ready,
                    "conditions": failed ? [["type": "Progressing", "status": "False", "reason": "ProgressDeadlineExceeded",
                                             "message": "too slow"]] : []] as [String: Any]]
    }

    private static func pod(_ name: String, of deployment: String, crashing: Bool) -> [String: Any] {
        ["metadata": ["name": name, "namespace": "shop", "creationTimestamp": "2026-01-01T00:00:00Z",
                      "ownerReferences": [["kind": "ReplicaSet", "name": "\(deployment)-5d9f"]]],
         "spec": ["containers": [["name": "c", "image": "i"]]],
         "status": ["phase": "Running", "containerStatuses": [[
            "name": "c", "image": "i", "ready": !crashing, "restartCount": crashing ? 7 : 0,
            "state": crashing ? ["waiting": ["reason": "CrashLoopBackOff"]] : ["running": [:] as [String: Any]],
         ] as [String: Any]]] as [String: Any]]
    }

    func testADeploymentWithCrashingPodsSaysSoAsTheOverviewDoes() async throws {
        let cluster = try fake { method, path in
            if path.hasSuffix("/deployments") {
                return .json(200, FakeCluster.list([Self.deployment("bad", ready: 0, of: 1), Self.deployment("slow", ready: 0, of: 1),
                                                    Self.deployment("gone", ready: 0, of: 1, failed: true),
                                                    Self.deployment("good", ready: 1, of: 1)]))
            }
            if path.hasSuffix("/pods") {
                return .json(200, FakeCluster.list([Self.pod("bad-5d9f-a", of: "bad", crashing: true),
                                                    Self.pod("slow-5d9f-a", of: "slow", crashing: false),
                                                    Self.pod("gone-5d9f-a", of: "gone", crashing: true),
                                                    Self.pod("good-5d9f-a", of: "good", crashing: false)]))
            }
            return FakeCluster.openCluster(method, path)
        }
        try useContexts([("open", cluster.server, nil)])
        let state = AppState()
        await state.connect()
        await state.selectDestination(.resource(.deployments))
        let status = Dictionary(uniqueKeysWithValues: state.deployments.map { ($0.name, state.status(of: $0)) })
        XCTAssertEqual(status, ["bad": .crashLooping, "slow": .updating, "gone": .failed, "good": .running])

        let overview = OverviewView.attention(deps: state.deployments, pods: state.pods)
        XCTAssertEqual(overview.first { $0.name == "bad" }?.why, "0/1 ready · 1 pod crash-looping")
        state.stopMetricsPolling()
        state.stopDestinationPolling()
    }

    // MARK: - 2. The Logs tab opened at the oldest line

    /// Lays the view out in a window that is never shown.
    private func scrollView(_ lines: [String]) throws -> NSScrollView {
        try XCTSkipIf(NSScreen.main == nil, "no window server")
        let host = NSHostingView(rootView: LogLinesView(lines: lines).frame(width: 400, height: 300))
        host.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        addTeardownBlock { @MainActor in window.close() }
        for _ in 0..<20 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        func find(_ view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(host))
    }

    func testLogsOpenAtTheNewestLine() throws {
        let scroll = try scrollView((1...200).map { "line \($0)" })
        let height = try XCTUnwrap(scroll.documentView).frame.height
        XCTAssertGreaterThan(height, 2000)
        XCTAssertEqual(scroll.contentView.bounds.maxY, height, accuracy: 2, "the end is in view")
    }

    func testAFewLinesStillStartAtTheTop() throws {
        let scroll = try scrollView(["one", "two"])
        XCTAssertEqual(try XCTUnwrap(scroll.documentView).frame.height, 300, accuracy: 1)
        XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 1)

        // Where the ink is: in the upper half only.
        let picture = try XCTUnwrap(scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds))
        scroll.cacheDisplay(in: scroll.bounds, to: picture)
        func inked(_ rows: Range<Int>) -> Bool {
            rows.contains { y in
                Set(stride(from: 0, to: picture.pixelsWide * 3 / 4, by: 1).map { picture.colorAt(x: $0, y: y)?.description ?? "" }).count > 1
            }
        }
        let half = picture.pixelsHigh / 2
        XCTAssertTrue(inked(0..<half), "the lines are at the top")
        XCTAssertFalse(inked(half..<picture.pixelsHigh), "and not at the foot")
    }

    // MARK: - 3. A refused list had no way to ask again

    func testARefusedListCanBeAskedForAgain() async throws {
        nonisolated(unsafe) var refused = true
        let cluster = try fake { method, path in
            path.hasSuffix("/pods") && refused ? FakeCluster.forbidden : FakeCluster.openCluster(method, path)
        }
        try useContexts([("limited", cluster.server, "shop")])
        let state = AppState()
        await state.connect()
        await state.selectNamespaceScope(all: false)
        await state.selectDestination(.resource(.pods))
        let reason = try XCTUnwrap(state.listFailure(for: .pods))

        try XCTSkipIf(NSScreen.main == nil, "no window server")
        refused = false
        let host = NSHostingView(rootView: UnreadableListPane(type: .pods, reason: reason).environment(state)
            .frame(width: 400, height: 300))
        host.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        addTeardownBlock { @MainActor in window.close() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(state.listFailure(for: .pods), "nothing asks again by itself")
        // Press the button the way VoiceOver does. SwiftUI only describes its
        // views once something has asked the app for that.
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"),
                                     with: true, with: "AXEnhancedUserInterface")
        try await Task.sleep(for: .milliseconds(300))
        var seen: [String] = []
        func press(_ element: NSObject) -> Bool {
            let role = element.value(forKey: "accessibilityRole") as? String
            seen.append("\(role ?? "?"): \(element.value(forKey: "accessibilityLabel") ?? "")")
            if role == "AXButton" {
                typealias Press = @convention(c) (NSObject, Selector) -> Bool
                let selector = NSSelectorFromString("accessibilityPerformPress")
                return unsafeBitCast(element.method(for: selector), to: Press.self)(element, selector)
            }
            return (element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []).contains(where: press)
        }
        XCTAssertTrue(press(host), "no button in \(seen)")
        try await eventually("the list is read") { state.listFailure(for: .pods) == nil }
        state.stopMetricsPolling()
        state.stopDestinationPolling()
    }

    // MARK: - 5. "add 1, change 1, delete 1 keys"

    func testTheQuestionBeforeApplyCountsInWords() {
        let state = AppState()
        state.selectedSecret = K8sSecret(id: "n/s", name: "s", namespace: "n", type: "Opaque", createdAt: Date())
        func question(add: Int, change: Int, delete: Int) -> String {
            state.additions = Dictionary(uniqueKeysWithValues: (0..<add).map { ("a\($0)", "") })
            state.modifications = Dictionary(uniqueKeysWithValues: (0..<change).map { ("m\($0)", "") })
            state.deletions = Set((0..<delete).map { "d\($0)" })
            state.confirmAction = nil
            state.requestSaveChanges()
            return state.confirmAction?.message.components(separatedBy: "\n").first ?? ""
        }
        XCTAssertEqual(question(add: 1, change: 1, delete: 1), "This will add 1 key, change 1 key and delete 1 key in s in n.")
        XCTAssertEqual(question(add: 2, change: 0, delete: 3), "This will add 2 keys and delete 3 keys in s in n.")
        XCTAssertEqual(question(add: 0, change: 1, delete: 0), "This will change 1 key in s in n.")
    }

    // MARK: - 6. The same usage read "0Mi" and "572Ki"; and "Top CPU"

    private func measured(_ readings: [(String, String, String)]) throws -> FakeCluster {
        try fake { method, path in
            if path == "/apis/metrics.k8s.io/v1beta1/pods" {
                return .json(200, FakeCluster.list(readings.map { name, cpu, memory in
                    ["metadata": ["name": name, "namespace": "shop"],
                     "containers": [["name": "c", "usage": ["cpu": cpu, "memory": memory]]]]
                }))
            }
            if path.hasSuffix("/deployments") { return .json(200, FakeCluster.list([Self.deployment("app", ready: 1, of: 1)])) }
            if path.hasSuffix("/pods") {
                return .json(200, FakeCluster.list(readings.map { Self.pod($0.0, of: "app", crashing: false) }))
            }
            return FakeCluster.openCluster(method, path)
        }
    }

    func testTheSameUsageReadsTheSameOnBothScreens() async throws {
        for memory in ["572Ki", "1023Ki", "1536Ki", "20Mi", "3Gi"] {
            let cluster = try measured([("app-5d9f-a", "3m", memory)])
            try useContexts([("open", cluster.server, nil)])
            let state = AppState()
            await state.connect()
            await state.selectDestination(.resource(.deployments))
            let deployment = try XCTUnwrap(state.aggregateMetrics(of: state.deployments[0]))
            let pod = try XCTUnwrap(state.metrics(for: state.pods[0]))
            XCTAssertEqual(deployment.mem, pod.totalMemory, memory)
            XCTAssertEqual(deployment.cpu, pod.totalCPU)
            if memory == "572Ki" { XCTAssertEqual(deployment.mem, "572Ki") }
            state.stopMetricsPolling()
            state.stopDestinationPolling()
        }
    }

    func testTopCPUAppearsOnTheOverview() async throws {
        let cluster = try measured([("app-5d9f-a", "3m", "1Mi"), ("app-5d9f-b", "250m", "1Mi"), ("app-5d9f-c", "0", "1Mi"),
                                    ("app-5d9f-d", "3m", "1Mi")])
        try useContexts([("open", cluster.server, nil)])
        let state = AppState()
        await state.connect()
        await state.selectDestination(.overview)
        await state.loadOverview()
        let top = OverviewView.topCPU(pods: state.overviewPods, readings: state.overviewPodMetrics)
        XCTAssertEqual(top.map(\.pod.name), ["app-5d9f-b", "app-5d9f-a", "app-5d9f-d"], "busiest first, idle ones left out")
        XCTAssertEqual(top.map(\.cpu), [250, 3, 3])
        state.stopDestinationPolling()
    }

    // MARK: - The line in Settings

    func testTheLineInSettingsAndItsLink() {
        XCTAssertEqual(AppConstants.kitLine, "Lanternhex is free, and every feature it has today stays free. The setup and safety kit (US$29, once) has a guide, three access files and a year of email help. AI tools helped build this app. Apple has not checked it.")
        XCTAssertEqual(AppConstants.kitHeading, "Lanternhex setup and safety kit: US$29, once")
        // GitHub's rule for a link to a heading (docs.github.com, "Section links"):
        // lower case, spaces become hyphens, other punctuation is removed.
        let anchor = AppConstants.kitHeading.lowercased().replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "[^a-z0-9_-]", with: "", options: .regularExpression)
        XCTAssertEqual(AppConstants.kitURL, "https://github.com/jai-bhardwaj/lanternhex#" + anchor)
        XCTAssertEqual(AppConstants.kitURL, "https://github.com/jai-bhardwaj/lanternhex#lanternhex-setup-and-safety-kit-us29-once")
        XCTAssertNotNil(URL(string: AppConstants.kitURL))
    }
}

/// The version is written by hand in three places beside the code.
final class VersionNamedEverywhereTests: XCTestCase {
    func testTheVersionIsTheSameEverywhere() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("s/__VERSION__/\(AppConstants.version)/g"), "README, building from source")
        let notes = try String(contentsOf: root.appendingPathComponent("release/notes/\(AppConstants.version).md"), encoding: .utf8)
        XCTAssertTrue(notes.contains(AppConstants.version))
        XCTAssertFalse(notes.contains("—"), "plain punctuation, as in the earlier notes")
    }
}

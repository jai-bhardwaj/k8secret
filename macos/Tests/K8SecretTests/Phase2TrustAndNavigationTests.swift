import XCTest
@testable import K8Secret

// MARK: - .env Export then Import returns the same values

final class EnvRoundTripTests: XCTestCase {
    func testMultiLineAndSpecialValuesSurviveExportThenImport() {
        let pairs: [(String, String)] = [
            ("CERT", "-----BEGIN CERT-----\nabc\ndef\n-----END CERT-----"),
            ("QUOTED", #"say "hi" \ there"#),
            ("SPACED", "a b # not a comment"),
            ("EMPTY", ""),
            ("PLAIN", "value"),
        ]
        let parsed = EnvExport.parse(EnvExport.render(pairs))
        XCTAssertEqual(parsed.map(\.0), pairs.map(\.0))
        XCTAssertEqual(parsed.map(\.1), pairs.map(\.1))
    }

    func testAQuotedValueMaySpanRawLines() {
        let text = "KEY=\"line one\nline two\"\nNEXT=1"
        let parsed = EnvExport.parse(text)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].1, "line one\nline two")
        XCTAssertEqual(parsed[1].1, "1")
    }

    func testCommentsExportPrefixAndSingleQuotes() {
        let parsed = EnvExport.parse("# c\n\nexport A='x \\n y'\nB = 2\nnot a pair")
        XCTAssertEqual(parsed.map(\.0), ["A", "B"])
        XCTAssertEqual(parsed[0].1, #"x \n y"#)
        XCTAssertEqual(parsed[1].1, "2")
    }
}

// MARK: - Overview health: crash-looping pods aren't healthy

final class OverviewHealthTests: XCTestCase {
    private func pod(_ name: String, phase: String = "Running", crashing: Bool = false,
                     restarts: Int = 0, owner: String = "") -> K8sPod {
        let c = ContainerInfo(name: "c", image: "i", ready: !crashing, restarts: restarts,
                              state: crashing ? "waiting" : "running",
                              stateReason: crashing ? "CrashLoopBackOff" : "",
                              cpuRequest: "", cpuLimit: "", memRequest: "", memLimit: "")
        return K8sPod(id: "ns/\(name)", name: name, namespace: "ns", phase: phase,
                      readyCount: crashing || phase == "Succeeded" ? 0 : 1, totalCount: 1,
                      restarts: restarts, nodeName: "", podIP: "", hostIP: "",
                      createdAt: Date(), labels: [:], containers: [c],
                      ownerKind: owner.isEmpty ? "" : "ReplicaSet", ownerName: owner)
    }

    private func deployment(_ name: String, ready: Int, replicas: Int) -> K8sDeployment {
        K8sDeployment(id: "ns/\(name)", name: name, namespace: "ns",
                      replicas: replicas, readyReplicas: ready, availableReplicas: ready,
                      updatedReplicas: replicas, images: [], strategy: "RollingUpdate",
                      createdAt: Date(), labels: [:], conditions: [])
    }

    func testCrashLoopingIsUnhealthyAndFinishedJobsAreHealthy() {
        XCTAssertFalse(OverviewView.podIsHealthy(pod("a", crashing: true, restarts: 2)))
        XCTAssertTrue(OverviewView.podIsHealthy(pod("b")))
        XCTAssertTrue(OverviewView.podIsHealthy(pod("job", phase: "Succeeded")))
        XCTAssertFalse(OverviewView.podIsHealthy(pod("p", phase: "Pending")))
    }

    /// Between two crashes the container is up but not ready, and Kubernetes
    /// no longer says CrashLoopBackOff. It must still count as unhealthy.
    func testAPodBetweenCrashesIsStillUnhealthy() {
        let c = ContainerInfo(name: "c", image: "i", ready: false, restarts: 40, state: "running",
                              stateReason: "", cpuRequest: "", cpuLimit: "", memRequest: "", memLimit: "")
        let p = K8sPod(id: "ns/x", name: "x", namespace: "ns", phase: "Running", readyCount: 0,
                       totalCount: 1, restarts: 40, nodeName: "", podIP: "", hostIP: "",
                       createdAt: Date(), labels: [:], containers: [c], ownerKind: "", ownerName: "")
        XCTAssertTrue(p.isRestartLooping)
        XCTAssertFalse(OverviewView.podIsHealthy(p))
    }

    /// One broken app is one row: its crash-looping pods fold into the
    /// deployment's row. A crash-looping pod with no listed owner still shows.
    func testPodsFoldIntoTheirBrokenDeployment() {
        let deps = [deployment("broken", ready: 0, replicas: 1)]
        let pods = [
            pod("broken-777-a", crashing: true, restarts: 2890, owner: "broken-777"),
            pod("broken-db9-b", crashing: true, restarts: 2467, owner: "broken-db9"),
            pod("lonely", crashing: true, restarts: 3),
        ]
        let rows = OverviewView.attention(deps: deps, pods: pods)
        XCTAssertEqual(rows.map(\.name), ["broken", "lonely"])
        XCTAssertEqual(rows[0].why, "0/1 ready · 2 pods crash-looping")
        XCTAssertEqual(rows[1].why, "crash-looping · 3 restarts")
    }
}

// MARK: - Activity never unlocks a locked secret

@MainActor
final class AutoLockActivityTests: XCTestCase {
    func testActivityKeepsALockedSecretLocked() {
        let state = AppState()
        state.isLocked = true
        state.noteUserActivity()
        XCTAssertTrue(state.isLocked, "only Show values may unlock; hovering used to show an empty secret")
    }
}

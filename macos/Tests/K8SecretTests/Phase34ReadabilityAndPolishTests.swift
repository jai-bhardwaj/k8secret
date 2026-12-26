import XCTest
@testable import K8Secret

// MARK: - "Check for Updates" opens one sheet, not one per window

@MainActor
final class UpdateSheetWindowTests: XCTestCase {
    func testOnlyTheRequestingWindowPresents() {
        let windows = [11, 22, 33]
        XCTAssertTrue(UpdateChecker.shouldPresent(requested: true, target: 22, window: 22, clusterWindows: windows))
        XCTAssertFalse(UpdateChecker.shouldPresent(requested: true, target: 22, window: 11, clusterWindows: windows))
        XCTAssertFalse(UpdateChecker.shouldPresent(requested: true, target: 22, window: 33, clusterWindows: windows))
    }

    func testARequestFromTheLauncherGoesToTheFirstClusterWindowOnly() {
        let windows = [11, 22]
        // 99 is the launcher: not a cluster window.
        XCTAssertTrue(UpdateChecker.shouldPresent(requested: true, target: 99, window: 11, clusterWindows: windows))
        XCTAssertFalse(UpdateChecker.shouldPresent(requested: true, target: 99, window: 22, clusterWindows: windows))
        XCTAssertTrue(UpdateChecker.shouldPresent(requested: true, target: nil, window: 11, clusterWindows: windows))
    }

    func testNothingPresentsWithoutARequest() {
        XCTAssertFalse(UpdateChecker.shouldPresent(requested: false, target: 11, window: 11, clusterWindows: [11]))
        XCTAssertFalse(UpdateChecker.shouldPresent(requested: true, target: 11, window: nil, clusterWindows: [11]))
    }
}

// MARK: - Revealed secret values hide again

final class SecretRevealTests: XCTestCase {
    func testRevealedValuesHideAfterThirtySeconds() {
        XCTAssertEqual(KVRow.revealDuration, .seconds(30))
    }

    func testMaskKeepsAFixedLength() {
        XCTAssertEqual(KVRow.mask("short"), String(repeating: "•", count: 12))
        XCTAssertEqual(KVRow.mask("sk_live_abcdefgh1234"), String(repeating: "•", count: 12))
    }
}

// MARK: - Error toasts stay until closed

@MainActor
final class ToastPersistenceTests: XCTestCase {
    func testErrorToastsDoNotTimeOutAndCanBeClosed() async throws {
        let state = AppState()
        state.showToast("Save failed: conflict", isError: true)
        try await Task.sleep(for: .seconds(3.3))
        XCTAssertEqual(state.toastMessage, "Save failed: conflict")
        state.dismissToast()
        XCTAssertNil(state.toastMessage)
    }

    func testSuccessToastsStillTimeOut() async throws {
        let state = AppState()
        state.showToast("api-key saved")
        try await Task.sleep(for: .seconds(3.3))
        XCTAssertNil(state.toastMessage)
    }
}

// MARK: - Old restarts don't put a healthy pod under Needs attention

final class RecentRestartTests: XCTestCase {
    private func pod(restarts: Int, lastRestart: Date?) -> K8sPod {
        K8sPod(id: "kube-system/coredns-x", name: "coredns-x", namespace: "kube-system",
               phase: "Running", readyCount: 1, totalCount: 1, restarts: restarts,
               nodeName: "", podIP: "", hostIP: "", createdAt: Date(), labels: [:],
               containers: [], ownerKind: "", ownerName: "", lastRestartAt: lastRestart)
    }

    func testRestartsWeeksAgoAreNotFlagged() {
        let p = pod(restarts: 38, lastRestart: Date().addingTimeInterval(-71 * 86_400))
        XCTAssertFalse(p.restartsRecently())
        XCTAssertTrue(OverviewView.attention(deps: [], pods: [p]).isEmpty)
    }

    func testRecentRestartsAreFlagged() {
        let p = pod(restarts: 7, lastRestart: Date().addingTimeInterval(-600))
        XCTAssertTrue(p.restartsRecently())
        XCTAssertEqual(OverviewView.attention(deps: [], pods: [p]).first?.why, "7 restarts")
    }

    func testAFewRestartsAreNotFlagged() {
        XCTAssertFalse(pod(restarts: 3, lastRestart: Date()).restartsRecently())
    }
}

// MARK: - Polls that read the same data don't redraw

@MainActor
final class SetIfChangedTests: XCTestCase {
    func testEqualValuesAreNotReassigned() {
        let s = AppState()
        s.sidebarCounts = [.pods: 3]
        var notified = 0
        withObservationTracking { _ = s.sidebarCounts } onChange: { notified += 1 }
        s.setIfChanged(\.sidebarCounts, [.pods: 3])
        XCTAssertEqual(notified, 0, "an unchanged value must not invalidate views")
        s.setIfChanged(\.sidebarCounts, [.pods: 4])
        XCTAssertEqual(notified, 1)
        XCTAssertEqual(s.sidebarCounts[.pods], 4)
    }
}

// MARK: - Interaction audit fixes

@MainActor
final class InteractionAuditTests: XCTestCase {
    private func dep(_ replicas: Int) -> K8sDeployment {
        K8sDeployment(id: "ns/api", name: "api", namespace: "ns", replicas: replicas,
                      readyReplicas: replicas, availableReplicas: replicas, updatedReplicas: replicas,
                      images: [], strategy: "RollingUpdate", createdAt: Date(),
                      labels: [:], conditions: [])
    }

    func testDiscardingStagedChangesAsksFirst() {
        let s = AppState()
        s.additions = ["NEW": "1"]
        s.requestDiscardChanges()
        XCTAssertNotNil(s.confirmAction)
        XCTAssertEqual(s.additions["NEW"], "1", "nothing is dropped until the user confirms")
    }

    func testReselectingTheCurrentScreenKeepsFilters() async {
        let s = AppState()
        s.selectedDestination = .resource(.pods)
        s.podSearch = "api"
        await s.selectDestination(.resource(.pods))
        XCTAssertEqual(s.podSearch, "api")
    }

    func testDisplayNamesBreakAtHyphensButKeepTheirText() {
        let shown = ResourceNameText.wrappable("broken-95fb996cd-4mm8b")
        XCTAssertEqual(shown.replacingOccurrences(of: "\u{200B}", with: ""), "broken-95fb996cd-4mm8b")
        XCTAssertEqual(shown.components(separatedBy: "-\u{200B}").count, 3)
    }
}

// MARK: - Long keys and the app tooltip

@MainActor
final class LongNameAndTooltipTests: XCTestCase {
    func testKeysBreakAtUnderscoresDotsAndSlashes() {
        let shown = ResourceNameText.wrappable("STRIPE_LIVE.v2/eu")
        XCTAssertEqual(shown, "STRIPE_\u{200B}LIVE.\u{200B}v2/\u{200B}eu")
        XCTAssertEqual(shown.replacingOccurrences(of: "\u{200B}", with: ""), "STRIPE_LIVE.v2/eu")
    }

    func testAnyClickHidesTheTooltipAndCancelsPendingOnes() {
        let center = TooltipCenter()
        let id = UUID()
        center.show(.init(id: id, text: "Open Deployments", frame: .zero))
        let before = center.inputGeneration
        center.hideAll()
        XCTAssertNil(center.current)
        XCTAssertNotEqual(center.inputGeneration, before, "a waiting tip checks this and stays hidden")
    }
}

// MARK: - Tooltip shortcuts render as key caps

final class TooltipShortcutTests: XCTestCase {
    func testShortcutIsPulledOutOfTheSentence() {
        XCTAssertEqual(TipCard.split("Refresh (⌘R)").label, "Refresh")
        XCTAssertEqual(TipCard.split("Refresh (⌘R)").shortcut, "⌘R")
        XCTAssertEqual(TipCard.split("Switch cluster (⌃⌘K)").shortcut, "⌃⌘K")
        let mid = TipCard.split("Refresh now (⌘R). The Overview also refreshes every 10 seconds.")
        XCTAssertEqual(mid.label, "Refresh now. The Overview also refreshes every 10 seconds.")
        XCTAssertEqual(mid.shortcut, "⌘R")
    }

    func testOrdinaryParenthesesAreLeftAlone() {
        let plain = TipCard.split("Reveal value (hides again after 30 s)")
        XCTAssertNil(plain.shortcut)
        XCTAssertEqual(plain.label, "Reveal value (hides again after 30 s)")
    }
}

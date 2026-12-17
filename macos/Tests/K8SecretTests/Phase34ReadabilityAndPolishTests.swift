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
        XCTAssertEqual(KVRow.mask("sk_live_abcdefgh1234"), "sk_l••••••1234")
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

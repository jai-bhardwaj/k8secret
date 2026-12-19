import XCTest
@testable import K8Secret

// MARK: - A failed rollout is "failed", not "rolling"

final class DeploymentFailureStatusTests: XCTestCase {

    private func deployment(ready: Int = 0, replicas: Int = 1,
                            conditions: [DeploymentCondition]) -> K8sDeployment {
        K8sDeployment(id: "d/web", name: "web", namespace: "d",
                      replicas: replicas, readyReplicas: ready, availableReplicas: ready,
                      updatedReplicas: replicas, images: [], strategy: "RollingUpdate",
                      createdAt: Date(), labels: [:], conditions: conditions)
    }

    private func condition(_ type: String, _ status: String, _ reason: String,
                           _ message: String = "") -> DeploymentCondition {
        DeploymentCondition(type: type, status: status, reason: reason,
                            message: message, lastTransition: nil)
    }

    func testProgressDeadlineExceededIsFailed() {
        let dep = deployment(conditions: [
            condition("Available", "False", "MinimumReplicasUnavailable"),
            condition("Progressing", "False", "ProgressDeadlineExceeded",
                      #"ReplicaSet "web-1" has timed out progressing."#),
        ])
        XCTAssertEqual(dep.status, .failed)
        XCTAssertEqual(dep.failureReason, #"ReplicaSet "web-1" has timed out progressing."#)
    }

    func testReplicaFailureIsFailed() {
        let dep = deployment(conditions: [
            condition("Progressing", "True", "ReplicaSetUpdated"),
            condition("ReplicaFailure", "True", "FailedCreate", "exceeded quota"),
        ])
        XCTAssertEqual(dep.status, .failed)
        XCTAssertEqual(dep.failureReason, "exceeded quota")
    }

    func testAProgressingRolloutIsStillUpdating() {
        let dep = deployment(conditions: [condition("Progressing", "True", "ReplicaSetUpdated")])
        XCTAssertEqual(dep.status, .updating)
        XCTAssertNil(dep.failureReason)
    }

    /// A stale failure condition on a deployment that has since recovered must
    /// not paint a healthy deployment red.
    func testAFullyReadyDeploymentIsRunningWhateverItsHistory() {
        let dep = deployment(ready: 1, conditions: [
            condition("Progressing", "False", "ProgressDeadlineExceeded"),
        ])
        XCTAssertEqual(dep.status, .running)
    }
}

// MARK: - The YAML editor can apply what it shows

/// The serializer writes an empty map as `{}` and an empty list as `[]`; the
/// validator refused both, so applying any real resource's YAML failed with
/// "Inline flow collections aren't supported".
final class YAMLEmptyFlowCollectionTests: XCTestCase {

    func testEmptyFlowCollectionsValidate() {
        let yaml = """
        apiVersion: v1
        kind: Secret
        metadata:
          annotations: {}
          finalizers: []
          name: app-config
        """
        XCTAssertEqual(YAMLParser.validate(yaml), [])
    }

    func testEmptyFlowCollectionsParseAsEmptyCollections() {
        let parsed = YAMLParser.parse("a: {}\nb: []\nc: '{}'\n")
        let root = parsed.mapValue
        XCTAssertEqual(root?["a"]?.mapValue?.isEmpty, true)
        if case .sequence(let items)? = root?["b"] { XCTAssertTrue(items.isEmpty) } else { XCTFail("b is not a list") }
        // Quoted, it stays a string.
        XCTAssertEqual(root?["c"]?.stringValue, "{}")
    }

    func testNonEmptyFlowCollectionsAreStillRefused() {
        XCTAssertFalse(YAMLParser.validate("args: [a, b]").isEmpty)
        XCTAssertFalse(YAMLParser.validate("meta: {x: 1}").isEmpty)
    }

    func testTheSerializersEmptyMapRoundTrips() {
        let json: [String: Any] = ["apiVersion": "v1", "kind": "ConfigMap",
                                   "metadata": ["name": "x", "annotations": [String: Any]()]]
        let yaml = YAMLSerializer.serialize(json)
        XCTAssertEqual(YAMLParser.validate(yaml), [], yaml)
        let back = YAMLParser.parse(yaml).jsonObject as? [String: Any]
        let annotations = (back?["metadata"] as? [String: Any])?["annotations"] as? [String: Any]
        XCTAssertNotNil(annotations)
        XCTAssertEqual(annotations?.count, 0)
    }
}

// MARK: - "+ New" configmap names

final class ConfigMapNameTests: XCTestCase {
    func testValidNames() {
        for name in ["app-settings", "a", "web.v2", "9lives"] {
            XCTAssertTrue(ConfigMapsListView.isValidName(name), name)
        }
    }

    func testInvalidNames() {
        for name in ["", "App", "-lead", "trail-", "has space", "under_score", String(repeating: "a", count: 254)] {
            XCTAssertFalse(ConfigMapsListView.isValidName(name), name)
        }
    }
}

// MARK: - Staged secret edits survive navigation

@MainActor
final class StagedSecretEditsTests: XCTestCase {
    /// Nothing staged → no parked edits, and a secret key is per cluster.
    func testSecretKeysAreScopedToContextAndNamespace() {
        let state = AppState()
        let a = K8sSecret(id: "a/app-config", name: "app-config", namespace: "a",
                          type: "Opaque", createdAt: Date(), keyCount: 1)
        let b = K8sSecret(id: "b/app-config", name: "app-config", namespace: "b",
                          type: "Opaque", createdAt: Date(), keyCount: 1)
        XCTAssertNotEqual(state.secretKey(a), state.secretKey(b))
        XCTAssertFalse(state.hasParkedEdits(a))
    }
}

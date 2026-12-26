import AppKit
import XCTest
@testable import K8Secret

/// 0.7.3: a value the user did not change must never be changed, and a value
/// must never show under a name it does not belong to.
@MainActor
final class SecretValueSafetyTests: XCTestCase {
    private var server: FakeSecretServer!
    private var state: AppState!

    /// Not UTF-8, like a keystore.
    private let bytes = Data([0xFE, 0xED, 0x00, 0xFF, 0x10])

    override func setUp() async throws {
        server = try FakeSecretServer()
        state = try await AppState.connected(to: server)
    }

    override func tearDown() async throws { server.stop() }

    private func b64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

    private func secret(_ name: String) -> K8sSecret {
        K8sSecret(id: "demo/\(name)", name: name, namespace: "demo", type: "Opaque", createdAt: Date())
    }

    private func configMap(_ name: String) -> K8sConfigMap {
        K8sConfigMap(id: "demo/\(name)", name: name, namespace: "demo", dataCount: 1, createdAt: Date())
    }

    private func openMixedSecret() async {
        server.put("secrets", "mixed", data: ["KEYSTORE": bytes.base64EncodedString(), "USER": b64("ada")])
        await state.selectSecret(secret("mixed"))
    }

    // MARK: 1. Binary values

    func testABinaryValueSurvivesExportThenImport() async throws {
        await openMixedSecret()
        let file = EnvExport.render(state.secretExportPairs, leftOut: state.secretExportLeftOut)
        for replace in [false, true] {
            state.bulkImport(pairs: EnvExport.parse(file.replacingOccurrences(of: "ada", with: "grace\(replace)")), replace: replace)
            await state.saveChanges()
            XCTAssertEqual(server.data("secrets", "mixed"),
                           ["KEYSTORE": bytes.base64EncodedString(), "USER": b64("grace\(replace)")])
        }
        XCTAssertEqual(server.writes.count, 2, "both imports must really have been written")
    }

    func testTheExportLeavesABinaryValueOutAndSaysSo() async {
        await openMixedSecret()
        XCTAssertEqual(state.secretExportPairs.map(\.0), ["USER"])
        let file = EnvExport.render(state.secretExportPairs, leftOut: state.secretExportLeftOut)
        XCTAssertFalse(file.contains("<binary"))
        XCTAssertTrue(file.contains("# Left out, its value is binary and not text: KEYSTORE"), file)
        XCTAssertEqual(EnvExport.parse(file).map(\.0), ["USER"])
    }

    /// Files exported by 0.7.2 and older hold the placeholder as if it were a value.
    func testAnOldExportsPlaceholderIsNeverWritten() async {
        await openMixedSecret()
        state.bulkImport(pairs: [("KEYSTORE", "<binary — 5 bytes>"), ("OTHER", "<binary — 9 bytes>")], replace: false)
        XCTAssertFalse(state.hasChanges)
    }

    func testABinaryValueIsLockedAgainstEditingButCanBeDeleted() async {
        await openMixedSecret()
        XCTAssertEqual(state.displayedKVs.first { $0.key == "KEYSTORE" }?.isBinary, true)
        XCTAssertEqual(state.displayedKVs.first { $0.key == "USER" }?.isBinary, false)
        state.stageEdit(key: "KEYSTORE", value: "text")
        XCTAssertFalse(state.hasChanges)
        state.stageDelete(key: "KEYSTORE")
        await state.saveChanges()
        XCTAssertEqual(server.data("secrets", "mixed"), ["USER": b64("ada")])
    }

    // MARK: 2. YAML tab

    func testHiddenValuesAreHiddenInTheLastAppliedNoteToo() async throws {
        let note = "kubectl.kubernetes.io/last-applied-configuration"
        server.put("secrets", "applied", data: ["PASSWORD": b64("invented-pw")],
                   annotations: [note: #"{"data":{"PASSWORD":"\#(b64("invented-pw"))"}}"#, "team": "blue"])
        let path = FakeSecretServer.path("secrets", "applied")
        let hidden = try await state.manifestYAML(path: path, redactingData: true)
        XCTAssertFalse(hidden.contains(b64("invented-pw")), hidden)
        XCTAssertTrue(hidden.contains("team: blue"), "other notes stay")
        let shown = try await state.manifestYAML(path: path, redactingData: false)
        XCTAssertTrue(shown.contains(b64("invented-pw")))
    }

    // MARK: 3. Copy

    func testACopiedSecretStaysOnThisMac() {
        final class Watched: PasteboardWriting {
            var changeCount = 0
            var options: NSPasteboard.ContentsOptions?
            var types: [String: String] = [:]
            func clearContents() -> Int { options = nil; types = [:]; return 0 }
            func prepareForNewContents(with options: NSPasteboard.ContentsOptions) -> Int {
                self.options = options; types = [:]; return 0
            }
            func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
                types[type.rawValue] = string; return true
            }
        }
        let watched = Watched()
        SecretPasteboard.copySecret("invented", to: watched)
        XCTAssertEqual(watched.options, .currentHostOnly)
        XCTAssertEqual(watched.types[NSPasteboard.PasteboardType.string.rawValue], "invented")
        XCTAssertNotNil(watched.types["org.nspasteboard.ConcealedType"])

        // And a real pasteboard, not the user's, takes it.
        let real = NSPasteboard.withUniqueName()
        SecretPasteboard.copySecret("invented", to: real)
        XCTAssertEqual(real.string(forType: .string), "invented")
        real.releaseGlobally()
    }

    // MARK: Fault 3. YAML editor

    private let threeKeys = "apiVersion: v1\nkind: Secret\nmetadata:\n  name: three\ndata:\n  A: YQ==\n  B: Yg==\n  C: Yw==\n"

    func testALineThatCannotBeReadRefusesTheApply() async {
        server.put("secrets", "three", data: ["A": "YQ==", "B": "Yg==", "C": "Yw=="])
        await state.loadRawYAML(apiPath: FakeSecretServer.path("secrets", "three"))
        let text = threeKeys.replacingOccurrences(of: "  B:", with: "   B:")

        state.requestApplyRawYAML(text: text)
        XCTAssertNil(state.confirmAction, "refused before asking")
        XCTAssertTrue(state.toastMessage?.contains("Line 7 (B)") == true, state.toastMessage ?? "")
        XCTAssertFalse(state.toastMessage?.contains("Yg==") == true, "a message must not show the value")

        let applied = await state.applyRawYAML(text)
        XCTAssertFalse(applied)
        XCTAssertTrue(server.writes.isEmpty)
        XCTAssertEqual(server.data("secrets", "three").count, 3)
    }

    func testTabsAndRepeatedKeysAreRefusedToo() {
        XCTAssertEqual(YAMLParser.validate(threeKeys), [])
        XCTAssertFalse(YAMLParser.validate(threeKeys.replacingOccurrences(of: "  C:", with: "\tC:")).isEmpty)
        XCTAssertFalse(YAMLParser.validate(threeKeys.replacingOccurrences(of: "  B:", with: "  A:")).isEmpty)
    }

    func testTheConfirmationNamesTheKeysThatWillBeDeleted() async {
        server.put("secrets", "three", data: ["A": "YQ==", "B": "Yg==", "C": "Yw=="])
        await state.loadRawYAML(apiPath: FakeSecretServer.path("secrets", "three"))
        state.requestApplyRawYAML(text: threeKeys.replacingOccurrences(of: "  B: Yg==\n", with: ""))
        XCTAssertTrue(state.confirmAction?.message.contains("Keys that will be deleted: B.") == true,
                      state.confirmAction?.message ?? "no confirmation")
    }

    /// The same secret exists in both clusters, as staging and production do.
    /// The fake server plays both; any write after the switch is a wrong one.
    func testSwitchingClusterClosesTheEditorAndNothingIsApplied() async throws {
        server.put("secrets", "three", data: ["A": "YQ==", "B": "Yg==", "C": "Yw=="])
        let path = FakeSecretServer.path("secrets", "three")
        let edited = threeKeys.replacingOccurrences(of: "A: YQ==", with: "A: eg==")
        await state.loadRawYAML(apiPath: path)
        state.showYAMLEditor = true
        state.requestApplyRawYAML(text: edited)
        let question = try XCTUnwrap(state.confirmAction)

        state.context = "other"
        XCTAssertFalse(state.showYAMLEditor)
        XCTAssertNil(state.confirmAction, "a question about the old cluster is withdrawn")
        XCTAssertTrue(state.rawYAML.isEmpty)
        XCTAssertNil(state.yamlDraft)

        // Even an answer already on its way must not reach the new cluster.
        await question.action()
        let applied = await state.applyRawYAML(edited)
        XCTAssertFalse(applied)

        // The same path opened there starts from that cluster's own text ...
        await state.loadRawYAML(apiPath: path)
        XCTAssertNil(state.yamlDraft)
        await question.action()
        XCTAssertTrue(server.writes.isEmpty)
        // ... and the edits are still there back in the first.
        state.context = "fake"
        await state.loadRawYAML(apiPath: path)
        XCTAssertEqual(state.yamlDraft?.text, edited)
    }

    func testAReplyFromTheOldClusterIsNotShownInTheNewOne() async {
        server.put("secrets", "three", data: ["A": "YQ=="])
        server.delay("secrets", "three", 0.4)
        let load = Task { await state.loadRawYAML(apiPath: FakeSecretServer.path("secrets", "three")) }
        try? await Task.sleep(for: .milliseconds(100))
        state.context = "other"
        await load.value
        XCTAssertTrue(state.rawYAML.isEmpty)
        XCTAssertFalse(state.loadingYAML)
    }

    func testTheEditorCannotApplyWhileReconnecting() async {
        server.put("secrets", "three", data: ["A": "YQ==", "B": "Yg==", "C": "Yw=="])
        await state.loadRawYAML(apiPath: FakeSecretServer.path("secrets", "three"))
        state.connectionState = .connecting
        let applied = await state.applyRawYAML(threeKeys)
        XCTAssertFalse(applied)
        XCTAssertTrue(server.writes.isEmpty)
    }

    func testTextComesBackFromTheEditorUnchanged() {
        let texts = ["one\ntwo", "one\ntwo\n", "  leading\nspaces", "\n  leading", "a\n   \nb", "a\n\n", "\n",
                     "a\r\nb", "a\rb", "\u{2028}x", " x ", "{\"a\":\"b #c\"}", "say \"x: y\" # no", "back\\slash: \\u0041"]
        for text in texts {
            let object: [String: Any] = ["note": text, "list": [text, "end"], "items": [["a": text, "b": text], ["a": "z"]]]
            let yaml = YAMLSerializer.serialize(object)
            XCTAssertEqual(YAMLParser.parse(yaml).jsonObject as? NSDictionary, object as NSDictionary,
                           "\(text.debugDescription) became:\n\(yaml)")
        }
    }

    // MARK: Fault 4. Values under another name

    func testAFailedLoadShowsNothingOfTheSecretBefore() async {
        server.put("secrets", "a", data: ["PASSWORD": b64("belongs-to-a")])
        server.deny("secrets", "b")
        await state.selectSecret(secret("a"))
        XCTAssertEqual(state.secretExportPairs.map(\.1), ["belongs-to-a"])

        state.selectedSecret = secret("b")
        XCTAssertTrue(state.displayedKVs.isEmpty, "gone as soon as the name changes, before any reply")
        await state.selectSecret(secret("b"))
        XCTAssertTrue(state.displayedKVs.isEmpty)
        XCTAssertTrue(state.secretExportPairs.isEmpty)
        XCTAssertNil(state.secretResourceVersion)
        XCTAssertNotNil(state.secretLoadError, "said to have failed, not shown as empty")
        XCTAssertFalse(state.secretIsLoaded)

        // Nothing can be written over a secret that was never read.
        state.additions = ["PASSWORD": "x"]
        await state.saveChanges()
        XCTAssertTrue(server.writes.isEmpty)
    }

    func testALateReplyDoesNotEndTheNewerLoadOrShowItsValues() async {
        server.put("secrets", "slow", data: ["K": b64("slow")])
        server.put("secrets", "slower", data: ["K": b64("slower")])
        server.delay("secrets", "slow", 0.3)
        server.delay("secrets", "slower", 0.9)
        let first = Task { await state.selectSecret(secret("slow")) }
        try? await Task.sleep(for: .milliseconds(100))
        let second = Task { await state.selectSecret(secret("slower")) }
        await first.value
        XCTAssertTrue(state.loadingData, "the newer load is still running")
        XCTAssertTrue(state.secretData.isEmpty)
        await second.value
        XCTAssertEqual(state.secretData.map(\.value), ["slower"])
        XCTAssertFalse(state.loadingData)
    }

    func testStagedEditsStillComeBackWithTheirSecret() async {
        server.put("secrets", "a", data: ["K": b64("1")])
        server.put("secrets", "b", data: ["K": b64("2")])
        await state.selectSecret(secret("a"))
        state.stageEdit(key: "K", value: "edited")
        state.selectedSecret = secret("b")
        await state.selectSecret(secret("b"))
        XCTAssertFalse(state.hasChanges)
        state.selectedSecret = secret("a")
        await state.selectSecret(secret("a"))
        XCTAssertEqual(state.modifications, ["K": "edited"])
    }

    // MARK: Fault 6. ConfigMaps

    func testSavingAConfigMapDoesNotOverwriteAColleague() async {
        server.put("configmaps", "settings", data: ["LEVEL": "info"])
        await state.selectConfigMap(configMap("settings"))
        server.put("configmaps", "settings", data: ["LEVEL": "colleague", "NEW": "colleague"])

        let saved = await state.saveConfigMapKey(namespace: "demo", name: "settings", key: "LEVEL", value: "mine")
        XCTAssertFalse(saved)
        XCTAssertEqual(server.data("configmaps", "settings")["LEVEL"], "colleague")
        XCTAssertTrue(state.toastIsError)
        XCTAssertEqual(state.configMapData.first { $0.key == "LEVEL" }?.value, "colleague", "the conflict is shown")

        // Knowing it now, the user may still save.
        let again = await state.saveConfigMapKey(namespace: "demo", name: "settings", key: "LEVEL", value: "mine")
        XCTAssertTrue(again)
        XCTAssertEqual(server.data("configmaps", "settings"), ["LEVEL": "mine", "NEW": "colleague"])
    }

    func testDeletingAConfigMapKeyChecksTheVersionToo() async {
        server.put("configmaps", "settings", data: ["LEVEL": "info", "KEEP": "1"])
        await state.selectConfigMap(configMap("settings"))
        server.put("configmaps", "settings", data: ["LEVEL": "colleague", "KEEP": "1"])
        await state.removeConfigMapKey(namespace: "demo", name: "settings", key: "LEVEL")
        XCTAssertEqual(server.data("configmaps", "settings")["LEVEL"], "colleague")
        await state.removeConfigMapKey(namespace: "demo", name: "settings", key: "LEVEL")
        XCTAssertEqual(server.data("configmaps", "settings"), ["KEEP": "1"])
    }

    func testAConfigMapThatDidNotLoadCannotBeWritten() async {
        server.put("configmaps", "settings", data: ["K": "never seen"])
        server.deny("configmaps", "settings")
        await state.selectConfigMap(configMap("settings"))
        server.allow("configmaps", "settings")
        let saved = await state.saveConfigMapKey(namespace: "demo", name: "settings", key: "K", value: "v")
        XCTAssertFalse(saved)
        XCTAssertTrue(server.writes.isEmpty)
    }

    func testAConfigMapThatDidNotLoadIsNotCalledEmpty() async {
        server.put("configmaps", "settings", data: ["K": "v"])
        server.deny("configmaps", "settings")
        await state.selectConfigMap(configMap("settings"))
        XCTAssertNotNil(state.configMapLoadError)

        server.allow("configmaps", "settings")          // Try Again
        await state.loadConfigMapData()
        XCTAssertNil(state.configMapLoadError)
        XCTAssertEqual(state.configMapData.map(\.key), ["K"])

        server.deny("configmaps", "settings")
        await state.selectConfigMap(configMap("settings"))
        server.put("configmaps", "empty", data: [:])
        await state.selectConfigMap(configMap("empty"))
        XCTAssertNil(state.configMapLoadError, "the last one's failure is not this one's")
    }

    // MARK: Fault 7. Delete, then import

    func testImportingAKeyMarkedForDeletionKeepsIt() async {
        server.put("secrets", "a", data: ["K": b64("old"), "OTHER": b64("1")])
        await state.selectSecret(secret("a"))
        state.stageDelete(key: "K")
        state.bulkImport(pairs: [("K", "new")], replace: false)
        await state.saveChanges()
        XCTAssertEqual(server.data("secrets", "a"), ["K": b64("new"), "OTHER": b64("1")])
    }

    // MARK: Fault 8. JSON import

    func testJSONImportKeepsValuesAsWritten() throws {
        let pairs = try JSONImport.parse(#"{"a":true,"b":false,"c":1.10,"d":12345678901234567890123,"e":"7 \"x\" 1","f":-2e5}"#)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: pairs),
                       ["a": "true", "b": "false", "c": "1.10", "d": "12345678901234567890123", "e": "7 \"x\" 1", "f": "-2e5"])
    }

    func testJSONImportRefusesWhatIsNotAValueAndNamesTheKey() {
        for bad in ["null", "[1]", "[]", #"{"x":1}"#] {
            XCTAssertThrowsError(try JSONImport.parse(#"{"good":"1","BAD_KEY":\#(bad)}"#), bad) {
                XCTAssertTrue($0.localizedDescription.contains("BAD_KEY"), $0.localizedDescription)
            }
        }
        for broken in ["[1]", "{", #"{"a":01}"#] {
            XCTAssertThrowsError(try JSONImport.parse(broken), broken)
        }
    }

    // MARK: Fault 9. Windows line endings

    func testWindowsLineEndingsSurviveExportThenImport() {
        for value in ["a\r\nb", "a\rb", "a b\r\n", "\r\n", "a\nb", "say \"hi\"\r\n\\n"] {
            let back = EnvExport.parse(EnvExport.render([("K", value), ("NEXT", "1")]))
            XCTAssertEqual(back.map { Array($0.1.unicodeScalars) }, [Array(value.unicodeScalars), ["1"]], value.debugDescription)
        }
    }
}

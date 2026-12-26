import XCTest
@testable import K8Secret

/// The name people see stands in AppConstants.appName and nowhere else in the app.
final class AppNameTests: XCTestCase {

    /// Text in the code that still holds the old name, on purpose.
    private let kept = [
        "\"K8Secret.lastContext\"",                       // a setting: a new key would lose it
        "K8Secret is now called ", "still called K8Secret.app", // What's new in 0.7.3
        "\"K8Secret-update.dmg\"", "\".K8Secret-old.app\"", // working files nobody sees
    ]

    func testNoTextInTheAppHoldsTheOldName() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/K8Secret")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var seen = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            seen += 1
            for (n, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), !code.hasPrefix("struct K8SecretApp"),
                      !kept.contains(where: code.contains) else { continue }
                XCTAssertFalse(code.contains("K8Secret"), "\(file.lastPathComponent):\(n + 1): \(code)")
            }
        }
        XCTAssertGreaterThan(seen, 30)
    }

    /// publish.sh, diagnose.sh and render-cask.sh read this line, and 0.7.2
    /// refuses a download whose file name has anything but plain characters.
    func testTheNameIsOnePlainWord() {
        XCTAssertNotNil(AppConstants.appName.range(of: "^[A-Za-z][A-Za-z0-9]+$", options: .regularExpression))
    }
}

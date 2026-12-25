import XCTest
@testable import K8Secret

/// A login helper named without a path was found in five fixed folders only.
final class LoginHelperTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("helper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a-folder"), withIntermediateDirectories: true)
        for (name, mode) in [("lab-login-helper", 0o755), ("not-a-program", 0o644)] {
            FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path,
                                           contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: mode])
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    func testAHelperIsFoundThroughThePath() {
        let path = "/nowhere:\(folder.path):/bin"
        XCTAssertEqual(K8sClient.resolveCommand("lab-login-helper", path: path), "\(folder.path)/lab-login-helper")
        XCTAssertNil(K8sClient.resolveCommand("lab-login-helper", path: "/usr/bin:/bin"))
        XCTAssertNil(K8sClient.resolveCommand("lab-login-helper", path: nil))
        XCTAssertNil(K8sClient.resolveCommand("not-a-program", path: path))
        XCTAssertNil(K8sClient.resolveCommand("a-folder", path: path))
        XCTAssertNil(K8sClient.resolveCommand("", path: path))
        XCTAssertEqual(K8sClient.resolveCommand("/any/where", path: nil), "/any/where")
        XCTAssertEqual(K8sClient.resolveCommand("env", path: path), "/usr/bin/env", "the usual folders come first")
    }

    func testRelativeFoldersInThePathAreNotUsed() throws {
        let before = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(folder.path))
        defer { _ = FileManager.default.changeCurrentDirectoryPath(before) }
        XCTAssertNil(K8sClient.resolveCommand("lab-login-helper", path: ".:"))
    }
}

import Foundation

/// Where command line programs lie: kubectl, and the login helpers a kubeconfig
/// names.
///
/// An app opened from the Dock gets the short PATH `/usr/bin:/bin:/usr/sbin:/sbin`,
/// which has none of the places people install such programs in. One list, so the
/// app and the kubectl it starts cannot disagree about where to look.
enum CommandFolders {
    static let usual = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin",
                        "\(NSHomeDirectory())/.local/bin", "\(NSHomeDirectory())/bin"]

    /// The PATH to start a program with: the present one, unchanged and first,
    /// then the usual folders it lacks. At the end on purpose: a program that
    /// PATH finds today must stay the one that is found.
    static func extendedPath(_ path: String?) -> String {
        let present = path.flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        return ([present] + missing(in: present)).joined(separator: ":")
    }

    private static func missing(in path: String) -> [String] {
        let have = Set(path.split(separator: ":").map(String.init))
        return usual.filter { !have.contains($0) }
    }

    /// This app's environment, with that PATH.
    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = extendedPath(env["PATH"])
        return env
    }

    /// The program with this name: in the usual folders, then in those of PATH.
    /// Relative PATH entries are skipped: they would mean "wherever we are".
    static func find(_ cmd: String, path: String?) -> String? {
        if cmd.hasPrefix("/") { return cmd }
        guard !cmd.isEmpty else { return nil }
        let own = (path ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return (usual + own).map { "\($0)/\(cmd)" }.first {
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isFolder) && !isFolder.boolValue
                && FileManager.default.isExecutableFile(atPath: $0)
        }
    }
}

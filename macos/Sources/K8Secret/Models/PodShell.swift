import Foundation
import AppKit

/// Opens an interactive shell in a pod's container, in Terminal (#9).
///
/// A shell needs a real TTY — line editing, colours, Ctrl-C, full-screen tools
/// like `top` — so rather than emulate a terminal inside the app, this hands
/// `kubectl exec -it` to the user's terminal. The command is written to a
/// one-shot `.command` script, which macOS opens in Terminal and which deletes
/// itself as soon as it starts.
enum PodShell {
    /// Prefer bash, fall back to sh: plenty of images (alpine, distroless-debug) have no bash.
    static let remoteShell = "command -v bash >/dev/null 2>&1 && exec bash || exec sh"

    static func script(kubectl: String, kubeconfig: String, context: String,
                       namespace: String, pod: String, container: String?) -> String {
        var exec = [kubectl, "exec", "-it", "--context", context, "-n", namespace, pod]
        if let container, !container.isEmpty { exec += ["-c", container] }
        exec += ["--", "sh", "-c", remoteShell]

        var title = "\(pod)"
        if let container, !container.isEmpty { title += " (\(container))" }
        title += " · \(namespace) · \(context)"

        var lines = ["#!/bin/sh", "rm -f \"$0\""]
        // Always pinned to the files the app itself read. Left unset, Terminal's
        // shell profile could export a different KUBECONFIG in which the same
        // context name points at another cluster.
        lines.append("export KUBECONFIG=\(quote(kubeconfig))")
        // Terminal has the PATH of the user's shell profile, which can lack a
        // folder the app itself found the login helper in. Added at the end, so
        // the profile's choice between two programs stands.
        lines.append("PATH=\"${PATH:-/usr/bin:/bin:/usr/sbin:/sbin}\":\(quote(CommandFolders.usual.joined(separator: ":")))")
        lines.append("export PATH")
        lines += [
            "clear",
            "printf '%s\\n\\n' \(quote("Shell in " + title))",
            exec.map(quote).joined(separator: " "),
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// Single-quote for POSIX sh. Names come from kubeconfig and the cluster, so
    /// nothing is trusted to be free of quotes or `$`.
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @MainActor
    static func open(context: String, namespace: String, pod: String, container: String?) throws {
        let body = script(kubectl: PortForwardManager.resolveKubectl(),
                          kubeconfig: KubeConfig.configPaths().joined(separator: ":"),
                          context: context, namespace: namespace, pod: pod, container: container)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("k8secret-shell-\(UUID().uuidString).command")
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        NSWorkspace.shared.open(url)
    }
}

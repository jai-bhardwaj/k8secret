import Foundation
import AppKit

struct PortForward: Identifiable {
    let id = UUID()
    let context: String
    let namespace: String
    let target: String        // e.g. "svc/jobs-dashboard" or "pod/app-xyz"
    let displayName: String   // e.g. "jobs-dashboard" or "app-xyz"
    let remotePort: Int
    var localPort: Int
    var status: Status = .starting
    var error: String?
    var retryCount: Int = 0
    /// Whether the browser has already been opened for this forward.
    ///
    /// kubectl announces readiness twice — once for IPv4 and once for IPv6:
    ///
    ///     Forwarding from 127.0.0.1:18080 -> 80
    ///     Forwarding from [::1]:18080 -> 80
    ///
    /// The readability handler fires per chunk of output, so both lines were
    /// treated as "ready" and each opened a tab. That is the two-tabs bug.
    var hasOpenedBrowser = false
    /// Path opened in the browser for this forward, e.g. `/dashboard`.
    ///
    /// A forwarded port is rarely useful at its root: a jobs dashboard lives at
    /// /admin/queues, an API's docs at /docs. Without this, every open landed on
    /// / and the user retyped the rest of the URL every time.
    var path: String = ""

    enum Status {
        case starting
        case active
        case reconnecting
        case failed
    }

    static let maxRetries = 5

    var localURL: String {
        "http://localhost:\(localPort)" + PortForward.normalize(path)
    }

    /// A path as typed, made safe to append to an origin.
    ///
    /// Users type `admin`, `/admin`, and `admin/` interchangeably and mean the
    /// same thing. Anything with a scheme or host in it is refused rather than
    /// repaired — pasting a full URL here would otherwise send the browser
    /// somewhere other than the tunnel, which is the one thing this must not do.
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "/" else { return "" }
        guard !trimmed.contains("://"), !trimmed.hasPrefix("//") else { return "" }
        let withSlash = trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
        // Percent-encoding is left to whatever the user typed if they already
        // did it; only the characters that cannot appear literally are escaped.
        return withSlash.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: "?#&=%+"))
        ) ?? withSlash
    }

    /// Two forwards are the same only if they point at the same target in the same
    /// namespace of the same cluster.
    func matches(_ other: PortForward) -> Bool {
        context == other.context
            && namespace == other.namespace
            && target == other.target
            && remotePort == other.remotePort
    }
}

@MainActor
@Observable
final class PortForwardManager {
    static let shared = PortForwardManager()

    private(set) var forwards: [PortForward] = []
    /// Replaced in tests, which must not open browser tabs or need a real kubectl.
    @ObservationIgnored var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var kubectl: () -> String = PortForwardManager.resolveKubectl
    private var processes: [UUID: Process] = [:]

    /// The local port each target was last forwarded on, keyed like `pathKey`.
    ///
    /// A retry — automatic after a disconnect, or the Retry button after a
    /// failure — used to land on a fresh random port, which broke every open
    /// tab, bookmark and client config pointed at the old one (issue #10). The
    /// port outlives the forward itself because Retry stops the failed forward
    /// before starting the new one.
    private var lastLocalPorts: [String: Int] = [:]

    private static func portKey(context: String, namespace: String,
                                target: String, remotePort: Int) -> String {
        "\(context)|\(namespace)|\(target)|\(remotePort)"
    }

    /// The port to forward a target on: the one it used last time if nothing
    /// else has taken it since, otherwise a fresh one.
    func preferredLocalPort(context: String, namespace: String, target: String, remotePort: Int) -> Int {
        let key = Self.portKey(context: context, namespace: namespace,
                               target: target, remotePort: remotePort)
        if let previous = lastLocalPorts[key], Self.isPortFree(previous) {
            return previous
        }
        return findFreePort()
    }

    func rememberPort(_ port: Int, context: String, namespace: String,
                      target: String, remotePort: Int) {
        lastLocalPorts[Self.portKey(context: context, namespace: namespace,
                                    target: target, remotePort: remotePort)] = port
    }

    private func rememberPort(_ port: Int, for fwd: PortForward) {
        rememberPort(port, context: fwd.context, namespace: fwd.namespace,
                     target: fwd.target, remotePort: fwd.remotePort)
    }

    /// Remembered landing paths, keyed by cluster + namespace + target + port.
    ///
    /// The path is a property of the service, not of one tunnel: the dashboard
    /// is at /admin/queues every time you forward it. Keeping it in defaults
    /// means setting it once, and keying it by the same four fields that make
    /// two forwards the same target means staging's /admin cannot leak into
    /// production's.
    private static func pathKey(context: String, namespace: String,
                                target: String, remotePort: Int) -> String {
        "portForwardPath.\(context)|\(namespace)|\(target)|\(remotePort)"
    }

    func savedPath(context: String, namespace: String, target: String, remotePort: Int) -> String {
        UserDefaults.standard.string(
            forKey: Self.pathKey(context: context, namespace: namespace,
                                 target: target, remotePort: remotePort)) ?? ""
    }

    /// Remember a path, and apply it to a forward that is already running so the
    /// change takes effect on the next open rather than the next restart.
    func setPath(_ path: String, context: String, namespace: String,
                 target: String, remotePort: Int) {
        let key = Self.pathKey(context: context, namespace: namespace,
                               target: target, remotePort: remotePort)
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(trimmed, forKey: key)
        }
        for i in forwards.indices where forwards[i].context == context
            && forwards[i].namespace == namespace
            && forwards[i].target == target
            && forwards[i].remotePort == remotePort {
            forwards[i].path = trimmed
        }
    }

    /// Start a port forward to a service
    func forwardService(context: String, namespace: String, serviceName: String, remotePort: Int) {
        let localPort = self.preferredLocalPort(context: context, namespace: namespace,
                                                target: "svc/\(serviceName)", remotePort: remotePort)
        let pf = PortForward(
            context: context,
            namespace: namespace,
            target: "svc/\(serviceName)",
            displayName: serviceName,
            remotePort: remotePort,
            localPort: localPort,
            path: savedPath(context: context, namespace: namespace,
                            target: "svc/\(serviceName)", remotePort: remotePort)
        )

        // Check if already forwarding this target+port. Context and namespace are
        // part of the identity: `svc/api` in staging and `svc/api` in production
        // are different targets, and matching on name alone silently handed the
        // user the wrong cluster's forward.
        if let existing = forwards.first(where: { $0.matches(pf) && ($0.status == .active || $0.status == .starting) }) {
            if existing.status == .active { openInBrowser(existing.localURL) }
            return
        }

        // Remove any failed forwards for the same target
        forwards.removeAll { $0.matches(pf) && $0.status == .failed }

        forwards.append(pf)
        startProcess(for: pf.id, context: context, namespace: namespace,
                     target: "svc/\(serviceName)", localPort: localPort, remotePort: remotePort)
    }

    /// Start a port forward to a pod
    func forwardPod(context: String, namespace: String, podName: String, remotePort: Int) {
        let localPort = self.preferredLocalPort(context: context, namespace: namespace,
                                                target: "pod/\(podName)", remotePort: remotePort)
        let pf = PortForward(
            context: context,
            namespace: namespace,
            target: "pod/\(podName)",
            displayName: podName,
            remotePort: remotePort,
            localPort: localPort,
            path: savedPath(context: context, namespace: namespace,
                            target: "pod/\(podName)", remotePort: remotePort)
        )

        if let existing = forwards.first(where: { $0.matches(pf) && ($0.status == .active || $0.status == .starting) }) {
            if existing.status == .active { openInBrowser(existing.localURL) }
            return
        }

        forwards.removeAll { $0.matches(pf) && $0.status == .failed }

        forwards.append(pf)
        startProcess(for: pf.id, context: context, namespace: namespace,
                     target: "pod/\(podName)", localPort: localPort, remotePort: remotePort)
    }

    /// Stop a specific port forward
    func stop(id: UUID) {
        if let process = processes[id] {
            process.terminate()
            processes.removeValue(forKey: id)
        }
        forwards.removeAll { $0.id == id }
    }

    /// Stop all port forwards
    func stopAll() {
        for (_, process) in processes {
            process.terminate()
        }
        processes.removeAll()
        forwards.removeAll()
    }

    /// The forward for a specific service port in a specific place.
    ///
    /// Context and namespace are part of the lookup. Matching on service name and
    /// port alone meant `svc/api` in staging and `svc/api` in production resolved
    /// to whichever forward happened to exist, so a second window could show — and
    /// open — the other cluster's tunnel.
    func forward(context: String, namespace: String, target: String, remotePort: Int) -> PortForward? {
        forwards.first {
            $0.context == context
                && $0.namespace == namespace
                && $0.target == target
                && $0.remotePort == remotePort
        }
    }

    /// Open URL in default browser
    func openInBrowser(_ url: String) {
        if let url = URL(string: url) {
            openURL(url)
        }
    }

    // MARK: - Private

    private func startProcess(for id: UUID, context: String, namespace: String,
                              target: String, localPort: Int, remotePort: Int) {
        let kubectlPath = kubectl()
        let process = Process()
        let outPipe = Pipe()
        let errPipe = Pipe()
        let written = PipeText(outPipe)
        let complaints = PipeText(errPipe)

        process.executableURL = URL(fileURLWithPath: kubectlPath)
        process.arguments = [
            "port-forward",
            "--context", context,
            "-n", namespace,
            target,
            "\(localPort):\(remotePort)"
        ]
        process.standardOutput = outPipe
        process.standardError = errPipe
        // kubectl looks for the login helper in its PATH. The Dock's is too short.
        process.environment = CommandFolders.environment()

        // Monitor stdout for "Forwarding from" ready signal
        written.start { [weak self, weak process] output in
            Task { @MainActor [weak self] in
                // Not once kubectl has ended: the forward would look alive again.
                guard let self, let process, self.processes[id] === process else { return }
                if output.contains("Forwarding from") {
                    if let portRange = output.range(of: #"127\.0\.0\.1:(\d+)"#, options: .regularExpression) {
                        let portStr = output[portRange].split(separator: ":").last ?? ""
                        if let actualPort = Int(portStr) {
                            if let idx = self.forwards.firstIndex(where: { $0.id == id }) {
                                self.forwards[idx].localPort = actualPort
                                self.rememberPort(actualPort, for: self.forwards[idx])
                            }
                        }
                    }
                    if let idx = self.forwards.firstIndex(where: { $0.id == id }) {
                        let wasReconnecting = self.forwards[idx].status == .reconnecting
                        self.forwards[idx].status = .active
                        self.forwards[idx].retryCount = 0
                        self.forwards[idx].error = nil

                        // Open exactly once per forward: not again for kubectl's
                        // second (IPv6) readiness line, and not on a reconnect,
                        // which would steal focus while the user is working.
                        if !wasReconnecting && !self.forwards[idx].hasOpenedBrowser {
                            self.forwards[idx].hasOpenedBrowser = true
                            self.openInBrowser(self.forwards[idx].localURL)
                        }
                    }
                }
            }
        }

        // Monitor stderr for errors
        complaints.start { [weak self, weak process] output in
            Task { @MainActor [weak self] in
                guard let self, let process, self.processes[id] === process else { return }
                if output.contains("error") || output.contains("unable") {
                    if let idx = self.forwards.firstIndex(where: { $0.id == id }) {
                        // All of it so far: a login cut in two would not be recognised.
                        self.forwards[idx].error = Self.explain(complaints.text)
                        // Only a forward that never came up has failed. Once it
                        // has been up, an error is a dropped connection: kubectl
                        // either carries on or exits, and the termination handler
                        // reconnects. Marking it failed here is what stopped
                        // disconnects from ever being retried.
                        if self.forwards[idx].status == .starting {
                            self.forwards[idx].status = .failed
                        }
                    }
                }
            }
        }

        // Handle process termination — auto-retry if it was active
        process.terminationHandler = { [weak self] ended in
            // Takes in what kubectl wrote just before it ended, which is usually
            // the reason, and closes both descriptors: left open, each restart
            // leaks two, and a flapping forward uses up the process's limit.
            written.finish()
            complaints.finish()
            let exitCode = ended.terminationStatus

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.processes.removeValue(forKey: id)

                guard let idx = self.forwards.firstIndex(where: { $0.id == id }) else { return }
                let fwd = self.forwards[idx]

                // Only retry if it was active (not manually stopped) and under retry limit
                if (fwd.status == .active || fwd.status == .reconnecting) && fwd.retryCount < PortForward.maxRetries {
                    self.forwards[idx].status = .reconnecting
                    self.forwards[idx].retryCount += 1
                    self.forwards[idx].error = nil

                    // Exponential backoff: 1s, 2s, 4s, 8s, 16s
                    let delay = UInt64(pow(2.0, Double(fwd.retryCount))) * 1_000_000_000
                    try? await Task.sleep(nanoseconds: delay)

                    // Re-check it wasn't manually stopped during the delay
                    if let idx2 = self.forwards.firstIndex(where: { $0.id == id }),
                       self.forwards[idx2].status == .reconnecting {
                        // Come back on the same port so open tabs and clients keep
                        // working — unless something else took it while we were
                        // backing off, in which case a fresh one beats failing.
                        let retryPort = Self.isPortFree(fwd.localPort) ? fwd.localPort : self.findFreePort()
                        self.forwards[idx2].localPort = retryPort
                        self.startProcess(for: id, context: fwd.context, namespace: fwd.namespace,
                                         target: fwd.target, localPort: retryPort, remotePort: fwd.remotePort)
                    }
                } else if fwd.status == .starting || fwd.status == .failed {
                    // Failed already means the first piece of the text is shown.
                    // This is all of it.
                    self.forwards[idx].status = .failed
                    self.forwards[idx].error = Self.explain(complaints.text)
                        ?? "kubectl ended without giving a reason (exit code \(exitCode))."
                } else if fwd.retryCount >= PortForward.maxRetries {
                    self.forwards[idx].status = .failed
                    self.forwards[idx].error = "Gave up after \(PortForward.maxRetries) retries."
                        + (Self.explain(complaints.text).map { " " + $0 } ?? "")
                }
            }
        }

        if let fwd = forwards.first(where: { $0.id == id }) {
            rememberPort(localPort, for: fwd)
        }

        do {
            try process.run()
            processes[id] = process
        } catch {
            written.finish()
            complaints.finish()
            if let idx = forwards.firstIndex(where: { $0.id == id }) {
                forwards[idx].status = .failed
                forwards[idx].error = kubectlPath.hasPrefix("/") ? error.localizedDescription
                    : "kubectl was not found. Port-forwarding needs it."
            }
        }
    }

    /// Whether a local port can be listened on right now. SO_REUSEADDR matches
    /// kubectl's own listener, so a port the previous tunnel just released —
    /// with connections still in TIME_WAIT — counts as free, as it is to kubectl.
    nonisolated static func isPortFree(_ port: Int) -> Bool {
        guard (1...65535).contains(port) else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian

        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return bound == 0
    }

    private func findFreePort() -> Int {
        // Bind to port 0 to let the OS assign a free port
        let socket = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard socket >= 0 else { return 9000 + Int.random(in: 0...999) }
        defer { close(socket) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0  // Let OS pick
        addr.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { return 9000 + Int.random(in: 0...999) }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(socket, $0, &addrLen)
            }
        }
        guard result == 0 else { return 9000 + Int.random(in: 0...999) }

        return Int(UInt16(bigEndian: boundAddr.sin_port))
    }

    /// kubectl's own words, without any login from the kubeconfig in them.
    private static func explain(_ text: String) -> String? {
        KubectlMessage.readable(text, hiding: KubectlMessage.knownSecrets())
    }

    nonisolated static func resolveKubectl() -> String {
        CommandFolders.find("kubectl", path: ProcessInfo.processInfo.environment["PATH"]) ?? "kubectl"
    }
}

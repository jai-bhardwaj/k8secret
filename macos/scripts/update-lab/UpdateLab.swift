import AppKit

/// Added to test builds by update-lab.sh, never to the shipped app. It sends the
/// updater's GitHub hosts to a server on this Mac, presses "Download &
/// Install" by itself, and writes down what happened. The updater is untouched.
@MainActor
enum UpdateLab {
    static let env = ProcessInfo.processInfo.environment
    static let dir = env["UPDATE_LAB_DIR"] ?? ""

    static func log(_ line: String) {
        let url = URL(fileURLWithPath: dir + "/app.log")
        let data = Data("\(AppConstants.version) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else { try? data.write(to: url) }
    }

    static func start() {
        // Without our own kubeconfig the app would read the real one. Stop first.
        guard !dir.isEmpty, env["KUBECONFIG"] == dir + "/kubeconfig",
              let id = Bundle.main.bundleIdentifier, id == env["UPDATE_LAB_ID"],
              id.hasPrefix("test.update-lab.") else { exit(99) }

        URLProtocol.registerClass(LabProtocol.self)
        for (a, b) in [(#selector(getter: URLSessionConfiguration.default), #selector(getter: URLSessionConfiguration.labDefault)),
                       (#selector(getter: URLSessionConfiguration.ephemeral), #selector(getter: URLSessionConfiguration.labEphemeral))] {
            method_exchangeImplementations(class_getClassMethod(URLSessionConfiguration.self, a)!,
                                           class_getClassMethod(URLSessionConfiguration.self, b)!)
        }

        log("started name=\(AppConstants.appName) file=\(Bundle.main.bundleURL.lastPathComponent) "
            + "setting=\(UserDefaults.standard.string(forKey: "K8Secret.lastContext") ?? "-")")
        Task { await run() }
    }

    /// Opens the About window from the menu, as a user does, and reads it.
    static func showAbout() async {
        guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
        menu.performActionForItem(at: 0)
        try? await Task.sleep(for: .seconds(1))
        func text(_ view: NSView) -> String {
            let own = (view as? NSTextView)?.string ?? (view as? NSTextField)?.stringValue ?? ""
            return ([own] + view.subviews.map(text)).filter { !$0.isEmpty }.joined(separator: " / ")
        }
        for window in NSApp.windows where window.isVisible {
            guard let view = window.contentView?.superview, text(view).contains("registered trademark") else { continue }
            log("about \(text(view))")
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/about.png"))
            }
        }
    }

    static func run() async {
        try? await Task.sleep(for: .seconds(3))
        let checker = UpdateChecker.shared
        for _ in 0..<20 where checker.latestRelease == nil {
            await checker.checkForUpdates()
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard let release = checker.latestRelease else {
            log("no-manifest \(checker.error ?? "")"); exit(1)
        }
        guard checker.updateAvailable else {
            let windows = NSApp.windows.filter(\.isVisible).count
            await showAbout()
            log("up-to-date windows=\(windows) "
                + "menu=\(NSApp.mainMenu?.items.first?.submenu?.items.map(\.title).filter { !$0.isEmpty }.joined(separator: "|") ?? "-")")
            NSApp.terminate(nil)
            return
        }
        // What this version would say if the manifest used the new project name.
        let renamed = AppRelease(version: release.version,
                                 url: release.url.replacingOccurrences(of: "/k8secret/", with: "/lanternhex/"),
                                 notes: "", minOS: nil, date: nil, sha256: release.sha256)
        if case .allowed = UpdateChecker.decide(renamed) { log("renamed-address accepted") }
        else { log("renamed-address refused") }
        if case .refused(let why) = UpdateChecker.decide(release) { log("refused \(why)"); exit(1) }
        log("accepted \(release.version)")
        await checker.downloadAndInstall()
        if let error = checker.error { log("failed \(error)"); exit(1) }
    }
}

extension URLSessionConfiguration {
    // After the exchange these names call the original getters.
    @objc dynamic class var labDefault: URLSessionConfiguration {
        let c = self.labDefault; c.protocolClasses = [LabProtocol.self] + (c.protocolClasses ?? []); return c
    }
    @objc dynamic class var labEphemeral: URLSessionConfiguration {
        let c = self.labEphemeral; c.protocolClasses = [LabProtocol.self] + (c.protocolClasses ?? []); return c
    }
}

final class LabProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        ["github.com", "raw.githubusercontent.com", "release-assets.githubusercontent.com"].contains(request.url?.host ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let port = ProcessInfo.processInfo.environment["UPDATE_LAB_PORT"]!
        let local = URL(string: "http://127.0.0.1:\(port)/\(url.host!)\(url.path)")!
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = []
        URLSession(configuration: config, delegate: NoForwarding(), delegateQueue: nil).dataTask(with: local) { [self] data, response, error in
            guard let data, let http = response as? HTTPURLResponse else {
                client?.urlProtocol(self, didFailWithError: error ?? URLError(.unknown)); return
            }
            let answer = HTTPURLResponse(url: url, statusCode: http.statusCode, httpVersion: "HTTP/1.1",
                                         headerFields: ["Content-Length": "\(data.count)"])!
            // Hand a forward to the app's own session, which decides what to do.
            if (300..<400).contains(http.statusCode), let to = http.value(forHTTPHeaderField: "Location").flatMap(URL.init) {
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: to), redirectResponse: answer)
                return
            }
            client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }.resume()
    }
}

final class NoForwarding: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

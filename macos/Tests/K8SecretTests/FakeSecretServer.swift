import Foundation
@testable import K8Secret

/// A Kubernetes API small enough to hold in one hand: objects by path, a
/// `resourceVersion` that moves on every write, and 409 for a write based on an
/// old one. It listens on this Mac's loopback address only, holds invented
/// data, and records every write it was asked for.
final class FakeSecretServer: @unchecked Sendable {
    struct Write { let method: String; let path: String; let body: [String: Any] }

    private let lock = NSLock()
    private var objects: [String: [String: Any]] = [:]
    private var denied: Set<String> = []
    private var delays: [String: TimeInterval] = [:]
    private var recorded: [Write] = []
    private var version = 100
    private let fd: Int32
    let port: Int

    init() throws {
        signal(SIGPIPE, SIG_IGN)
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ready = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(sock, $0, len) == 0 && listen(sock, 16) == 0 && getsockname(sock, $0, &len) == 0
            }
        }
        guard sock >= 0, ready else { throw POSIXError(.EADDRNOTAVAIL) }
        fd = sock
        port = Int(UInt16(bigEndian: addr.sin_port))
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(sock, nil, nil)
                guard client >= 0 else { return }
                Thread.detachNewThread { self?.serve(client); close(client) }
            }
        }
    }

    func stop() { shutdown(fd, SHUT_RDWR); close(fd) }

    // MARK: What a test sets up and looks at

    static func path(_ kind: String, _ name: String) -> String { "/api/v1/namespaces/demo/\(kind)/\(name)" }

    func put(_ kind: String, _ name: String, data: [String: String], annotations: [String: String] = [:]) {
        lock.withLock {
            version += 1
            objects[Self.path(kind, name)] = [
                "apiVersion": "v1", "kind": kind == "secrets" ? "Secret" : "ConfigMap",
                "metadata": ["name": name, "namespace": "demo", "resourceVersion": "\(version)",
                             "annotations": annotations] as [String: Any],
                "data": data,
            ]
        }
    }
    func deny(_ kind: String, _ name: String) { lock.withLock { _ = denied.insert(Self.path(kind, name)) } }
    func allow(_ kind: String, _ name: String) { lock.withLock { _ = denied.remove(Self.path(kind, name)) } }
    func delay(_ kind: String, _ name: String, _ time: TimeInterval) { lock.withLock { delays[Self.path(kind, name)] = time } }
    func data(_ kind: String, _ name: String) -> [String: String] {
        lock.withLock { objects[Self.path(kind, name)]?["data"] as? [String: String] ?? [:] }
    }
    var writes: [Write] { lock.withLock { recorded } }

    // MARK: HTTP

    private func serve(_ client: Int32) {
        var input = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        let blank = Data("\r\n\r\n".utf8)
        var headEnd: Range<Data.Index>?
        while headEnd == nil {
            let n = read(client, &chunk, chunk.count)
            guard n > 0 else { return }
            input.append(contentsOf: chunk[0..<n])
            headEnd = input.range(of: blank)
        }
        let head = String(decoding: input[..<headEnd!.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let length = head.first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        var body = Data(input[headEnd!.upperBound...])
        while body.count < length {
            let n = read(client, &chunk, chunk.count)
            guard n > 0 else { return }
            body.append(contentsOf: chunk[0..<n])
        }
        let words = head[0].split(separator: " ").map(String.init)
        let path = words[1].components(separatedBy: "?")[0]
        if let wait = lock.withLock({ delays[path] }) { Thread.sleep(forTimeInterval: wait) }

        let (status, answer) = lock.withLock { respond(words[0], path, body) }
        let payload = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
        var out = Data("HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n".utf8)
        out.append(payload)
        out.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(client, raw.baseAddress! + sent, raw.count - sent)
                guard n > 0 else { return }
                sent += n
            }
        }
    }

    private func respond(_ method: String, _ path: String, _ body: Data) -> (Int, [String: Any]) {
        if denied.contains(path) { return (403, ["message": "forbidden"]) }
        guard var object = objects[path] else { return (method == "GET" ? 200 : 404, ["items": [Any]()]) }
        if method == "GET" { return (200, object) }

        let change = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        recorded.append(Write(method: method, path: path, body: change))
        var metadata = object["metadata"] as? [String: Any] ?? [:]
        if let base = (change["metadata"] as? [String: Any])?["resourceVersion"] as? String,
           base != metadata["resourceVersion"] as? String { return (409, ["message": "conflict"]) }
        if method == "PUT" {
            object = change
        } else {
            var data = object["data"] as? [String: Any] ?? [:]
            for (key, value) in change["data"] as? [String: Any] ?? [:] {
                data[key] = value is NSNull ? nil : value
            }
            object["data"] = data
        }
        version += 1
        metadata["resourceVersion"] = "\(version)"
        object["metadata"] = metadata
        objects[path] = object
        return (200, object)
    }
}

extension AppState {
    /// An app state connected to `server` through a settings file made for it.
    /// `KUBECONFIG` is put back as it was, so nothing later reads another file.
    @MainActor
    static func connected(to server: FakeSecretServer) async throws -> AppState {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fake-secrets-\(UUID().uuidString).yaml")
        try """
        apiVersion: v1
        kind: Config
        current-context: fake
        clusters:
        - name: fake
          cluster:
            server: http://127.0.0.1:\(server.port)
        contexts:
        - name: fake
          context:
            cluster: fake
            user: fake
        users:
        - name: fake
          user:
            token: invented
        """.write(to: file, atomically: true, encoding: .utf8)
        let before = ProcessInfo.processInfo.environment["KUBECONFIG"]
        setenv("KUBECONFIG", file.path, 1)
        defer {
            if let before { setenv("KUBECONFIG", before, 1) } else { unsetenv("KUBECONFIG") }
            try? FileManager.default.removeItem(at: file)
        }
        let state = AppState()
        state.context = "fake"
        _ = try await state.client.connect()
        state.connectionState = .connected
        return state
    }
}

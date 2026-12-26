import Foundation

/// What kubectl wrote, made fit to show: short, readable, and without a login.
enum KubectlMessage {
    static let maxLength = 400

    /// Nil when there is nothing to show. `secrets` are values that must not
    /// appear whatever the text around them looks like.
    static func readable(_ raw: String, hiding secrets: [String] = []) -> String? {
        var text = raw
        for secret in Set(secrets).filter({ $0.count >= 4 }).sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: secret, with: "[hidden]")
        }
        for (pattern, replacement) in hidden {
            text = text.replacingOccurrences(of: pattern, with: replacement,
                                             options: [.regularExpression, .caseInsensitive])
        }
        text = text.replacingOccurrences(of: #"\x1B\[[0-9;?]*[A-Za-z]"#, with: "", options: .regularExpression)

        var plain: [String] = [], logged: [String] = []
        var inLogBlock = false
        for line in text.components(separatedBy: .newlines) {
            // "E1226 10:15:00.123456   12345 memcache.go:265] " in front of a line
            // is kubectl's own log format. It repeats, several times, what the
            // last line says once. `err=<` starts a log entry of many lines.
            let startsLog = line.range(of: logPrefix, options: .regularExpression) != nil
            let isLog = startsLog || inLogBlock
            if startsLog { inLogBlock = line.hasSuffix("err=<") }
            if line.trimmingCharacters(in: .whitespaces) == ">" { inLogBlock = false; continue }

            let line = String(line.replacingOccurrences(of: logPrefix, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"^"Unhandled Error" err=(<$|"(.*)"$)"#, with: "$2", options: .regularExpression)
                .unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
                .trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !boilerplate.contains(where: line.contains) else { continue }
            if isLog {
                if !logged.contains(line) { logged.append(line) }
            } else if !plain.contains(line) {
                plain.append(line)
            }
        }
        var message = (plain.isEmpty ? logged : plain).joined(separator: "\n")
        if message.hasPrefix("error: ") { message.removeFirst("error: ".count) }
        guard !message.isEmpty else { return nil }
        return message.count > maxLength ? message.prefix(maxLength) + "…" : message
    }

    private static let logPrefix = #"^[EWIF]\d{4} \d\d:\d\d:\d\d\.\d+\s+\d+ [^\]\s]+\] "#

    /// What kubectl adds under "executable … not found". The line above it has the reason.
    private static let boilerplate = ["you are trying to use a client-go credential plugin",
                                      "To learn more about this feature", "#client-go-credential-plugins"]

    private static let hidden: [(String, String)] = [
        // A name and password in an address.
        (#"://[^\s/"'@]*@"#, "://"),
        (#"\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]{16,}"#, "$1 [hidden]"),
        // A JSON web token: service accounts and most sign-in services use them.
        (#"\beyJ[A-Za-z0-9_-]{5,}(\.[A-Za-z0-9_-]*){0,2}"#, "[hidden]"),
        (#"(k8s-aws-v1\.)[A-Za-z0-9_-]+"#, "$1[hidden]"),
        // token=…, "password": "…". After a colon only a long word: kubectl also
        // writes sentences such as "getting token: exec: not found".
        (#"("?\b[a-z0-9_-]*(token|password|passwd|secret|api[_-]?key)"?\s*(=\s*"?|:\s*"))(?!\[hidden\])[^\s"',;&]{4,}"#,
         "$1[hidden]"),
        (#"(\b[a-z0-9_-]*(token|password|passwd|secret|api[_-]?key):\s*)(?!\[hidden\])[^\s"',;&]{12,}"#, "$1[hidden]"),
    ]

    /// The logins in the kubeconfig, for `hiding`.
    static func knownSecrets() -> [String] {
        guard let config = try? KubeConfig.load() else { return [] }
        return config.users.flatMap { [$0.token, $0.password].compactMap { $0 } }
    }
}

/// Collects what a process writes on one pipe, to the last byte.
///
/// The handler and the final read are on different threads. Everything goes
/// through one lock, so nothing is lost between them and nothing reads a
/// descriptor that has been closed.
final class PipeText: @unchecked Sendable {
    private static let limit = 64 * 1024
    private let handle: FileHandle
    private let lock = NSLock()
    private var data = Data()
    private var finished = false

    init(_ pipe: Pipe) { handle = pipe.fileHandleForReading }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }

    /// `onText` gets each new piece, on a background thread.
    func start(_ onText: @escaping @Sendable (String) -> Void) {
        handle.readabilityHandler = { [weak self] _ in
            guard let self, let piece = self.read(), !piece.isEmpty else { return }
            onText(String(decoding: piece, as: UTF8.self))
        }
    }

    private func read() -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return nil }
        let piece = handle.availableData
        if piece.isEmpty { handle.readabilityHandler = nil }
        keep(piece)
        return piece
    }

    /// Read what is still in the pipe, without waiting for more, and close it.
    /// Not to the end of the file: a helper kubectl started may live on and hold
    /// the pipe open.
    func finish() {
        handle.readabilityHandler = nil
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        let descriptor = handle.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            keep(Data(buffer[0..<count]))
        }
        try? handle.close()
    }

    private func keep(_ piece: Data) {
        data += piece
        if data.count > Self.limit { data = Data(data.suffix(Self.limit)) }
    }
}

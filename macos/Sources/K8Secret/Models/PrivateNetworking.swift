import Foundation

/// The only place network sessions get their settings.
///
/// `URLSessionConfiguration.default` keeps every cacheable response in
/// `~/Library/Caches/<bundle id>/Cache.db`, unencrypted, together with the
/// request that fetched it. For this app that means secrets, and the login token
/// in the `Authorization` header. It also keeps cookies in
/// `~/Library/HTTPStorages`, and some API server front ends set session cookies.
/// Versions up to 0.7.1 did both.
enum PrivateNetworking {

    /// Settings that keep nothing on disk: no response cache, no cookies.
    ///
    /// kubectl has no cookie jar either, so no cluster depends on one.
    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        return config
    }

    /// For requests that need no delegate, in place of `URLSession.shared`.
    static let session = URLSession(configuration: configuration())

    /// Takes the disk away from the process-wide cache as well, so a system
    /// framework that uses it cannot bring the folder back.
    static func turnOffSharedDiskCache() {
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, directory: nil)
    }

    // MARK: - What older versions left behind

    /// The network stores macOS keeps for one app, named by its bundle identifier.
    static func storedPaths(bundleIdentifier id: String, library: URL) -> [URL] {
        // The name becomes part of a path that is deleted. Anything that is not
        // a plain bundle identifier gets nothing deleted.
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")
        guard id.contains("."), !id.hasPrefix("."), !id.contains(".."),
              id.unicodeScalars.allSatisfy(allowed.contains) else { return [] }

        let storages = library.appendingPathComponent("HTTPStorages")
        return [
            library.appendingPathComponent("Caches").appendingPathComponent(id),
            storages.appendingPathComponent(id),
            storages.appendingPathComponent(id + ".binarycookies"),
        ]
    }

    /// Deletes them. Runs at every start, before the first request: this version
    /// writes nothing there, so normally there is nothing to find, and going back
    /// to an older version and forward again is covered too.
    ///
    /// Returns what could not be deleted.
    @discardableResult
    static func removeStoredData(bundleIdentifier: String?, library: URL) -> [URL] {
        guard let bundleIdentifier else { return [] }
        let fm = FileManager.default
        return storedPaths(bundleIdentifier: bundleIdentifier, library: library).filter { url in
            do {
                try fm.removeItem(at: url)
                return false
            } catch CocoaError.fileNoSuchFile {
                return false
            } catch {
                k8sTrace("old network data: could not delete \(url.path) — \(error.localizedDescription)")
                return true
            }
        }
    }
}

/// Plaintext HTTP is for this Mac only.
///
/// App Transport Security cannot say this for us (see Info.plist.template for why
/// it is off), so the app does. `kubectl proxy` and other servers on this Mac keep
/// working; a token or a secret never crosses a network unencrypted.
enum PlaintextRule {
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "http" else { return true }
        return isThisMac(url.host ?? "")
    }

    static func isThisMac(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" { return true }
        // Parsed, not compared as text: "127.0.0.1.example.com" is a name that
        // anyone can point anywhere.
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 { return UInt32(bigEndian: v4.s_addr) >> 24 == 127 }
        return host == "::1"
    }

    static func refusal(host: String) -> K8sError {
        .networkError("\(host) is set to plain http:// in your kubeconfig. \(AppConstants.appName) would have to send "
                      + "your login and your secrets over the network unencrypted, so it did not connect. "
                      + "Use https://, or run `kubectl proxy` and connect to http://localhost.")
    }
}

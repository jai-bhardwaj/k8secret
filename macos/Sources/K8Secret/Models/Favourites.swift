import Foundation

/// Starred namespaces and resources, per cluster (issue #11).
///
/// A namespace or list with a hundred entries hides the five you work with
/// every day. Starring one pins it to the top of its list. Pods are left out
/// on purpose: they are replaced on every rollout, so a starred pod would be
/// gone by the next deploy.
struct Favourites: Equatable {
    enum Kind: String, CaseIterable {
        case namespace, deployment, cronjob, service, ingress, secret, configmap
    }

    private(set) var keys: Set<String> = []

    init(keys: Set<String> = []) { self.keys = keys }

    static func key(_ kind: Kind, namespace: String, name: String) -> String {
        "\(kind.rawValue)|\(namespace)|\(name)"
    }

    func contains(_ kind: Kind, namespace: String, name: String) -> Bool {
        keys.contains(Self.key(kind, namespace: namespace, name: name))
    }

    mutating func toggle(_ kind: Kind, namespace: String, name: String) {
        let key = Self.key(kind, namespace: namespace, name: name)
        if keys.remove(key) == nil { keys.insert(key) }
    }

    /// Starred items first, everything else after, each group keeping the
    /// order it came in so the list does not reshuffle around them.
    func pinned<T>(_ items: [T], _ kind: Kind,
                   namespace: (T) -> String, name: (T) -> String) -> [T] {
        guard !keys.isEmpty else { return items }
        var starred: [T] = []
        var rest: [T] = []
        for item in items {
            if contains(kind, namespace: namespace(item), name: name(item)) {
                starred.append(item)
            } else {
                rest.append(item)
            }
        }
        return starred + rest
    }

    // MARK: Persistence — one list per kubeconfig context, like the cluster tint.

    static func defaultsKey(for context: String) -> String { "favourites.\(context)" }

    static func load(for context: String, from defaults: UserDefaults = .standard) -> Favourites {
        Favourites(keys: Set(defaults.stringArray(forKey: defaultsKey(for: context)) ?? []))
    }

    func save(for context: String, to defaults: UserDefaults = .standard) {
        let key = Self.defaultsKey(for: context)
        if keys.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(keys.sorted(), forKey: key)
        }
    }
}

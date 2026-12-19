import SwiftUI

/// The key cluster window's state, for menu bar commands.
struct ClusterStateKey: FocusedValueKey {
    typealias Value = AppState
}

extension FocusedValues {
    var clusterState: AppState? {
        get { self[ClusterStateKey.self] }
        set { self[ClusterStateKey.self] = newValue }
    }
}

/// Real menus for what used to be hidden buttons and sidebar clicks only:
/// Go (⌘1–⌘9, ⌘K), Cluster (⌘R, switch cluster, namespace), View (⌘\) and
/// Settings (⌘,). Each acts on the key window's cluster and is disabled when
/// no cluster window is key.
struct ClusterCommands: Commands {
    @FocusedValue(\.clusterState) private var state

    /// Sidebar order, so ⌘1–⌘9 match top to bottom.
    private static let destinations: [(String, AppDestination)] = [
        ("Overview", .overview),
        ("Deployments", .resource(.deployments)),
        ("Pods", .resource(.pods)),
        ("CronJobs", .resource(.cronjobs)),
        ("Services", .resource(.services)),
        ("Ingresses", .resource(.ingresses)),
        ("Secrets", .resource(.secrets)),
        ("ConfigMaps", .resource(.configmaps)),
        ("Events", .events),
    ]

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { state?.settingsOpen = true }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(state == nil)
        }

        CommandGroup(before: .toolbar) {
            Button("Toggle Sidebar") { state?.toggleSidebar() }
            .keyboardShortcut("\\", modifiers: .command)
            .disabled(state == nil)
            Divider()
        }

        CommandMenu("Go") {
            ForEach(Array(Self.destinations.enumerated()), id: \.offset) { index, entry in
                Button(entry.0) {
                    guard let state else { return }
                    Task { await state.selectDestination(entry.1) }
                }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                .disabled(state == nil)
            }
            Divider()
            Button("Jump to Resource…") { state?.paletteOpen.toggle() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(state == nil)
        }

        CommandMenu("Cluster") {
            Button("Refresh") {
                guard let state else { return }
                Task { await state.refreshCurrentDestination() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(state == nil)
            Divider()
            Button("Choose Namespace…") { state?.namespaceMenuOpen = true }
                .disabled(state == nil)
            Button("Switch Cluster…") { state?.openClusterSwitcher(fromToolbar: true) }
                .keyboardShortcut("k", modifiers: [.control, .command])
                .disabled(state == nil)
            // ⌃⌘1–⌃⌘9: straight to a cluster, in kubeconfig order, so the
            // same number always means the same cluster.
            if let state, state.availableContexts.count > 1 {
                Divider()
                ForEach(Array(state.availableContexts.prefix(9).enumerated()), id: \.element) { index, ctx in
                    Button(ctx == state.context ? "\(ctx)  ✓" : ctx) {
                        Task { await state.switchContext(ctx) }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.control, .command])
                }
            }
        }
    }
}

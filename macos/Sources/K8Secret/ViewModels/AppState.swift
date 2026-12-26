import SwiftUI

@MainActor
@Observable
final class AppState {
    // Connection
    var context: String = "" {
        didSet {
            if context != oldValue {
                favourites = Favourites.load(for: context)
                leaveCluster(oldValue)
            }
        }
    }
    var availableContexts: [String] = []
    /// The cluster refused to list its namespaces (403). The window then works
    /// in one namespace at a time and asks for nothing cluster-wide.
    var namespaceListRefused = false
    /// Counts calls to `connect`, so a slow answer from a cluster the user has
    /// since left cannot name the window after it.
    private var connectAttempt = 0
    /// Such an account usually may not read nodes either; ask once, not every 15 s.
    private var clusterMetricsRefused = false
    var connectionState: ConnectionState = .connecting
    var k8sVersion: String = ""
    var clusterUser: String = ""

    // Cluster metrics
    var clusterCPUPercent: Int = 0
    var clusterMemPercent: Int = 0
    var clusterCPUUsed: String = ""
    var clusterCPUTotal: String = ""
    var clusterMemUsed: String = ""
    var clusterMemTotal: String = ""

    // Resource type
    var selectedResourceType: ResourceType = .deployments
    /// Where the window is looking. Overview and Events are destinations that
    /// aren't resource lists; when a resource is selected the two stay in sync.
    var selectedDestination: AppDestination = .overview
    /// "All namespaces" scope: lists aggregate across every namespace and rows
    /// carry a namespace badge. Selecting an item scopes back into its own
    /// namespace so detail panes are always unambiguous.
    var allNamespaces = false
    /// Per-context cluster color — the "am I in prod?" glance. Persisted per
    /// context name; loaded on connect and on context switch.
    var clusterTint: Theme.ClusterTint = .ocean
    /// Sidebar rail collapse (56pt icon rail vs 208pt full sidebar). Persisted
    /// app-wide — it's a workspace preference, not a per-context one.
    /// Whether the open cluster switcher hangs from the toolbar pill (true) or
    /// rises from the status bar (false).
    var clusterSwitcherFromToolbar = false

    func openClusterSwitcher(fromToolbar: Bool) {
        clusterSwitcherFromToolbar = fromToolbar
        clusterSwitcherOpen.toggle()
    }

    /// Bumped by ⌘\ and the toolbar's sidebar button. The sidebar decides what
    /// a toggle means: collapse or expand when the window has room, open or
    /// close the flyout when a narrow window has forced the rail.
    var sidebarToggleRequest = 0
    func toggleSidebar() { sidebarToggleRequest += 1 }

    var sidebarCollapsed = UserDefaults.standard.bool(forKey: "sidebarCollapsed") {
        didSet { UserDefaults.standard.set(sidebarCollapsed, forKey: "sidebarCollapsed") }
    }
    /// ⌘K overlay visibility — lives here so the palette can be summoned from
    /// menu commands and dismissed from anywhere.
    var paletteOpen = false
    /// Sheet/tab state hoisted from the views so it survives selection changes
    /// and can be driven by the debug tour (UITestTour).
    var settingsOpen = false
    /// Status-bar cluster switcher panel (the VS Code quick-pick pattern).
    var clusterSwitcherOpen = false
    var namespaceMenuOpen = false

    /// The clusters this person actually works in, most recent first. With a
    /// hundred contexts in a merged kubeconfig, alphabetical order buries the
    /// four that matter.
    static let recentContextsKey = "cluster.recentContexts"
    static var recentContexts: [String] {
        UserDefaults.standard.stringArray(forKey: recentContextsKey) ?? []
    }
    static func rememberRecentContext(_ ctx: String) {
        var list = recentContexts.filter { $0 != ctx }
        list.insert(ctx, at: 0)
        UserDefaults.standard.set(Array(list.prefix(8)), forKey: recentContextsKey)
    }
    /// Which stop of the guided tour is showing, or nil when it isn't running.
    var tourStep: Int?
    /// How far the launch sequence's checklist has got. Driven by `connect`,
    /// so the steps describe work that actually happened.
    var launchPhase = 0
    /// Compact (single-pane) navigation: below ~780pt the prototype shows the
    /// list OR the detail, never both; selecting a row pushes the detail.
    var compactShowDetail = false
    var secretExportOpen = false
    var podDetailTab: PodDetailView.DetailTab = .overview
    var deploymentDetailTab: DeploymentDetailView.DetailTab = .overview

    /// Starred namespaces and resources for this context, pinned to the top
    /// of their lists (issue #11).
    private(set) var favourites = Favourites()

    /// What the namespace picker shows as the current scope.
    var namespaceScopeName: String {
        allNamespaces ? "All namespaces" : (selectedNamespace?.name ?? "—")
    }

    func isFavourite(_ kind: Favourites.Kind, namespace: String = "", name: String) -> Bool {
        favourites.contains(kind, namespace: namespace, name: name)
    }

    func toggleFavourite(_ kind: Favourites.Kind, namespace: String = "", name: String) {
        favourites.toggle(kind, namespace: namespace, name: name)
        favourites.save(for: context)
    }

    // Data
    var namespaces: [K8sNamespace] = []
    var secrets: [K8sSecret] = []
    var secretData: [K8sKeyValue] = []
    /// `resourceVersion` the open secret was read at, used to make saves conditional.
    var secretResourceVersion: String?
    var deployments: [K8sDeployment] = []
    var pods: [K8sPod] = []
    var podMetrics: [String: PodMetrics] = [:]  // keyed by pod id, "namespace/name"
    var services: [K8sService] = []
    var configMaps: [K8sConfigMap] = []
    var cronJobs: [K8sCronJob] = []
    /// Recent Jobs in scope, keyed to their owning CronJob for run history.
    var cronJobRuns: [K8sJob] = []
    /// The scope each list was last loaded for ("context|namespace"). The
    /// sidebar counts are only true for the *current* scope: after a namespace
    /// switch the untouched arrays still hold the old namespace's rows, and
    /// showing their length claimed 6 deployments in a namespace with 2.
    var listScopeStamp: [ResourceType: String] = [:]

    /// The scope key lists are stamped with.
    var currentScopeKey: String {
        "\(context)|\(allNamespaces ? "*" : (selectedNamespace?.name ?? "—"))"
    }

    /// Why a list could not be read, and for which scope. Without it a refused
    /// list looked like an empty one: "No Deployments" where there were six.
    private struct ListFailure { let scope: String; let reason: String }
    private var listFailures: [ResourceType: ListFailure] = [:]

    /// The reason to show in place of the list; nil when there are rows to show
    /// or the read was fine.
    func listFailure(for type: ResourceType) -> String? {
        guard let failure = listFailures[type], failure.scope == currentScopeKey,
              loadedCount(for: type) == 0 else { return nil }
        return failure.reason
    }

    /// "12 in payments", or no number at all when the list could not be read.
    func listSubtitle(for type: ResourceType) -> String {
        let place = allNamespaces ? "across all namespaces" : "in " + (selectedNamespace?.name ?? "—")
        return listFailure(for: type) == nil ? "\(loadedCount(for: type)) \(place)" : "not readable \(place)"
    }

    private func emptyList(_ type: ResourceType) {
        switch type {
        case .secrets: secrets = []
        case .deployments: deployments = []
        case .pods: pods = []
        case .services: services = []
        case .configmaps: configMaps = []
        case .cronjobs: cronJobs = []
        case .ingresses: ingresses = []
        }
    }

    /// Counts for every rail item in the current scope, so the rail is
    /// complete rather than filling in as you visit each list.
    var sidebarCounts: [ResourceType: Int] = [:]
    private var sidebarCountsScope = ""

    /// One list per type, for the counts beside the rail's items. The prototype
    /// shows a number on every item at all times; the app only knew the length
    /// of lists you had already opened, so the rail filled in as you wandered
    /// and emptied again whenever you changed namespace.
    func loadSidebarCounts() async {
        let scope = currentScopeKey
        guard selectedNamespace != nil || allNamespaces else { return }

        // The counts need every list anyway, so keep the lists: opening any
        // screen in this scope then shows its rows at once and refreshes in
        // the background, instead of waiting on a fresh read each time.
        // (The counts used to fetch all seven lists and throw them away.)
        async let secrets = try? listScoped { [client] in try await client.listSecrets(namespace: $0) }
        async let deployments = try? listScoped { [client] in try await client.listDeployments(namespace: $0) }
        async let pods = try? listScoped { [client] in try await client.listPods(namespace: $0) }
        async let services = try? listScoped { [client] in try await client.listServices(namespace: $0) }
        async let configMaps = try? listScoped { [client] in try await client.listConfigMaps(namespace: $0) }
        async let cronJobs = try? listScoped { [client] in try await client.listCronJobs(namespace: $0) }
        async let ingresses = try? listScoped { [client] in try await client.listIngresses(namespace: $0) }
        let (sec, dep, pod, svc, cm, cj, ing) = await (secrets, deployments, pods, services, configMaps, cronJobs, ingresses)

        // The scope can change while seven lists are in flight; counts for a
        // namespace the user has left are worse than none.
        guard scope == currentScopeKey else { return }
        var counted: [ResourceType: Int] = [:]
        counted[.secrets] = sec?.count
        counted[.deployments] = dep?.count
        counted[.pods] = pod?.count
        counted[.services] = svc?.count
        counted[.configmaps] = cm?.count
        counted[.cronjobs] = cj?.count
        counted[.ingresses] = ing?.count
        setIfChanged(\.sidebarCounts, counted)
        sidebarCountsScope = scope

        // Prefill the lists not on screen. The one on screen has its own
        // load, watch and selection, so it is left alone.
        let onScreen: ResourceType? = {
            if case .resource(let t) = selectedDestination { return t }
            return nil
        }()
        func prefill<T>(_ type: ResourceType, _ list: [T]?, _ assign: ([T]) -> Void) {
            guard type != onScreen, let list else { return }
            assign(list)
            listScopeStamp[type] = scope
            listFailures[type] = nil
        }
        prefill(.secrets, sec) { self.secrets = $0 }
        prefill(.deployments, dep) { self.deployments = $0 }
        prefill(.pods, pod) { self.pods = $0 }
        prefill(.services, svc) { self.services = $0 }
        prefill(.configmaps, cm) { self.configMaps = $0 }
        prefill(.cronjobs, cj) { self.cronJobs = $0 }
        prefill(.ingresses, ing) { self.ingresses = $0 }
    }

    /// Count for the sidebar: the loaded length when that list belongs to the
    /// scope on screen, otherwise nil so the badge stays empty rather than lying.
    func sidebarCount(for type: ResourceType) -> Int? {
        // A list open right now is the freshest answer; otherwise the counts
        // fetched for this scope, if they are still for this scope.
        if listScopeStamp[type] == currentScopeKey {
            return loadedCount(for: type)
        }
        if sidebarCountsScope == currentScopeKey, let counted = sidebarCounts[type] {
            return counted
        }
        return nil
    }

    private func loadedCount(for type: ResourceType) -> Int {
        switch type {
        case .deployments: return deployments.count
        case .pods: return pods.count
        case .cronjobs: return cronJobs.count
        case .services: return services.count
        case .ingresses: return ingresses.count
        case .secrets: return secrets.count
        case .configmaps: return configMaps.count
        }
    }
    var ingresses: [K8sIngress] = []
    var clusterEvents: [K8sEvent] = []
    /// Why the one namespace's events could not be read; nil when they were.
    var clusterEventsError: String?
    var configMapData: [K8sKeyValue] = []
    /// `resourceVersion` the open configmap was read at; every save sends it.
    var configMapResourceVersion: String?
    /// Why the selected ConfigMap could not be read; nil when it was. An empty
    /// pane would otherwise claim that it has no keys.
    var configMapLoadError: String?
    var loadingConfigMapData = false
    var events: [K8sEvent] = []
    var podLogs: String = ""
    var rawYAML: String = ""

    // Selection
    var selectedNamespace: K8sNamespace?
    var selectedSecret: K8sSecret? {
        didSet {
            // The old values go with the old name, before the new ones arrive
            // or fail to: they must never show, copy or export under another.
            if oldValue?.id != selectedSecret?.id { dropSecretValues() }
        }
    }
    var selectedDeployment: K8sDeployment?
    var selectedPod: K8sPod?
    var selectedService: K8sService?
    var selectedConfigMap: K8sConfigMap?
    var selectedCronJob: K8sCronJob?
    var selectedIngress: K8sIngress?

    // Search
    var namespaceSearch: String = ""
    var secretSearch: String = ""
    var kvSearch: String = ""
    var deploymentSearch: String = ""
    var podSearch: String = ""
    var serviceSearch: String = ""
    var configMapSearch: String = ""
    var cronJobSearch: String = ""
    var ingressSearch: String = ""

    // Edit state
    var editingKey: K8sKeyValue?
    var isAddingKey = false
    var editValue = ""
    var showBulkImport = false
    var showYAMLEditor = false
    var yamlResourcePath: String = ""

    /// The YAML editor's unsaved text, for the resource at `path`. Held here,
    /// not in the editor view, so a declined confirmation, a refused Apply or
    /// the panel being torn down never takes the user's edits with it.
    struct YAMLDraft: Equatable {
        let path: String
        var text: String
    }
    /// One per cluster and resource: the same path names another object in
    /// another cluster, and must never be offered this one's text.
    private var yamlDrafts: [String: YAMLDraft] = [:]
    var yamlDraft: YAMLDraft? {
        get { yamlDrafts["\(context)|\(yamlResourcePath)"] }
        set { yamlDrafts["\(context)|\(yamlResourcePath)"] = newValue }
    }
    /// The cluster `rawYAML` was read from; an Apply goes nowhere else.
    private var yamlContext: String?

    /// The window has moved from `old` to another cluster. A question asked, or
    /// an editor opened, about the old one must not be answered in the new one.
    private func leaveCluster(_ old: String) {
        cancelConfirmation()
        guard showYAMLEditor || !yamlResourcePath.isEmpty else { return }
        let hadEdits = showYAMLEditor && yamlDrafts["\(old)|\(yamlResourcePath)"] != nil
        showYAMLEditor = false
        yamlResourcePath = ""
        yamlContext = nil
        rawYAML = ""
        loadingYAML = false
        if hadEdits {
            showToast("The YAML editor was closed because you switched cluster. Edits you had not applied are back when you open it again in \(old).")
        }
    }

    // Changes
    var modifications: [String: String] = [:]
    var deletions: Set<String> = []
    var additions: [String: String] = [:]

    /// Staged edits set aside when the user moves to another secret, namespace,
    /// resource type or cluster, keyed by `secretKey`. Navigating used to wipe
    /// them without a word; now they come back when that secret is opened
    /// again, still tied to the resourceVersion they were made against so the
    /// conditional write can still refuse a stale Apply.
    struct ParkedSecretEdits {
        var modifications: [String: String]
        var deletions: Set<String>
        var additions: [String: String]
        var resourceVersion: String?
    }
    private(set) var parkedSecretEdits: [String: ParkedSecretEdits] = [:]
    /// The secret the shown values (and so any staged edits) belong to.
    private var loadedSecretKey: String?
    /// Why the selected secret could not be read; nil when it was, or is loading.
    private(set) var secretLoadError: String?
    /// Counts loads, so a late reply to an earlier one is ignored.
    private var secretLoad = 0

    /// Whether the values held belong to the selected secret.
    var secretIsLoaded: Bool {
        selectedSecret.map { secretKey($0) == loadedSecretKey } ?? false
    }

    private func dropSecretValues() {
        parkChanges()
        secretLoad += 1
        loadingData = false
        loadedSecretKey = nil
        secretLoadError = nil
        secretData = []
        secretResourceVersion = nil
    }

    func secretKey(_ secret: K8sSecret) -> String {
        "\(context)|\(secret.namespace)|\(secret.name)"
    }

    func hasParkedEdits(_ secret: K8sSecret) -> Bool {
        parkedSecretEdits[secretKey(secret)] != nil
    }

    /// Set staged edits aside instead of dropping them (see `parkedSecretEdits`).
    private func parkChanges() {
        defer { clearChanges() }
        guard hasChanges, let key = loadedSecretKey else { return }
        parkedSecretEdits[key] = ParkedSecretEdits(
            modifications: modifications, deletions: deletions,
            additions: additions, resourceVersion: secretResourceVersion)
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let name = parts.count == 3 ? "\(parts[2]) in \(parts[1])" : "the secret"
        showToast("\(changeCount) unapplied change\(changeCount == 1 ? "" : "s") to \(name) kept — they'll be back when you open it again.")
    }

    // Liveness
    //
    // Polling and watch failures were swallowed by `try?`, so a window could sit
    // showing minutes-old data with a green "connected" dot and no way to tell.
    // These let the UI say when data last arrived and whether updates are still
    // flowing.
    var lastUpdated: Date?
    var liveUpdatesInterrupted = false
    /// The login may not read this list, so nothing is updating or reconnecting.
    var liveUpdatesRefused = false

    /// What the status bar says when updates are not flowing; nil when they are.
    var liveUpdatesProblem: String? {
        if liveUpdatesRefused { return "Not updating" }
        return liveUpdatesInterrupted ? "Live updates reconnecting…" : nil
    }

    // Loading states
    var loadingSecrets = false
    var loadingData = false
    var loadingDeployments = false
    var loadingPods = false
    var loadingServices = false
    var loadingConfigMaps = false
    var loadingCronJobs = false
    var loadingIngresses = false
    var loadingClusterEvents = false
    var loadingLogs = false
    var loadingYAML = false
    var saving = false
    var scaling = false
    var rollingOut = false
    var rolloutProgress: String = ""
    /// Which deployment the rollout poll is watching. A rollout outlives the
    /// user's attention — they can scale one deployment and go look at another —
    /// so progress has to say who it belongs to rather than being read as
    /// belonging to whatever happens to be selected.
    var rolloutDeploymentId: String?

    /// Whether the rollout banner belongs on screen right now: something is
    /// rolling out *and* it is the deployment being looked at.
    var showsRolloutBanner: Bool {
        rollingOut && rolloutDeploymentId != nil && rolloutDeploymentId == selectedDeployment?.id
    }

    // Polling
    private var pollTask: Task<Void, Never>?
    private var detailPollTask: Task<Void, Never>?
    private var metricsPollTask: Task<Void, Never>?
    private var podWatchTask: Task<Void, Never>?
    private var clusterMetricsPollTask: Task<Void, Never>?

    // Confirmation
    var confirmAction: ConfirmAction?

    // Toast
    var toastMessage: String?
    var toastIsError = false

    // Initial context for this window
    var initialContext: String?

    // Client
    let client = K8sClient()

    init(initialContext: String? = nil) {
        self.initialContext = initialContext
        // The canvas has to be this cluster's color on the very first frame.
        // Which cluster we are about to reach is already known from disk, so
        // its tint is too — waiting for connect() to resolve the context meant
        // the window opened in the default blue and then changed color while
        // the launch was still playing.
        let known = initialContext ?? UserDefaults.standard.string(forKey: Self.lastContextKey)
        if let known, !known.isEmpty {
            context = known
            loadClusterTint()
            favourites = Favourites.load(for: known)
        }
    }

    struct ConfirmAction: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let confirmLabel: String
        let destructive: Bool
        let action: () async -> Void
        /// Run when the user answers "no" — by the Cancel button, Escape, or
        /// clicking the scrim. A caller that armed something in anticipation
        /// needs to hear about the answer it did not get, and until this
        /// existed the replica stepper stayed armed forever and went dead.
        var onCancel: (() -> Void)?
    }

    /// Dismiss a pending confirmation as declined. Every route out that isn't
    /// the confirm button goes through here, so none of them can forget.
    func cancelConfirmation() {
        let pending = confirmAction
        confirmAction = nil
        pending?.onCancel?()
    }

    /// Ask before doing something irreversible. Presented centrally by `ContentView`.
    func confirm(
        title: String,
        message: String,
        confirmLabel: String,
        destructive: Bool = true,
        onCancel: (() -> Void)? = nil,
        action: @escaping () async -> Void
    ) {
        // Never replace a confirmation the user hasn't answered yet.
        //
        // Any path that fires twice — a control that commits on both Return and
        // blur, a double click, a re-entrant callback — used to overwrite the
        // pending dialog with a second one. What the user saw was a confirmation
        // appearing twice, and answering one of them acted on an action they
        // hadn't read. Dropping the duplicate is right in every one of those
        // cases: the first request is the one the user initiated.
        //
        // The dropped request still has to be told it was dropped, or a caller
        // that armed itself for this attempt stays armed with no dialog coming.
        guard confirmAction == nil else {
            onCancel?()
            return
        }

        confirmAction = ConfirmAction(
            title: title,
            message: message,
            confirmLabel: confirmLabel,
            destructive: destructive,
            action: action,
            onCancel: onCancel
        )
    }

    /// Best-effort guess that the current context is production, used only to *add*
    /// friction — never to remove it. A false positive costs one extra click; a
    /// false negative leaves behaviour exactly as it would be otherwise.
    var looksLikeProduction: Bool { Self.looksLikeProduction(context) }

    static func looksLikeProduction(_ contextName: String) -> Bool {
        let name = contextName.lowercased()
        return ["prod", "production", "prd", "live"].contains { token in
            name == token
                || name.hasPrefix("\(token)-") || name.hasSuffix("-\(token)")
                || name.contains("-\(token)-") || name.contains("/\(token)")
        }
    }

    private var productionWarning: String {
        looksLikeProduction ? "\n\nThis context (\(context)) looks like production." : ""
    }

    enum ConnectionState: Equatable {
        case connecting
        case connected
        case disconnected(String)
    }

    var hasChanges: Bool {
        !modifications.isEmpty || !deletions.isEmpty || !additions.isEmpty
    }

    var changeCount: Int {
        modifications.count + deletions.count + additions.count
    }

    // MARK: - Filtered lists

    // Every list but pods puts starred rows first; pods come and go with each
    // rollout, so there is nothing stable to star.

    var filteredNamespaces: [K8sNamespace] {
        let list = namespaceSearch.isEmpty ? namespaces
            : namespaces.filter { $0.name.localizedCaseInsensitiveContains(namespaceSearch) }
        return favourites.pinned(list, .namespace, namespace: { _ in "" }, name: \.name)
    }

    var filteredSecrets: [K8sSecret] {
        let list = secretSearch.isEmpty ? secrets : secrets.filter {
            $0.name.localizedCaseInsensitiveContains(secretSearch) ||
            $0.type.localizedCaseInsensitiveContains(secretSearch)
        }
        return favourites.pinned(list, .secret, namespace: \.namespace, name: \.name)
    }

    var filteredDeployments: [K8sDeployment] {
        let list = deploymentSearch.isEmpty ? deployments : deployments.filter {
            $0.name.localizedCaseInsensitiveContains(deploymentSearch) ||
            $0.images.joined(separator: " ").localizedCaseInsensitiveContains(deploymentSearch)
        }
        return favourites.pinned(list, .deployment, namespace: \.namespace, name: \.name)
    }

    /// Set from the Overview's "Pods healthy" card: show only the pods that
    /// aren't healthy. Cleared on leaving the list, or from its chip.
    var podsUnhealthyOnly = false

    var filteredPods: [K8sPod] {
        let pods = podsUnhealthyOnly ? self.pods.filter { !$0.isHealthy } : self.pods
        if podSearch.isEmpty { return pods }
        return pods.filter {
            $0.name.localizedCaseInsensitiveContains(podSearch) ||
            $0.phase.localizedCaseInsensitiveContains(podSearch) ||
            $0.nodeName.localizedCaseInsensitiveContains(podSearch)
        }
    }

    var filteredServices: [K8sService] {
        let list = serviceSearch.isEmpty ? services : services.filter {
            $0.name.localizedCaseInsensitiveContains(serviceSearch) ||
            $0.type.localizedCaseInsensitiveContains(serviceSearch)
        }
        return favourites.pinned(list, .service, namespace: \.namespace, name: \.name)
    }

    var filteredConfigMaps: [K8sConfigMap] {
        let list = configMapSearch.isEmpty ? configMaps
            : configMaps.filter { $0.name.localizedCaseInsensitiveContains(configMapSearch) }
        return favourites.pinned(list, .configmap, namespace: \.namespace, name: \.name)
    }

    var filteredCronJobs: [K8sCronJob] {
        let list = cronJobSearch.isEmpty ? cronJobs : cronJobs.filter {
            $0.name.localizedCaseInsensitiveContains(cronJobSearch) ||
            $0.schedule.localizedCaseInsensitiveContains(cronJobSearch)
        }
        return favourites.pinned(list, .cronjob, namespace: \.namespace, name: \.name)
    }

    var filteredIngresses: [K8sIngress] {
        let list = ingressSearch.isEmpty ? ingresses : ingresses.filter {
            $0.name.localizedCaseInsensitiveContains(ingressSearch) ||
            $0.rules.contains { r in r.host.localizedCaseInsensitiveContains(ingressSearch) }
        }
        return favourites.pinned(list, .ingress, namespace: \.namespace, name: \.name)
    }

    /// Get metrics for a specific pod
    func metrics(for pod: K8sPod) -> PodMetrics? {
        podMetrics[pod.id]
    }

    var displayedKVs: [DisplayKV] {
        var rows: [DisplayKV] = []

        for kv in secretData {
            if deletions.contains(kv.key) {
                rows.append(DisplayKV(id: kv.key, key: kv.key, value: kv.value, status: .deleted, isBinary: kv.isBinary))
            } else if let newVal = modifications[kv.key] {
                rows.append(DisplayKV(id: kv.key, key: kv.key, value: newVal, originalValue: kv.value, status: .modified))
            } else {
                rows.append(DisplayKV(id: kv.key, key: kv.key, value: kv.value, status: .none, isBinary: kv.isBinary))
            }
        }

        for (key, value) in additions.sorted(by: { $0.key < $1.key }) {
            rows.append(DisplayKV(id: "new_\(key)", key: key, value: value, status: .added))
        }

        if !kvSearch.isEmpty {
            rows = rows.filter {
                $0.key.localizedCaseInsensitiveContains(kvSearch) ||
                // A binary value holds a description here, which names its size.
                (!$0.isBinary && $0.value.localizedCaseInsensitiveContains(kvSearch))
            }
        }

        return rows
    }

    /// What the user is looking at: cluster values with staged edits applied,
    /// staged additions included, staged deletions excluded — the export must
    /// match the screen, and say so when it differs from the cluster.
    var secretExportPairs: [(String, String)] {
        var pairs: [(String, String)] = secretData
            .filter { !$0.isBinary && !deletions.contains($0.key) }
            .map { ($0.key, modifications[$0.key] ?? $0.value) }
        for (key, value) in additions.sorted(by: { $0.key < $1.key }) {
            pairs.append((key, value))
        }
        return pairs
    }

    /// Keys a .env can't carry, named in the export instead.
    var secretExportLeftOut: [String] {
        secretData.filter { $0.isBinary && !deletions.contains($0.key) }.map(\.key)
    }

    /// Check if a key already exists in the current secret.
    func keyExists(_ key: String) -> Bool {
        secretData.contains(where: { $0.key == key }) || additions[key] != nil
    }

    // MARK: - Actions

    private static let lastContextKey = "K8Secret.lastContext"

    /// The remembered cluster, when the login file in use does not have it. No
    /// cluster was tried, so this is a question and not a failure.
    private(set) var missingContext: String?

    func connect(toContext: String? = nil) async {
        connectAttempt += 1
        let attempt = connectAttempt
        connectionState = .connecting
        missingContext = nil
        launchPhase = 0
        // Load available contexts
        let contexts = try? await client.availableContexts()
        guard attempt == connectAttempt else { return }
        if let contexts { availableContexts = contexts }
        launchPhase = 1                      // kubeconfig read
        // Priority: explicit arg > initialContext (for this window) > the cluster
        // this window already names (Retry) > saved default
        let targetContext = toContext ?? initialContext ?? (context.isEmpty ? nil : context)
            ?? UserDefaults.standard.string(forKey: Self.lastContextKey)
        // Consume initialContext so subsequent retries/switches don't force it
        if initialContext != nil && toContext == nil { initialContext = nil }
        do {
            let ctx = try await client.connect(context: targetContext)
            let refused = await client.namespaceListRefused
            guard attempt == connectAttempt else { return }
            launchPhase = 2                  // API server answered
            context = ctx
            UserDefaults.standard.set(ctx, forKey: Self.lastContextKey)
            loadClusterTint()

            // Get user and preferred namespace from the kubeconfig context
            var preferredNamespace: String?
            if var cfg = try? KubeConfig.load() {
                cfg.currentContext = ctx     // the one connected to, not the file's current one
                clusterUser = cfg.activeUser()?.name ?? ""
                preferredNamespace = cfg.activeNamespace()
            }
            // Before anything is read: with one namespace, every read is scoped to it.
            namespaceListRefused = refused
            if refused { useSingleNamespace(preferred: preferredNamespace) }
            connectionState = .connected

            // The window opens as soon as the API server answers (see
            // ContentView), so everything below fills in on screen. The first
            // reads run side by side instead of one after another: they were a
            // chain of round trips the user sat through on the launch screen.
            //
            // The Overview's own first read ran before there was a connection
            // and failed; clear that so it says "Checking…" rather than
            // "couldn't read" while the real read is in flight.
            let onOverview = selectedDestination == .overview
            if onOverview {
                overviewLoaded = false
                overviewDeploymentsError = nil
                overviewPodsError = nil
            }
            async let overviewRead: Void = onOverview ? loadOverview() : ()
            async let metricsRead: Void = loadClusterMetrics()

            // Fetch cluster info
            let ver = try? await client.getServerVersion()
            guard attempt == connectAttempt else { return }
            if let ver { k8sVersion = ver }

            if refused {
                if launchPhase == 2 { launchPhase = 3 }
                await loadResourcesForCurrentType()
                guard attempt == connectAttempt else { return }
                refreshSidebarCounts()
            } else {
                await loadNamespaces()
                guard attempt == connectAttempt else { return }
                await selectInitialNamespace(preferred: preferredNamespace)
            }
            await metricsRead
            guard attempt == connectAttempt else { return }
            startClusterMetricsPolling()
            // The window opens on Overview, whose .task fired before there was
            // a connection, so its read is redone above (overviewRead).
            await overviewRead
            guard attempt == connectAttempt else { return }
            if selectedDestination == .overview {
                startDestinationPolling(every: 10) { [weak self] in await self?.loadOverview() }
            } else if selectedDestination == .events {
                await loadClusterEvents()
            }
        } catch {
            guard attempt == connectAttempt else { return }
            if case K8sError.contextMissing(let name) = error { missingContext = name }
            connectionState = .disconnected(error.localizedDescription)
        }
    }

    func switchContext(_ newContext: String) async {
        guard newContext != context else { return }
        // A question asked about the old cluster must not be answered in the new one.
        cancelConfirmation()
        UserDefaults.standard.set(newContext, forKey: Self.lastContextKey)
        Self.rememberRecentContext(newContext)
        // Show where you're going at once: the pill, crumbs and tint change
        // before the new cluster has answered, rather than after.
        clusterSwitcherOpen = false
        context = newContext
        loadClusterTint()

        // Drop *everything* from the previous cluster before connecting to the new
        // one. Leaving deployments/pods/services behind meant that after switching
        // staging → production the window still listed the old cluster's workloads,
        // which is both wrong and a genuinely dangerous thing to act on.
        selectedNamespace = nil
        allNamespaces = false
        namespaceListRefused = false
        clusterMetricsRefused = false
        clusterCPUPercent = 0
        clusterMemPercent = 0
        clusterCPUUsed = ""
        clusterCPUTotal = ""
        clusterMemUsed = ""
        clusterMemTotal = ""
        k8sVersion = ""
        clusterUser = ""
        namespacePodCounts = [:]
        namespaceCountsAt = nil
        namespaces = []
        namespaceSearch = ""
        clearSelections()
        secrets = []
        deployments = []
        pods = []
        services = []
        configMaps = []
        cronJobs = []
        ingresses = []
        clusterEvents = []
        clusterEventsError = nil
        overviewDeployments = []
        overviewPods = []
        overviewPodMetrics = [:]
        overviewDeploymentsError = nil
        overviewPodsError = nil
        overviewErrorDetail = nil
        overviewLoaded = false

        await connect(toContext: newContext)
    }

    /// Land the user on something useful instead of an empty pane.
    ///
    /// Opening the app used to show two side-by-side placeholders — "Select a
    /// Namespace" next to "Select a Deployment" — even when the kubeconfig said
    /// exactly which namespace this context works in. That field
    /// (`activeNamespace()`) was parsed and then never read. First impression of a
    /// fresh install was an app that looked empty and asked the user to go find
    /// their own data.
    ///
    /// The app now opens on **every** namespace unless the kubeconfig context
    /// names one. Landing in `default` was a guess dressed as a decision: on
    /// most clusters `default` is the one namespace with nothing in it, so a
    /// new user's first screen was an app that looked broken, and the scope
    /// that caused it sat in the corner where they were least likely to look.
    /// All-namespaces shows the cluster the user actually has. A context that
    /// names a namespace is different — that is the user's own `kubectl`
    /// setting, stated deliberately, and it still wins.
    private func selectInitialNamespace(preferred: String?) async {
        guard shouldSelectInitialNamespace else { return }
        if let namespace = initialNamespaceChoice(preferred: preferred) {
            await selectNamespace(namespace)
        } else {
            await selectNamespaceScope(all: true)
        }
    }

    /// Work in one namespace of a cluster that will not list them: the one
    /// already open (a retry), else the kubeconfig's, else `default`.
    private func useSingleNamespace(preferred: String?) {
        allNamespaces = false
        let name = selectedNamespace?.name ?? preferred.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
        let ns = K8sNamespace(id: name, name: name, status: "Unknown")
        if !namespaces.contains(where: { $0.name == name }) { namespaces.append(ns) }
        selectedNamespace = ns
    }

    /// Open a namespace by typing its name, for clusters that will not list
    /// them. Returns false, changing nothing, when it cannot be a namespace name.
    @discardableResult
    func openNamespace(named typed: String) async -> Bool {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isNamespaceName(name) else { return false }
        let ns = namespaces.first { $0.name == name }
            ?? K8sNamespace(id: name, name: name, status: "Unknown")
        if !namespaces.contains(ns) { namespaces.append(ns) }
        await selectNamespace(ns)
        return true
    }

    /// Kubernetes' own rule (RFC 1123 label).
    nonisolated static func isNamespaceName(_ name: String) -> Bool {
        name.count <= 63
            && name.range(of: "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", options: .regularExpression) != nil
    }

    /// The one namespace cluster-wide screens must keep to, or nil for all.
    private var onlyNamespace: String? {
        namespaceListRefused ? selectedNamespace?.name : nil
    }

    /// Only auto-select when the user hasn't chosen anything yet.
    var shouldSelectInitialNamespace: Bool {
        selectedNamespace == nil && !allNamespaces && !namespaces.isEmpty
    }

    /// The namespace the kubeconfig context names, if it names one that exists.
    /// Anything else means all namespaces, so this no longer falls back to
    /// `default` or to whichever namespace happened to be listed first.
    func initialNamespaceChoice(preferred: String?) -> K8sNamespace? {
        guard let preferred else { return nil }
        return namespaces.first { $0.name == preferred }
    }

    func loadNamespaces() async {
        let attempt = connectAttempt
        do {
            let listed = try await client.listNamespaces()
            guard attempt == connectAttempt else { return }
            namespaces = listed
            if launchPhase == 2 { launchPhase = 3 }   // namespaces in hand
        } catch {
            guard attempt == connectAttempt else { return }
            showToast("Failed to load namespaces: \(error.localizedDescription)", isError: true)
        }
    }

    func loadClusterTint() {
        let raw = UserDefaults.standard.string(forKey: "clusterTint.\(context)") ?? ""
        clusterTint = Theme.ClusterTint(rawValue: raw) ?? .ocean
    }

    func setClusterTint(_ tint: Theme.ClusterTint) {
        clusterTint = tint
        UserDefaults.standard.set(tint.rawValue, forKey: "clusterTint.\(context)")
    }

    /// Refresh the rail's counts alongside the list, whenever the scope moves.
    private func refreshSidebarCounts() {
        Task { await loadSidebarCounts() }
    }

    /// Go to the namespace of something the user picked. When it is the open one
    /// already, nothing is thrown away and read again.
    func enterNamespace(_ name: String) async {
        if allNamespaces { await selectNamespaceScope(all: false) }
        guard selectedNamespace?.name != name,
              let ns = namespaces.first(where: { $0.name == name }) else { return }
        await selectNamespace(ns)
    }

    func selectNamespace(_ ns: K8sNamespace) async {
        if allNamespaces { allNamespaces = false }
        selectedNamespace = ns
        clearSelections()
        if namespaceListRefused { await reloadSingleNamespaceScreens() }
        await loadResourcesForCurrentType()
        refreshSidebarCounts()
    }

    /// Overview, Events and the menu's counts normally span the cluster, so a
    /// namespace change leaves them alone. With one namespace they follow it.
    private func reloadSingleNamespaceScreens() async {
        overviewDeployments = []
        overviewPods = []
        overviewPodMetrics = [:]
        overviewDeploymentsError = nil
        overviewPodsError = nil
        overviewErrorDetail = nil
        overviewLoaded = false
        clusterEvents = []
        clusterEventsError = nil
        namespacePodCounts = [:]
        namespaceCountsAt = nil
        if selectedDestination == .overview { await loadOverview() }
        if selectedDestination == .events { await loadClusterEvents() }
    }

    private func clearSelections() {
        stopDetailPolling()
        stopRolloutPolling()
        stopMetricsPolling()
        selectedSecret = nil
        selectedDeployment = nil
        selectedPod = nil
        selectedService = nil
        selectedConfigMap = nil
        selectedCronJob = nil
        selectedIngress = nil
        parkChanges()
        loadedSecretKey = nil
        autoLockTask?.cancel()
        autoLockTask = nil
        isLocked = false
        secretData = []
        secretResourceVersion = nil
        podMetrics = [:]
        secretSearch = ""
        deploymentSearch = ""
        podSearch = ""
        podsUnhealthyOnly = false
        serviceSearch = ""
        kvSearch = ""
        podLogs = ""
        rawYAML = ""
        events = []
    }

    func selectResourceType(_ type: ResourceType) async {
        clearSelections()
        selectedResourceType = type
        selectedDestination = .resource(type)
        if selectedNamespace != nil || allNamespaces {
            await loadResourcesForCurrentType()
        refreshSidebarCounts()
        }
    }

    func selectDestination(_ destination: AppDestination) async {
        // ⌘3 (or a click) on the screen you're already on used to clear the
        // selection and every filter. Like Finder's sidebar, it does nothing.
        if case .resource = destination, destination == selectedDestination { return }
        stopDestinationPolling()
        switch destination {
        case .resource(let t):
            await selectResourceType(t)
        case .overview:
            clearSelections()
            selectedDestination = .overview
            await loadOverview()
            startDestinationPolling(every: 10) { [weak self] in await self?.loadOverview() }
        case .events:
            clearSelections()
            selectedDestination = .events
            await loadClusterEvents()
            startDestinationPolling(every: 15) { [weak self] in await self?.loadClusterEvents() }
        }
    }

    /// Overview and Events are dashboards: a "needs attention" panel that goes
    /// stale is a lying dashboard, so both refresh while visible and stop the
    /// moment the user leaves. `loadOverview`/`loadClusterEvents` already guard
    /// on `selectedDestination`, so a late tick can't write into another pane.
    private var destinationPollTask: Task<Void, Never>?

    private func startDestinationPolling(every seconds: Double,
                                         _ tick: @escaping @MainActor () async -> Void) {
        destinationPollTask?.cancel()   // one poll at a time, also after a switch
        destinationPollTask = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                await tick()
            }
        }
    }

    func stopDestinationPolling() {
        destinationPollTask?.cancel()
        destinationPollTask = nil
    }

    /// Scope the window to one namespace, or to all of them.
    func selectNamespaceScope(all: Bool) async {
        guard allNamespaces != all, !(all && namespaceListRefused) else { return }
        allNamespaces = all
        clearSelections()
        await loadResourcesForCurrentType()
        refreshSidebarCounts()
    }

    /// The namespaces the current scope spans.
    var scopedNamespaceNames: [String] {
        if allNamespaces { return namespaces.map(\.name) }
        return selectedNamespace.map { [$0.name] } ?? []
    }

    /// List a resource across every namespace in scope, concurrently, keeping a
    /// deterministic order (namespace order, then API order within each).
    ///
    /// All-namespaces takes the cluster-wide endpoint instead of fanning out —
    /// one request rather than one per namespace. The rail alone asks for seven
    /// lists, so on a large cluster the difference is seven requests against
    /// seven hundred, and this is now the scope the app opens in.
    private func listScoped<T: Sendable>(
        _ fetch: @escaping @Sendable (String?) async throws -> [T]
    ) async throws -> [T] {
        if allNamespaces { return try await fetch(nil) }
        let names = scopedNamespaceNames
        guard names.count > 1 else {
            guard let only = names.first else { return [] }
            return try await fetch(only)
        }
        return try await withThrowingTaskGroup(of: (Int, [T]).self) { group in
            for (i, ns) in names.enumerated() {
                group.addTask { (i, try await fetch(ns)) }
            }
            var slots = [[T]](repeating: [], count: names.count)
            for try await (i, items) in group { slots[i] = items }
            return slots.flatMap { $0 }
        }
    }

    /// True while a list is being fetched *and* there is nothing to show yet.
    ///
    /// The loading flags used to drive a full-screen spinner unconditionally, so
    /// every refresh — manual or automatic — replaced the list with a spinner and
    /// then rebuilt it, losing scroll position and flashing the content. A refresh
    /// of data that is already on screen should be invisible.
    var isInitialLoad: Bool {
        switch selectedResourceType {
        case .secrets:     return loadingSecrets && secrets.isEmpty
        case .deployments: return loadingDeployments && deployments.isEmpty
        case .pods:        return loadingPods && pods.isEmpty
        case .services:    return loadingServices && services.isEmpty
        case .configmaps:  return loadingConfigMaps && configMaps.isEmpty
        case .cronjobs:    return loadingCronJobs && cronJobs.isEmpty
        case .ingresses:   return loadingIngresses && ingresses.isEmpty
        }
    }

    /// Set while a refresh the user asked for (⌘R, a refresh button) runs.
    /// Background polls leave it alone, so they no longer blink the corner
    /// spinner on and off every few seconds.
    var userRefreshInFlight = false

    /// Generic "only if different" setter. Observation notifies on every
    /// assignment, equal or not, so a poll that re-read an unchanged list
    /// redrew every row (and re-ran row animations) each time it ticked.
    func setIfChanged<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<AppState, T>, _ value: T) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    /// True while refreshing content that is already visible, at the
    /// user's request.
    var isRefreshing: Bool {
        guard userRefreshInFlight else { return false }
        let loading = switch selectedResourceType {
        case .secrets:     loadingSecrets
        case .deployments: loadingDeployments
        case .pods:        loadingPods
        case .services:    loadingServices
        case .configmaps:  loadingConfigMaps
        case .cronjobs:    loadingCronJobs
        case .ingresses:   loadingIngresses
        }
        return loading && !isInitialLoad
    }

    func loadResourcesForCurrentType(restartWatch: Bool = true) async {
        guard selectedNamespace != nil || allNamespaces else { return }
        let ns = selectedNamespace ?? K8sNamespace(id: "*", name: "*", status: "Active")
        let wasAll = allNamespaces
        let attempt = connectAttempt
        // Switching namespaces twice in quick succession leaves two loads racing,
        // and the slower one wins by arriving last — the list then shows a
        // namespace the sidebar says you left.
        func stillCurrent() -> Bool {
            attempt == connectAttempt
                && (wasAll ? allNamespaces : (!allNamespaces && selectedNamespace?.name == ns.name))
        }
        // Taken now: the user may open another screen before the answer is here.
        let type = selectedResourceType, scope = currentScopeKey
        /// A read broken off by a switch, or by leaving, is not news to the user.
        /// The pane says why there is no list; a message is only needed when
        /// rows from an earlier read are still on screen.
        func failed(_ error: Error) {
            guard stillCurrent(), !Task.isCancelled else { return }
            // Rows of the namespace just left must not stand under this one's name.
            if listScopeStamp[type] != scope { emptyList(type) }
            let reason = Self.shortReason(error)
            listFailures[type] = ListFailure(scope: scope, reason: reason)
            if loadedCount(for: type) > 0 {
                showToast("Couldn't refresh \(type.rawValue): \(reason). This is the last list that was read.",
                          isError: true)
            }
        }
        /// Stamp the freshly-loaded list with the scope it belongs to.
        func stamp() {
            listScopeStamp[type] = scope
            listFailures[type] = nil
            lastUpdated = Date()
        }
        switch type {
        case .secrets:
            loadingSecrets = true
            do { let listed = try await listScoped { [client] in try await client.listSecrets(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.secrets, listed); stamp() } }
            catch { failed(error) }
            loadingSecrets = false
        case .deployments:
            loadingDeployments = true
            do { let listed = try await listScoped { [client] in try await client.listDeployments(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.deployments, listed); stamp() } }
            catch { failed(error) }
            loadingDeployments = false
            if stillCurrent(), selectedDestination == .resource(.deployments) {
                await loadDeploymentUsage()
                if stillCurrent(), selectedDestination == .resource(.deployments) { startUsagePolling() }
            }
        case .pods:
            loadingPods = true
            if wasAll {
                // All-namespaces: aggregate plain lists; the watch and metrics
                // polling are per-namespace machinery and stay off in this
                // scope — rows still refresh through the destination poll.
                stopMetricsPolling()
                do {
                    let listed = try await listScoped { [client] in try await client.listPods(namespace: $0) }
                    if stillCurrent() { setIfChanged(\.pods, listed); stamp() }
                    if let metrics = try? await client.getPodMetrics(namespace: nil), stillCurrent() {
                        setIfChanged(\.podMetrics, Self.byPod(metrics))
                    }
                }
                catch { failed(error) }
                loadingPods = false
            } else {
                do {
                    // The watch does its own initial list, so take the version-bearing
                    // one here and hand it straight to the watcher rather than listing
                    // the namespace twice on every selection.
                    let page = try await client.listPodsWithVersion(namespace: ns.name)
                    if stillCurrent() { setIfChanged(\.pods, page.pods); stamp() }
                    if let metrics = try? await client.getPodMetrics(namespace: ns.name), stillCurrent() {
                        setIfChanged(\.podMetrics, Self.byPod(metrics))
                    }
                }
                catch { failed(error) }
                loadingPods = false
                // A manual refresh re-lists, but the watch is already delivering
                // changes — restarting it would drop the stream and re-list again.
                // Unless it gave up on a refusal, which may be over by now.
                if stillCurrent(), selectedResourceType == .pods, restartWatch || liveUpdatesRefused {
                    startMetricsPolling()
                }
            }
        case .services:
            stopMetricsPolling()
            loadingServices = true
            do { let listed = try await listScoped { [client] in try await client.listServices(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.services, listed); stamp() } }
            catch { failed(error) }
            loadingServices = false
        case .configmaps:
            loadingConfigMaps = true
            do { let listed = try await listScoped { [client] in try await client.listConfigMaps(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.configMaps, listed); stamp() } }
            catch { failed(error) }
            loadingConfigMaps = false
        case .cronjobs:
            loadingCronJobs = true
            do { let listed = try await listScoped { [client] in try await client.listCronJobs(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.cronJobs, listed); stamp() } }
            catch { failed(error) }
            // Run history rides along: recent Jobs, matched to owners in the view.
            if let runs = try? await listScoped({ [client] in try await client.listJobs(namespace: $0) }),
               stillCurrent() {
                setIfChanged(\.cronJobRuns, runs)
            }
            loadingCronJobs = false
        case .ingresses:
            loadingIngresses = true
            do { let listed = try await listScoped { [client] in try await client.listIngresses(namespace: $0) }
                 if stillCurrent() { setIfChanged(\.ingresses, listed); stamp() } }
            catch { failed(error) }
            loadingIngresses = false
        }
    }

    // MARK: - ConfigMap selection

    func selectConfigMap(_ cm: K8sConfigMap) async {
        selectedConfigMap = cm
        configMapData = []
        configMapResourceVersion = nil
        configMapLoadError = nil
        await loadConfigMapData()
    }

    func loadConfigMapData() async {
        guard let cm = selectedConfigMap else { return }
        loadingConfigMapData = true
        do {
            let result = try await client.getConfigMapData(namespace: cm.namespace, name: cm.name)
            // Same late-reply guard as secrets: values must never land under a
            // different name than they belong to.
            guard isStillSelected(kind: "ConfigMap", name: cm.name, namespace: cm.namespace) else {
                loadingConfigMapData = false
                return
            }
            configMapData = result.items
            configMapResourceVersion = result.resourceVersion
            configMapLoadError = nil
        } catch {
            guard isStillSelected(kind: "ConfigMap", name: cm.name, namespace: cm.namespace) else {
                loadingConfigMapData = false
                return
            }
            configMapLoadError = error.localizedDescription
            showToast("Failed to load configmap: \(error.localizedDescription)", isError: true)
        }
        loadingConfigMapData = false
    }

    /// Create an empty ConfigMap in the scoped namespace (the list's "+ New").
    /// Returns whether it was created, so the sheet can stay open — with what
    /// was typed — when it was not.
    @discardableResult
    func createConfigMap(named name: String) async -> Bool {
        guard let ns = selectedNamespace else { return false }
        let body: [String: Any] = [
            "apiVersion": "v1", "kind": "ConfigMap",
            "metadata": ["name": name, "namespace": ns.name],
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            try await client.createRawResource(
                collectionPath: "/api/v1/namespaces/\(ns.name)/configmaps", jsonData: data)
            showToast("Created configmap \(name)")
            await refreshCurrentResource()
            if let created = configMaps.first(where: { $0.namespace == ns.name && $0.name == name }) {
                selectedConfigMap = created
            }
            return true
        } catch {
            showToast("Create failed: \(error.localizedDescription)", isError: true)
            return false
        }
    }

    /// Returns whether the write landed, so an editor can keep the value the
    /// user typed when it did not.
    @discardableResult
    func saveConfigMapKey(namespace: String, name: String, key: String, value: String) async -> Bool {
        guard let version = configMapVersion(namespace: namespace, name: name) else { return false }
        do {
            try await client.patchConfigMapKey(namespace: namespace, name: name, key: key, value: value,
                                               resourceVersion: version)
            showToast("\(key) saved")
            await loadConfigMapData()
            await refreshCurrentResource()
            return true
        } catch {
            if case K8sError.requestFailed(409, _) = error {
                await reportConfigMapConflict(name: name, key: key)
            } else {
                showToast("Save failed: \(error.localizedDescription)", isError: true)
            }
            return false
        }
    }

    /// The version a write must be based on, or nil (and a message) when the
    /// configmap's current values were never read.
    private func configMapVersion(namespace: String, name: String) -> String? {
        if isStillSelected(kind: "ConfigMap", name: name, namespace: namespace),
           let version = configMapResourceVersion { return version }
        showToast("\(name) hasn't loaded, so nothing was changed. Open it again first.", isError: true)
        return nil
    }

    /// Someone else wrote first. Show their values, so the next save is made
    /// knowing them.
    private func reportConfigMapConflict(name: String, key: String) async {
        await loadConfigMapData()
        showToast("\(name) changed in the cluster since you opened it, so \(key) was not changed. The list now shows the current values: check them, then try again.",
                  isError: true)
    }

    func removeConfigMapKey(namespace: String, name: String, key: String) async {
        guard let version = configMapVersion(namespace: namespace, name: name) else { return }
        do {
            try await client.deleteConfigMapKey(namespace: namespace, name: name, key: key,
                                                resourceVersion: version)
            showToast("\(key) deleted")
            await loadConfigMapData()
            await refreshCurrentResource()
        } catch {
            if case K8sError.requestFailed(409, _) = error {
                await reportConfigMapConflict(name: name, key: key)
            } else {
                showToast("Delete failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    // MARK: - CronJob operations

    func setCronJobSuspended(_ cj: K8sCronJob, suspended: Bool) async {
        do {
            try await client.setCronJobSuspended(namespace: cj.namespace, name: cj.name, suspended: suspended)
            showToast(suspended ? "\(cj.name) suspended" : "\(cj.name) resumed")
            await refreshCurrentResource()
        } catch {
            showToast("Failed: \(error.localizedDescription)", isError: true)
        }
    }

    func runCronJobNow(_ cj: K8sCronJob) async {
        do {
            let job = try await client.triggerCronJob(namespace: cj.namespace, name: cj.name)
            showToast("\(cj.name) started — job \(job)")
            await refreshCurrentResource()
        } catch {
            showToast("Run failed: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Overview + cluster events

    func loadOverview() async {
        // Overview spans every namespace regardless of scope: "is anything
        // wrong?" has to mean anywhere, or a red deployment hides behind the
        // namespace filter and the answer lies.
        //
        // A failed read is reported as a failure, never as an empty list: an
        // empty list scores as "100% healthy", so a cluster the app could not
        // read at all (no RBAC, API down) used to be called all-clear.
        // (Unless the cluster allows only one namespace at a time.)
        guard connectionState != .connecting else { return }   // `connect` reads it when it can
        let only = onlyNamespace, attempt = connectAttempt
        async let deps = Self.capture { [client] in
            try await client.listDeployments(namespace: only) }
        async let pds = Self.capture { [client] in
            try await client.listPods(namespace: only) }
        let (d, p) = await (deps, pds)
        // Kept on any screen: ⌘K searches these lists, and asks for them itself.
        guard attempt == connectAttempt, only == onlyNamespace else { return }
        var details: [String] = []
        switch d {
        case .success(let list): setIfChanged(\.overviewDeployments, list); setIfChanged(\.overviewDeploymentsError, nil)
        case .failure(let error):
            overviewDeploymentsError = Self.shortReason(error)
            details.append("Deployments: \(error.localizedDescription)")
        }
        switch p {
        case .success(let list): setIfChanged(\.overviewPods, list); setIfChanged(\.overviewPodsError, nil)
        case .failure(let error):
            overviewPodsError = Self.shortReason(error)
            details.append("Pods: \(error.localizedDescription)")
        }
        setIfChanged(\.overviewErrorDetail, details.isEmpty ? nil : details.joined(separator: "\n\n"))
        setIfChanged(\.overviewLoaded, true)
        guard selectedDestination == .overview else { return }
        lastUpdated = Date()

        // Last, so that a slow or missing metrics-server holds up nothing. No
        // reading means no "Top CPU", rather than an old one.
        let readings = try? await client.getPodMetrics(namespace: only)
        guard attempt == connectAttempt, only == onlyNamespace else { return }
        setIfChanged(\.overviewPodMetrics, Self.byPod(readings ?? []))
    }

    /// A few words for why a read failed, fit for a sentence; the API's full
    /// answer goes in `overviewErrorDetail`.
    static func shortReason(_ error: Error) -> String {
        if case K8sError.requestFailed(let code, _) = error {
            switch code {
            case 401: return "not authorised (401)"
            case 403: return "permission denied (403)"
            case 404: return "not found on this server (404)"
            default: return "the API server answered \(code)"
            }
        }
        if case K8sError.networkError = error { return "the API server can't be reached" }
        let text = error.localizedDescription
        return text.count > 80 ? String(text.prefix(79)) + "…" : text
    }

    private static func capture<T: Sendable>(
        _ fetch: @escaping @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return .success(try await fetch()) } catch { return .failure(error) }
    }

    var overviewDeployments: [K8sDeployment] = []
    var overviewPods: [K8sPod] = []
    /// Readings for `overviewPods`. `podMetrics` belongs to the Pods and Deployments
    /// screens and is empty here, which is why "Top CPU" never appeared.
    var overviewPodMetrics: [String: PodMetrics] = [:]
    /// Why the last Overview read of each list failed; nil when it succeeded.
    /// The arrays above keep their last good value (the ⌘K palette uses them),
    /// but the Overview must not score health from a list it could not read.
    var overviewDeploymentsError: String?
    var overviewPodsError: String?
    /// The API's own words for the failures above, for a tooltip.
    var overviewErrorDetail: String?
    /// False until the first Overview read has answered, so the ring does not
    /// claim 100% for the empty lists it starts with.
    var overviewLoaded = false

    /// Health can only be scored when both lists were actually read.
    var overviewHealthKnown: Bool {
        overviewLoaded && overviewDeploymentsError == nil && overviewPodsError == nil
    }

    /// Pods per namespace, for the namespace menu. Keyed by namespace, so
    /// unlike the scoped lists it cannot go stale against the current scope —
    /// and it is read-only decoration, never something an action acts on.
    var namespacePodCounts: [String: Int] = [:]
    private var namespaceCountsAt: Date?

    /// Refreshed when the menu opens, and not more than twice a minute: a
    /// count beside a namespace is worth one list call, not a poll.
    /// The live manifest for a resource, as YAML — the prototype's YAML tab.
    ///
    /// `managedFields` is dropped, as kubectl does by default: it is server
    /// bookkeeping, and it is longer than the object it describes. Secret
    /// values are redacted unless explicitly asked for — base64 is not
    /// encryption, and this app's promise is that values appear when you ask
    /// for them, not because you opened a tab.
    func manifestYAML(path: String, redactingData: Bool) async throws -> String {
        let data = try await client.getRawResource(path: path)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw K8sError.parseError("the API server returned something that is not an object")
        }
        if var metadata = object["metadata"] as? [String: Any] {
            metadata.removeValue(forKey: "managedFields")
            // `kubectl apply` keeps a full copy of the secret in this note.
            let lastApplied = "kubectl.kubernetes.io/last-applied-configuration"
            if redactingData, var notes = metadata["annotations"] as? [String: Any], notes[lastApplied] != nil {
                notes[lastApplied] = "‹hidden — it repeats this secret's values›"
                metadata["annotations"] = notes
            }
            object["metadata"] = metadata
        }
        if redactingData {
            for key in ["data", "stringData"] where object[key] is [String: Any] {
                let values = object[key] as! [String: Any]
                object[key] = values.mapValues { _ in "‹hidden — open the key to reveal it›" }
            }
        }
        return YAMLSerializer.serialize(object)
    }

    /// Where an object lives in the API, for the manifest above.
    nonisolated static func apiPath(for type: ResourceType, namespace: String, name: String) -> String {
        let ns = urlEncoded(namespace)
        let object = urlEncoded(name)
        switch type {
        case .pods:       return "/api/v1/namespaces/\(ns)/pods/\(object)"
        case .services:   return "/api/v1/namespaces/\(ns)/services/\(object)"
        case .secrets:    return "/api/v1/namespaces/\(ns)/secrets/\(object)"
        case .configmaps: return "/api/v1/namespaces/\(ns)/configmaps/\(object)"
        case .deployments: return "/apis/apps/v1/namespaces/\(ns)/deployments/\(object)"
        case .cronjobs:   return "/apis/batch/v1/namespaces/\(ns)/cronjobs/\(object)"
        case .ingresses:  return "/apis/networking.k8s.io/v1/namespaces/\(ns)/ingresses/\(object)"
        }
    }

    private nonisolated static func urlEncoded(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? segment
    }

    /// How many of a type are loaded right now — used by the UI test hooks to
    /// wait for a list instead of sleeping a guessed interval.
    func count(of type: ResourceType) -> Int {
        switch type {
        case .secrets: secrets.count
        case .deployments: deployments.count
        case .pods: pods.count
        case .services: services.count
        case .configmaps: configMaps.count
        case .cronjobs: cronJobs.count
        case .ingresses: ingresses.count
        }
    }

    func loadNamespacePodCounts() async {
        if let at = namespaceCountsAt, Date().timeIntervalSince(at) < 30 { return }
        // A failed read shows no counts at all, not a "0" beside every
        // namespace: zero is a claim about the namespace, and it would be false.
        let only = onlyNamespace, attempt = connectAttempt
        let read = try? await client.listPods(namespace: only)
        guard attempt == connectAttempt, only == onlyNamespace else { return }
        guard let pods = read else {
            namespacePodCounts = [:]
            return
        }
        // Every known namespace gets an entry: an empty namespace reads "0",
        // which is information, rather than a blank, which looks like a gap.
        var counts: [String: Int] = [:]
        for ns in namespaces where only == nil || ns.name == only { counts[ns.name] = 0 }
        for pod in pods { counts[pod.namespace, default: 0] += 1 }
        namespacePodCounts = counts
        namespaceCountsAt = Date()
    }

    func loadClusterEvents() async {
        guard connectionState != .connecting else { return }   // `connect` reads it when it can
        let only = onlyNamespace, attempt = connectAttempt
        loadingClusterEvents = true
        defer { loadingClusterEvents = false }

        // One cluster-wide call, the way `kubectl get events -A` does it.
        //
        // This used to ask every namespace separately inside a throwing task
        // group, which gave each one a veto over the whole feed: a single 403
        // from a namespace the user cannot read threw, `try?` swallowed it, and
        // the tab showed nothing at all — on exactly the large, RBAC-restricted
        // clusters where events matter most.
        var fetched: [K8sEvent]
        do {
            fetched = try await client.getEvents(namespace: only, fieldSelector: nil)
        } catch {
            guard attempt == connectAttempt else { return }
            if only != nil {
                guard only == onlyNamespace else { return }
                // Say so: "no events" would be a claim about the namespace.
                clusterEventsError = Self.shortReason(error)
                return
            }
            // No permission to read events cluster-wide is common and fine; fall
            // back to per-namespace, keeping whatever each one gives us.
            fetched = await eventsPerNamespace()
        }
        if fetched.isEmpty, only == nil, !namespaces.isEmpty {
            fetched = await eventsPerNamespace()
        }

        guard selectedDestination == .events, attempt == connectAttempt, only == onlyNamespace else { return }
        clusterEventsError = nil
        // Newest first; the feed answers "what just happened".
        clusterEvents = fetched.sorted { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
    }

    /// Events from every namespace we can read, skipping the ones we can't.
    /// Partial results beat none: a namespace that refuses is not a reason to
    /// hide the events from all the others.
    private func eventsPerNamespace() async -> [K8sEvent] {
        let names = namespaces.map(\.name)
        guard !names.isEmpty else { return [] }
        return await withTaskGroup(of: [K8sEvent].self) { group in
            for name in names {
                group.addTask { [client] in
                    (try? await client.getEvents(namespace: name, fieldSelector: nil)) ?? []
                }
            }
            var all: [K8sEvent] = []
            for await batch in group { all.append(contentsOf: batch) }
            return all
        }
    }

    // MARK: - Secret selection

    func selectSecret(_ secret: K8sSecret) async {
        // Selecting the secret whose edits are on screen is not navigating
        // away from them (the palette and the list can both ask).
        if hasChanges, loadedSecretKey == secretKey(secret) {
            selectedSecret = secret
            return
        }
        selectedSecret = secret
        parkChanges()
        kvSearch = ""
        isLocked = false
        await loadSecretData()
        scheduleAutoLock()
    }

    func loadSecretData() async {
        // The secret's own namespace, never the scope's: in "all namespaces"
        // the scope is nil, and this returned before it fetched anything —
        // every secret opened from an all-namespace list read as empty.
        guard let secret = selectedSecret else { return }
        let ns = secret.namespace
        secretLoad += 1
        let load = secretLoad
        loadingData = true
        secretLoadError = nil
        do {
            let result = try await client.getSecretData(namespace: ns, name: secret.name)
            // Decrypted values under the wrong name is the worst version of this
            // race: click one secret while another's fetch is in flight and you
            // were shown its contents as though they belonged to the one named on
            // screen. `secretResourceVersion` is the save's precondition, so it
            // has to describe the same secret as the values beside it.
            guard load == secretLoad else { return }
            secretData = result.items
            secretResourceVersion = result.resourceVersion
            let key = secretKey(secret)
            loadedSecretKey = key
            if !hasChanges, let parked = parkedSecretEdits.removeValue(forKey: key) {
                modifications = parked.modifications
                deletions = parked.deletions
                additions = parked.additions
                // The version the edits were made against, not the one just
                // read: if the secret changed meanwhile, Apply must conflict.
                secretResourceVersion = parked.resourceVersion
                showToast("Restored \(changeCount) unapplied change\(changeCount == 1 ? "" : "s") to \(secret.name) in \(ns).")
            }
        } catch {
            guard load == secretLoad else { return }
            // Nothing read means nothing to show. Staged edits (if any) stay,
            // with the values and version they were made against.
            if !hasChanges {
                dropSecretValues()
                secretLoadError = error.localizedDescription
            }
            showToast("Failed to load secret data: \(error.localizedDescription)", isError: true)
        }
        loadingData = false
    }

    // MARK: - Bulk Import

    func bulkImport(pairs imported: [(String, String)], replace: Bool) {
        // A binary value can't come from text, and the text older exports wrote
        // in its place is not a value: neither may touch what is stored.
        let locked = Set(secretData.filter(\.isBinary).map(\.key))
        let pairs = imported.filter { !locked.contains($0.0) && !K8sKeyValue.isBinaryPlaceholder($0.1) }
        let skipped = imported.count - pairs.count
        let skippedNote = skipped == 0 ? "" : " · \(skipped) binary value\(skipped == 1 ? "" : "s") left as \(skipped == 1 ? "it is" : "they are")"

        if replace {
            // Mark all existing keys for deletion
            for kv in secretData where !kv.isBinary {
                if !imported.contains(where: { $0.0 == kv.key }) {
                    deletions.insert(kv.key)
                    modifications.removeValue(forKey: kv.key)
                }
            }
        }
        var staged = 0
        for (key, value) in pairs {
            deletions.remove(key)
            if secretData.contains(where: { $0.key == key }) {
                modifications[key] = value
            } else {
                additions[key] = value
            }
            staged += 1
        }

        // Replace mode stages a deletion for every key not in the import. Say so —
        // nothing is written until Apply, but the user should see the scope now
        // rather than discovering it in the confirmation dialog.
        if replace && !deletions.isEmpty {
            showToast("Staged \(staged) key\(staged == 1 ? "" : "s") · \(deletions.count) existing key\(deletions.count == 1 ? "" : "s") marked for deletion\(skippedNote)")
        } else {
            showToast("Staged \(staged) key\(staged == 1 ? "" : "s") — review, then Apply\(skippedNote)")
        }
    }


    /// Quote a value so the export round-trips. Multi-line values (certificates,
    /// private keys, JSON blobs) are extremely common in secrets, and emitting them
    /// raw produced a `.env` file that silently parsed back as garbage.
    nonisolated static func envQuoted(_ value: String) -> String {
        let needsQuoting = value.contains(where: { " \t\n\r\"'\\$#=".contains($0) })
        guard needsQuoting || value.isEmpty else { return value }

        var escaped = ""
        for ch in value {
            switch ch {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "$":  escaped += "\\$"
            default:   escaped.append(ch)
            }
        }
        return "\"\(escaped)\""
    }


    // MARK: - YAML Editor

    func loadRawYAML(apiPath: String) async {
        yamlResourcePath = apiPath
        let loadContext = context
        yamlContext = loadContext
        loadingYAML = true
        do {
            let data = try await client.getRawResource(path: apiPath)
            var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            // `managedFields` is dropped, as kubectl and the YAML tab drop it:
            // it is server bookkeeping the user never edits, the API server
            // keeps it on a PUT that omits it, and its empty `{}` entries were
            // the reason every Apply of a real resource was refused.
            if var metadata = json["metadata"] as? [String: Any] {
                metadata.removeValue(forKey: "managedFields")
                json["metadata"] = metadata
            }
            // Apply PUTs `rawYAML` back to `yamlResourcePath`. If a slower load
            // lands after a newer one, those two describe different objects — so
            // the editor would be showing one resource while aimed at another.
            // The API server rejects a name mismatch, but the editor should never
            // get into that state to begin with.
            guard yamlResourcePath == apiPath, context == loadContext else { return }
            rawYAML = YAMLSerializer.serialize(json)
        } catch {
            guard yamlResourcePath == apiPath, context == loadContext else { return }
            rawYAML = "# Error loading resource: \(error.localizedDescription)"
        }
        loadingYAML = false
    }

    /// Close the YAML editor — the Close button, Escape, or a click outside.
    /// Unsaved edits are only ever thrown away by answering "Discard".
    func requestCloseYAMLEditor() {
        guard let draft = yamlDraft, draft.path == yamlResourcePath, draft.text != rawYAML else {
            yamlDraft = nil
            showYAMLEditor = false
            return
        }
        confirm(
            title: "Discard your YAML changes?",
            message: "Your edits haven't been applied. Cancel to keep editing.",
            confirmLabel: "Discard",
            destructive: true
        ) { [weak self] in
            self?.yamlDraft = nil
            self?.showYAMLEditor = false
        }
    }

    /// Entry point for the YAML editor's Apply button. A raw `PUT` replaces the
    /// whole object, so this always confirms.
    ///
    /// The editor stays open, holding the text, until the write has landed:
    /// declining the confirmation or a refused Apply leaves the user exactly
    /// where they were, edits intact, instead of on a closed panel that
    /// reopens with the live object.
    func requestApplyRawYAML(text: String) {
        guard !yamlResourcePath.isEmpty else { return }
        yamlDraft = YAMLDraft(path: yamlResourcePath, text: text)

        // Problems the parser can name are reported before asking, not after.
        let problems = YAMLParser.validate(text)
        guard problems.isEmpty else {
            showToast(problems.joined(separator: " "), isError: true)
            return
        }

        let path = yamlResourcePath
        let applyContext = context
        let removed = Self.dataKeysRemoved(from: rawYAML, to: text)
        confirm(
            title: "Replace this resource?",
            message: "The edited YAML will replace the live object in full. Fields you removed will be removed from the cluster."
                + (removed.isEmpty ? "" : "\n\nKeys that will be deleted: \(removed.joined(separator: ", ")).")
                + productionWarning,
            confirmLabel: "Apply",
            destructive: true
        ) { [weak self] in
            guard let self else { return }
            // Only the object that was asked about, in the cluster it was in.
            guard self.yamlResourcePath == path, self.context == applyContext else { return }
            if await self.applyRawYAML(text) {
                guard self.context == applyContext else {
                    self.yamlDrafts["\(applyContext)|\(path)"] = nil
                    return
                }
                // Applied: the draft is spent. Reload so a reopened editor
                // starts from the new resourceVersion, not the one just used.
                self.yamlDraft = nil
                self.showYAMLEditor = false
                await self.loadRawYAML(apiPath: path)
            }
        }
    }

    /// Keys in `old`'s data that `new` no longer has.
    nonisolated static func dataKeysRemoved(from old: String, to new: String) -> [String] {
        func keys(_ yaml: YAMLValue, _ section: String) -> Set<String> {
            Set((yaml[section]?.mapValue ?? [:]).keys)
        }
        let after = YAMLParser.parse(new)
        return keys(YAMLParser.parse(old), "data")
            .subtracting(keys(after, "data")).subtracting(keys(after, "stringData")).sorted()
    }

    /// PUT `text` to `yamlResourcePath`. Returns whether it landed.
    @discardableResult
    func applyRawYAML(_ text: String) async -> Bool {
        guard !yamlResourcePath.isEmpty else { return false }
        guard yamlContext == context, connectionState == .connected else {
            showToast("You are no longer connected to the cluster this was opened from, so nothing was applied.",
                      isError: true)
            return false
        }

        // The parser handles a subset of YAML. Anything outside it would be applied
        // to a live resource in a shape the user didn't write, so refuse instead.
        let problems = YAMLParser.validate(text)
        guard problems.isEmpty else {
            showToast(problems.joined(separator: " "), isError: true)
            return false
        }

        let parsed = YAMLParser.parse(text)
        guard let root = parsed.mapValue, !root.isEmpty else {
            showToast("Couldn't parse this as a Kubernetes resource.", isError: true)
            return false
        }
        // A PUT that drops apiVersion/kind replaces the resource with something the
        // API server may accept but the user didn't intend.
        guard root["apiVersion"] != nil, root["kind"] != nil else {
            showToast("Resource is missing apiVersion or kind — refusing to apply.", isError: true)
            return false
        }

        saving = true
        defer { saving = false }

        do {
            let jsonData = try JSONSerialization.data(withJSONObject: parsed.jsonObject)
            try await client.applyRawResource(path: yamlResourcePath, jsonData: jsonData)
            showToast("YAML applied successfully")
            return true
        } catch {
            if case K8sError.requestFailed(409, _) = error {
                showToast("It changed in the cluster since you opened it, so nothing was applied. Your edits are still in the editor.",
                          isError: true)
            } else {
                showToast("Failed to apply YAML — your edits are still in the editor. \(error.localizedDescription)",
                          isError: true)
            }
            return false
        }
    }

    // MARK: - Deployment actions

    func selectDeployment(_ dep: K8sDeployment) async {
        selectedDeployment = dep
        await loadEvents(for: "Deployment", name: dep.name, in: dep.namespace)
        startDetailPolling()
    }

    // MARK: - Detail Polling (keeps the right panel fresh)

    func startDetailPolling() {
        stopDetailPolling()

        detailPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { break }

                guard let self, let dep = self.selectedDeployment else { break }
                // The deployment's own namespace: the poll used to stop dead
                // whenever the list was scoped to every namespace.
                let ns = dep.namespace

                // Fetch only the single deployment. Assign only on a real change:
                // an identical value still invalidates every view reading it, so
                // the detail pane rebuilt itself every 5 seconds while idle.
                if let updated = try? await self.client.getDeployment(namespace: ns, name: dep.name) {
                    // The fetch above is a suspension point: the user can select
                    // a different deployment while it is in flight, and this task
                    // is cancelled but not stopped mid-await. Without this check
                    // the reply for the old deployment lands on the new one's
                    // selection — the same theft the rollout poll used to commit,
                    // just one tick wide instead of three minutes.
                    if Task.isCancelled || self.selectedDeployment?.id != dep.id { break }
                    if updated != self.selectedDeployment {
                        self.selectedDeployment = updated
                    }
                    if let idx = self.deployments.firstIndex(where: { $0.id == updated.id }),
                       self.deployments[idx] != updated {
                        self.deployments[idx] = updated
                    }
                    self.lastUpdated = Date()
                }

                // Refresh events silently
                await self.loadEvents(for: "Deployment", name: dep.name, in: dep.namespace)
            }
        }
    }

    func stopDetailPolling() {
        detailPollTask?.cancel()
        detailPollTask = nil
    }

    // MARK: - Metrics Polling (real-time pod metrics)

    /// Keep the pod list live via a watch stream, and poll metrics separately.
    ///
    /// This used to re-list every pod in the namespace every 5 seconds. A watch
    /// sends only what changed, arrives as it happens rather than up to a poll
    /// interval late, and doesn't grow more expensive with the size of the
    /// namespace. Metrics still poll — the metrics API has no watch — but at 10s,
    /// which is closer to metrics-server's own resolution than 5s was.
    func startMetricsPolling() {
        stopMetricsPolling()
        startPodWatch()

        metricsPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled { break }

                guard let self, let ns = self.selectedNamespace,
                      self.selectedResourceType == .pods else { break }

                if let metrics = try? await self.client.getPodMetrics(namespace: ns.name) {
                    // Namespace can change while this is in flight.
                    guard !Task.isCancelled, self.selectedNamespace?.name == ns.name else { break }
                    let updated = Self.byPod(metrics)
                    if updated != self.podMetrics { self.podMetrics = updated }
                    self.lastUpdated = Date()
                }
            }
        }
    }

    private static func byPod(_ metrics: [PodMetrics]) -> [String: PodMetrics] {
        Dictionary(metrics.map { ("\($0.namespace)/\($0.name)", $0) }) { _, last in last }
    }

    /// What a deployment uses is the sum over its pods, so the Deployments
    /// screen needs both the pods and their readings. Neither is this screen's
    /// own list: when one can't be read, the rows show no usage figures.
    @discardableResult
    private func loadDeploymentUsage() async -> Bool {
        let scope = currentScopeKey, attempt = connectAttempt
        guard allNamespaces || selectedNamespace != nil else { return false }
        let ns = allNamespaces ? nil : selectedNamespace?.name
        async let podRead = try? client.listPods(namespace: ns)
        async let metricsRead = try? client.getPodMetrics(namespace: ns)
        let (listed, metrics) = await (podRead, metricsRead)
        guard !Task.isCancelled, attempt == connectAttempt, scope == currentScopeKey,
              selectedDestination == .resource(.deployments) else { return false }
        if let listed {
            setIfChanged(\.pods, listed)
            listScopeStamp[.pods] = scope
            listFailures[.pods] = nil
        }
        // No reading is no figure, rather than the last one for ever.
        setIfChanged(\.podMetrics, Self.byPod(metrics ?? []))
        return listed != nil && metrics != nil
    }

    /// Every 15 seconds, as often as metrics-server measures. Ends when the
    /// cluster has no readings to give; a refresh of the screen starts it again.
    private func startUsagePolling() {
        stopMetricsPolling()
        metricsPollTask = Task { [weak self] in
            var misses = 0
            while !Task.isCancelled, misses < 3 {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                misses = await self.loadDeploymentUsage() ? 0 : misses + 1
            }
        }
    }

    private func startPodWatch() {
        podWatchTask?.cancel()

        podWatchTask = Task { [weak self] in
            var backoff: Double = 1

            while !Task.isCancelled {
                guard let self, let ns = self.selectedNamespace,
                      self.selectedResourceType == .pods else { return }

                do {
                    // Re-list to get a consistent snapshot plus the version to watch from.
                    let page = try await self.client.listPodsWithVersion(namespace: ns.name)
                    guard !Task.isCancelled, self.selectedNamespace?.name == ns.name else { return }
                    self.pods = page.pods
                    self.reconcileSelectedPod()
                    self.lastUpdated = Date()
                    self.liveUpdatesInterrupted = false
                    backoff = 1

                    guard let version = page.resourceVersion else {
                        // No version to watch from — fall back to a slow re-list.
                        try? await Task.sleep(for: .seconds(10))
                        continue
                    }

                    do {
                        try await self.client.watchPods(namespace: ns.name, resourceVersion: version) { event in
                            // This hop is an unstructured Task, so it does not inherit
                            // the watch's cancellation: events already in the callback
                            // still ran after the watch was torn down, applying one
                            // namespace's pod changes to whatever namespace had since
                            // been opened. The namespace it was started for is the
                            // only thing that makes it safe to apply.
                            Task { @MainActor [weak self] in
                                guard let self, self.selectedNamespace?.name == ns.name else { return }
                                self.apply(event)
                            }
                        }
                    } catch K8sError.requestFailed(403, _) {
                        // May list pods but not watch them: re-list instead.
                        try? await Task.sleep(for: .seconds(10))
                        continue
                    }
                    // A watch ends normally when the server's timeout elapses; loop
                    // around and start a fresh one.
                } catch is K8sClient.WatchExpired {
                    // resourceVersion aged out — re-list immediately, no backoff.
                    continue
                } catch K8sError.requestFailed(403, _) {
                    // Asking again gets the same answer. A refresh, or opening
                    // the screen again, starts over.
                    guard !Task.isCancelled else { return }
                    self.liveUpdatesInterrupted = false
                    self.liveUpdatesRefused = true
                    return
                } catch {
                    if Task.isCancelled { return }
                    // Surface the gap rather than quietly showing stale rows.
                    self.liveUpdatesInterrupted = true
                    try? await Task.sleep(for: .seconds(backoff))
                    backoff = min(30, backoff * 2)
                }
            }
        }
    }

    /// Non-private so watch-event handling can be tested without a live cluster.
    func apply(_ event: K8sClient.PodWatchEvent) {
        lastUpdated = Date()
        liveUpdatesInterrupted = false

        switch event {
        case .added(let pod):
            if let idx = pods.firstIndex(where: { $0.id == pod.id }) {
                // A replay of something already listed: update in place, silently.
                pods[idx] = pod
            } else {
                // A genuinely new pod. Animate the insert — rows arriving on their
                // own popped into existence, which reads as the list glitching
                // rather than the cluster changing.
                withAnimation(Motion.listChange) {
                    pods.append(pod)
                }
            }
            if selectedPod?.id == pod.id { selectedPod = pod }

        case .modified(let pod):
            // In-place field changes must not animate: a restart count ticking is
            // not a list change, and animating it would shuffle rows under the
            // pointer.
            if let idx = pods.firstIndex(where: { $0.id == pod.id }) {
                pods[idx] = pod
            } else {
                withAnimation(Motion.listChange) { pods.append(pod) }
            }
            if selectedPod?.id == pod.id { selectedPod = pod }

        case .deleted(let pod):
            withAnimation(Motion.listChange) {
                pods.removeAll { $0.id == pod.id }
            }
            if selectedPod?.id == pod.id { selectedPod = nil }

        case .bookmark:
            break   // position marker only; nothing to display
        }
    }

    /// Keep the detail pane pointing at something that still exists.
    private func reconcileSelectedPod() {
        guard let selected = selectedPod else { return }
        if let refreshed = pods.first(where: { $0.id == selected.id }) {
            selectedPod = refreshed
        } else {
            selectedPod = nil
        }
    }

    func stopMetricsPolling() {
        metricsPollTask?.cancel()
        metricsPollTask = nil
        podWatchTask?.cancel()
        podWatchTask = nil
        // Said about the watch that just ended, not about the next screen.
        liveUpdatesInterrupted = false
        liveUpdatesRefused = false
    }

    // MARK: - Cluster Metrics

    func loadClusterMetrics() async {
        guard !clusterMetricsRefused else { return }
        let attempt = connectAttempt
        do {
            let m = try await client.getClusterMetrics()
            guard attempt == connectAttempt else { return }
            // Guarded so an unchanged reading doesn't invalidate the status bar.
            if clusterCPUPercent != m.cpuPercent { clusterCPUPercent = m.cpuPercent }
            if clusterMemPercent != m.memPercent { clusterMemPercent = m.memPercent }

            let cpuUsed = PodMetrics.cpuText(m.cpuUsed), cpuTotal = PodMetrics.cpuText(m.cpuTotal)
            let memUsed = PodMetrics.memoryText(m.memUsedKi), memTotal = PodMetrics.memoryText(m.memTotalKi)
            if clusterCPUUsed != cpuUsed { clusterCPUUsed = cpuUsed }
            if clusterCPUTotal != cpuTotal { clusterCPUTotal = cpuTotal }
            if clusterMemUsed != memUsed { clusterMemUsed = memUsed }
            if clusterMemTotal != memTotal { clusterMemTotal = memTotal }
            lastUpdated = Date()
        } catch {
            if attempt == connectAttempt, namespaceListRefused,
               case K8sError.requestFailed(403, _) = error { clusterMetricsRefused = true }
            // Metrics-server is optional; its absence is not a connection problem
            // and must not be reported as one.
        }
    }

    func startClusterMetricsPolling() {
        clusterMetricsPollTask?.cancel()
        clusterMetricsPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                guard let self else { break }
                await self.loadClusterMetrics()
            }
        }
    }

    func restartDeployment(_ dep: K8sDeployment) async {
        do {
            try await client.restartDeployment(namespace: dep.namespace, name: dep.name)
            showToast("Rolling restart initiated for \(dep.name)")
            startRolloutPolling(deploymentId: dep.id)
        } catch {
            showToast("Restart failed: \(error.localizedDescription)", isError: true)
        }
    }

    /// Entry point for the scale controls.
    ///
    /// Routine scaling stays a single click — prompting on every ±1 would train
    /// people to dismiss the dialog. Taking a workload to zero is a different act
    /// (it stops serving traffic), and so is any scale on a production-looking
    /// context, so those confirm.
    /// Pods belonging to a deployment (their ReplicaSet is named
    /// "<deployment>-<hash>"). Powers the detail's PODS table and the
    /// aggregate metric chips on deployment rows.
    func pods(of dep: K8sDeployment) -> [K8sPod] {
        pods.filter { pod in
            guard pod.namespace == dep.namespace, pod.ownerKind == "ReplicaSet",
                  pod.ownerName.hasPrefix(dep.name + "-") else { return false }
            // The remainder must be the ReplicaSet's single hash segment —
            // otherwise deployment "web" would claim "web-api"'s pods.
            let rest = pod.ownerName.dropFirst(dep.name.count + 1)
            return !rest.isEmpty && !rest.contains("-")
        }
    }

    /// Summed live CPU/memory across a deployment's pods; nil until metrics
    /// are known, so the UI can simply omit the chips.
    func aggregateMetrics(of dep: K8sDeployment) -> (cpu: String, mem: String)? {
        let ms = pods(of: dep).compactMap { metrics(for: $0) }
        guard !ms.isEmpty else { return nil }
        let millis = ms.reduce(0) { $0 + $1.cpuMillis }
        let ki = ms.reduce(0) { $0 + $1.memoryKi }
        return (PodMetrics.cpuText(millis), PodMetrics.memoryText(ki))
    }

    /// The deployment's state as the Overview tells it: one whose pods keep
    /// crashing is not "rolling", however long that lasts. A rollout Kubernetes
    /// itself calls failed stays "failed", which says more.
    func status(of dep: K8sDeployment) -> DeploymentStatus {
        let status = dep.status
        guard status == .updating || status == .degraded, crashingPods(of: dep) > 0 else { return status }
        return .crashLooping
    }

    func crashingPods(of dep: K8sDeployment) -> Int {
        pods(of: dep).filter(\.isRestartLooping).count
    }

    /// "100m · 256Mi  /  500m · 512Mi per pod" from the first pod's first
    /// container requests/limits; nil when unknown.
    func requestsSummary(of dep: K8sDeployment) -> String? {
        guard let pod = pods(of: dep).first,
              let c = pod.containers.first else { return nil }
        let req = [c.cpuRequest, c.memRequest].filter { !$0.isEmpty }
        let lim = [c.cpuLimit, c.memLimit].filter { !$0.isEmpty }
        guard !req.isEmpty || !lim.isEmpty else { return nil }
        let reqStr = req.isEmpty ? "—" : req.joined(separator: " · ")
        let limStr = lim.isEmpty ? "—" : lim.joined(separator: " · ")
        return "\(reqStr)  /  \(limStr) per pod"
    }

    func requestScale(_ dep: K8sDeployment, to replicas: Int,
                      onCancel: (() -> Void)? = nil) {
        let takingDown = replicas == 0 && dep.replicas > 0

        // A big jump is usually deliberate, but it is also what a typo looks like
        // — now that the count can be typed, "20" instead of "2" is one keystroke
        // away and would schedule eighteen extra pods.
        let jump = replicas - dep.replicas
        let bigJump = jump >= Self.largeScaleUp

        guard takingDown || bigJump || looksLikeProduction else {
            Task { await scaleDeployment(dep, to: replicas) }
            return
        }

        let what: String
        if takingDown {
            what = "Scale \(dep.name) in \(dep.namespace) to 0 replicas? It will stop serving traffic."
        } else if bigJump {
            what = "Scale \(dep.name) in \(dep.namespace) from \(dep.replicas) to \(replicas) replicas? "
                 + "That's \(jump) more pod\(jump == 1 ? "" : "s") to schedule."
        } else {
            what = "Scale \(dep.name) in \(dep.namespace) from \(dep.replicas) to \(replicas) replicas?"
        }

        confirm(
            title: takingDown ? "Stop \(dep.name)?" : "Scale deployment",
            message: what + productionWarning,
            confirmLabel: takingDown ? "Stop" : "Scale",
            destructive: takingDown,
            onCancel: onCancel
        ) { [weak self] in
            await self?.scaleDeployment(dep, to: replicas)
        }
    }

    /// An increase of at least this many replicas asks first.
    private static let largeScaleUp = 5

    func scaleDeployment(_ dep: K8sDeployment, to replicas: Int) async {
        scaling = true
        do {
            try await client.scaleDeployment(namespace: dep.namespace, name: dep.name, replicas: replicas)
            showToast("Scaled \(dep.name) to \(replicas) replicas")
            startRolloutPolling(deploymentId: dep.id)
        } catch {
            showToast("Scale failed: \(error.localizedDescription)", isError: true)
        }
        scaling = false
    }

    // MARK: - Rollout Polling

    func startRolloutPolling(deploymentId: String) {
        stopRolloutPolling()
        rollingOut = true
        rolloutDeploymentId = deploymentId
        rolloutProgress = "Waiting for rollout to begin..."

        // Extract namespace and name from the id (format: "ns/name")
        let parts = deploymentId.split(separator: "/")
        guard parts.count == 2 else { return }
        let ns = String(parts[0])
        let depName = String(parts[1])

        pollTask = Task { [weak self] in
            guard let self else { return }

            // Wait for k8s to process the change — the deployment's
            // observedGeneration needs to catch up before status is meaningful
            try? await Task.sleep(for: .seconds(3))

            var sawProgressing = false

            for tick in 0..<60 { // Max 3 minutes
                if Task.isCancelled { break }

                // Fetch ONLY this deployment, not the whole namespace
                guard let updated = try? await self.client.getDeployment(namespace: ns, name: depName) else {
                    self.rolloutProgress = "Failed to fetch deployment status"
                    try? await Task.sleep(for: .seconds(3))
                    continue
                }

                // The list row is this deployment's own, so it always updates.
                if let idx = self.deployments.firstIndex(where: { $0.id == deploymentId }) {
                    self.deployments[idx] = updated
                }

                // Selection and the events pane belong to whoever is being looked
                // at, which may no longer be this deployment: a rollout runs for
                // up to three minutes and the user is free to click away during
                // it. Writing them unconditionally dragged the selection back to
                // the scaling deployment every tick, and since the list observes
                // selection by id, that re-ran selection and reloaded its events
                // — the user could not stay on another deployment at all.
                let stillSelected = self.selectedDeployment?.id == deploymentId
                if stillSelected {
                    if updated != self.selectedDeployment {
                        self.selectedDeployment = updated
                    }
                    // Silently refresh events (no loading state)
                    await self.loadEvents(for: "Deployment", name: depName, in: updated.namespace)
                }

                // Build progress text
                self.rolloutProgress = "\(updated.readyReplicas)/\(updated.replicas) ready · \(updated.updatedReplicas)/\(updated.replicas) updated · \(updated.availableReplicas)/\(updated.replicas) available"

                // Check if rollout has started (replicas mismatch = progressing)
                let isProgressing = updated.readyReplicas != updated.replicas
                    || updated.updatedReplicas != updated.replicas
                    || updated.availableReplicas != updated.replicas
                if isProgressing {
                    sawProgressing = true
                }

                // Rollout is complete when all counts match AND we either
                // saw it progressing or have waited long enough for k8s to start
                let isComplete = updated.replicas > 0
                    && updated.readyReplicas == updated.replicas
                    && updated.updatedReplicas == updated.replicas
                    && updated.availableReplicas == updated.replicas

                if isComplete && (sawProgressing || tick >= 3) {
                    self.rolloutProgress = "Rollout complete"
                    // Names the deployment: the toast can land while the user is
                    // looking at a different one, where "all 10 replicas ready"
                    // alone reads as being about whatever is on screen.
                    self.showToast("\(depName): rollout complete — all \(updated.replicas) replicas ready")
                    // Keep the banner visible briefly so user sees "complete"
                    try? await Task.sleep(for: .seconds(3))
                    break
                }

                // The controller gave up (progress deadline, replica failure):
                // say so and stop, rather than "still in progress" until the
                // three minutes run out.
                if let reason = updated.failureReason, sawProgressing || tick >= 3 {
                    self.rolloutProgress = "Rollout failed"
                    self.showToast("\(depName): rollout failed — \(reason)", isError: true)
                    break
                }

                // Scaled to 0
                if updated.replicas == 0 && (sawProgressing || tick >= 3) {
                    self.rolloutProgress = "Scaled to 0"
                    try? await Task.sleep(for: .seconds(2))
                    break
                }

                if tick == 59 {
                    self.rolloutProgress = "Rollout still in progress..."
                    self.showToast("Rollout is taking longer than expected", isError: false)
                }

                try? await Task.sleep(for: .seconds(3))
            }

            self.rollingOut = false
            self.rolloutProgress = ""
        }
    }

    func stopRolloutPolling() {
        pollTask?.cancel()
        pollTask = nil
        rollingOut = false
        rolloutProgress = ""
        rolloutDeploymentId = nil
    }

    // MARK: - Pod actions

    func selectPod(_ pod: K8sPod) async {
        selectedPod = pod
        podLogs = ""
        await loadEvents(for: "Pod", name: pod.name, in: pod.namespace)
    }

    func loadPodLogs(container: String? = nil, tailLines: Int = 200, sinceSeconds: Int? = nil) async {
        guard let pod = selectedPod else { return }
        let ns = pod.namespace
        loadingLogs = true
        do {
            let fetched = try await client.getPodLogs(namespace: ns, name: pod.name, container: container,
                                                      tailLines: tailLines, sinceSeconds: sinceSeconds)
            // Logs are the pane people read most carefully, so showing one pod's
            // output under another's name is worth guarding even though the fetch
            // is usually quick.
            guard isStillSelected(kind: "Pod", name: pod.name, namespace: ns) else {
                loadingLogs = false
                return
            }
            podLogs = fetched.isEmpty ? "(no logs available)" : fetched
        } catch {
            guard isStillSelected(kind: "Pod", name: pod.name, namespace: ns) else {
                loadingLogs = false
                return
            }
            podLogs = "Error loading logs: \(error.localizedDescription)"
        }
        loadingLogs = false
    }

    func deletePod(_ pod: K8sPod) async {
        do {
            try await client.deletePod(namespace: pod.namespace, name: pod.name)
            showToast("Deleted pod \(pod.name)")
            selectedPod = nil
            try? await Task.sleep(for: .seconds(1))
            await loadResourcesForCurrentType()
        refreshSidebarCounts()
        } catch {
            showToast("Delete failed: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Service selection

    func selectService(_ svc: K8sService) async {
        selectedService = svc
        await loadEvents(for: "Service", name: svc.name, in: svc.namespace)
    }

    // MARK: - Events

    /// Whether `name` is still the selected resource of `kind`, in `namespace`.
    ///
    /// Every load has to ask this after its await. A request takes as long as it
    /// takes and the user is free to click elsewhere meanwhile, so a reply that
    /// arrives late describes a resource that may no longer be on screen —
    /// writing it anyway puts one resource's data under another one's name.
    /// Whether what a fetch was for is still what the user is looking at.
    ///
    /// The comparison is against the *selected object's* namespace, never the
    /// scope's. Reading it from the scope was wrong in both directions: in
    /// "all namespaces" the scope has no namespace, so this fell back to
    /// `default` and declared every result stale — secrets, logs and events
    /// were fetched correctly and then thrown away — while in a scoped list it
    /// only ever agreed by coincidence, since the object is in that namespace
    /// anyway. Name and namespace together identify the object; that is what
    /// this is asking about.
    func isStillSelected(kind: String, name: String, namespace: String) -> Bool {
        func matches(_ selectedName: String?, _ selectedNamespace: String?) -> Bool {
            selectedName == name && selectedNamespace == namespace
        }
        switch kind {
        case "Pod":        return matches(selectedPod?.name, selectedPod?.namespace)
        case "Deployment": return matches(selectedDeployment?.name, selectedDeployment?.namespace)
        case "Service":    return matches(selectedService?.name, selectedService?.namespace)
        case "Secret":     return matches(selectedSecret?.name, selectedSecret?.namespace)
        case "ConfigMap":  return matches(selectedConfigMap?.name, selectedConfigMap?.namespace)
        case "CronJob":    return matches(selectedCronJob?.name, selectedCronJob?.namespace)
        case "Ingress":    return matches(selectedIngress?.name, selectedIngress?.namespace)
        default:           return true   // cluster-scoped: nothing to race against
        }
    }

    /// Events for one object. The namespace belongs to the object, not to the
    /// current scope — in "all namespaces" the scope has none, and this used to
    /// fall back to `default`, quietly showing another namespace's events (or
    /// none) beside the resource you were reading.
    func loadEvents(for kind: String, name: String, in namespace: String? = nil) async {
        let ns = namespace ?? selectedNamespace?.name ?? "default"
        do {
            let fetched = try await client.getEvents(
                namespace: ns,
                fieldSelector: "involvedObject.name=\(name),involvedObject.kind=\(kind)"
            )
            // The events pane belongs to whatever is selected now, which may not
            // be what this fetch was for: clicking B while A's events are in
            // flight used to land A's events under B.
            guard isStillSelected(kind: kind, name: name, namespace: ns) else { return }
            // Assign only on a real change. This refetches every 5s while a detail
            // pane is open, and reassigning an identical array still invalidates
            // the view — the events list visibly reshuffled and lost scroll
            // position twelve times a minute for no reason.
            if fetched != events { events = fetched }
        } catch {
            // A failed refresh should not erase events that are already on screen;
            // only clear when there was nothing to preserve.
            if events.isEmpty { events = [] }
        }
    }

    // MARK: - Refresh

    /// ⌘R: re-read whatever this window is showing.
    func refreshCurrentDestination() async {
        userRefreshInFlight = true
        defer { userRefreshInFlight = false }
        switch selectedDestination {
        case .overview: await loadOverview()
        case .events: await loadClusterEvents()
        case .resource: await refreshCurrentResource()
        }
    }

    func refreshCurrentResource() async {
        let ownsFlag = !userRefreshInFlight
        if ownsFlag { userRefreshInFlight = true }
        defer { if ownsFlag { userRefreshInFlight = false } }
        await loadResourcesForCurrentType(restartWatch: false)

        // Keep the detail pane pointing at the refreshed copy of whatever is open,
        // matched by id — the value will have changed.
        if let dep = selectedDeployment, let updated = deployments.first(where: { $0.id == dep.id }) {
            selectedDeployment = updated
        }
        if let pod = selectedPod, let updated = pods.first(where: { $0.id == pod.id }) {
            selectedPod = updated
        }
        if let svc = selectedService, let updated = services.first(where: { $0.id == svc.id }) {
            selectedService = updated
        }
        if let cm = selectedConfigMap, let updated = configMaps.first(where: { $0.id == cm.id }) {
            selectedConfigMap = updated
        }
        if let cj = selectedCronJob, let updated = cronJobs.first(where: { $0.id == cj.id }) {
            selectedCronJob = updated
        }
        if let ing = selectedIngress, let updated = ingresses.first(where: { $0.id == ing.id }) {
            selectedIngress = updated
        }
    }

    func stageEdit(key: String, value: String) {
        if secretData.contains(where: { $0.key == key && $0.isBinary }) {
            showToast("\(key) is binary and can't be edited as text", isError: true)
            return
        }
        // Check if it's a new key
        if additions[key] != nil {
            additions[key] = value
            return
        }
        // Check if value matches original
        if let original = secretData.first(where: { $0.key == key }) {
            if original.value == value {
                modifications.removeValue(forKey: key)
            } else {
                modifications[key] = value
            }
        }
    }

    func stageDelete(key: String) {
        if additions[key] != nil {
            additions.removeValue(forKey: key)
        } else {
            deletions.insert(key)
            modifications.removeValue(forKey: key)
        }
    }

    func undoChange(key: String) {
        deletions.remove(key)
        modifications.removeValue(forKey: key)
        additions.removeValue(forKey: key)
    }

    func stageAdd(key: String, value: String) {
        guard !key.isEmpty else { return }
        if keyExists(key) {
            showToast("Key \"\(key)\" already exists", isError: true)
            return
        }
        additions[key] = value
        isAddingKey = false
    }

    /// Entry point for the Apply button — writing to a live secret always confirms,
    /// with an itemised summary of what is about to change.
    func requestSaveChanges() {
        guard hasChanges, let secret = selectedSecret else { return }

        var parts: [String] = []
        for (what, count) in [("add", additions.count), ("change", modifications.count), ("delete", deletions.count)]
        where count > 0 {
            parts.append("\(what) \(count) key\(count == 1 ? "" : "s")")
        }
        // "add 1 key, change 2 keys and delete 1 key"
        let summary = [parts.dropLast().joined(separator: ", "), parts.last ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " and ")

        var message = "This will \(summary) in \(secret.name) in \(secret.namespace)."
        if !deletions.isEmpty {
            message += "\n\nDeleted keys can't be recovered: \(deletions.sorted().joined(separator: ", "))."
        }

        confirm(
            title: "Apply changes to \(secret.name)?",
            message: message + productionWarning,
            confirmLabel: "Apply",
            destructive: !deletions.isEmpty
        ) { [weak self] in
            await self?.saveChanges()
        }
    }

    func saveChanges() async {
        // Same rule as the read: the secret names its own namespace. Taking it
        // from the scope meant Save did nothing at all — silently — whenever
        // the list was showing every namespace.
        guard let secret = selectedSecret else { return }
        let ns = secret.namespace
        guard hasChanges else { return }
        // Without the values there is no version to check the write against.
        guard secretIsLoaded else {
            showToast("\(secret.name) hasn't loaded, so nothing was applied.", isError: true)
            return
        }
        saving = true
        defer { saving = false }

        let count = changeCount
        var upserts = modifications
        for (key, value) in additions { upserts[key] = value }

        do {
            // One atomic merge-patch: all keys land, or none do.
            try await client.applySecretChanges(
                namespace: ns,
                name: secret.name,
                upserts: upserts,
                removals: Array(deletions),
                resourceVersion: secretResourceVersion
            )
            showToast("Applied \(count) change\(count == 1 ? "" : "s") successfully")
            clearChanges()
            await loadSecretData()
        } catch {
            // Keep the staged edits. The write was atomic, so nothing was applied —
            // discarding them here would destroy work the user can still retry.
            if case K8sError.requestFailed(409, _) = error {
                showToast(
                    "\(secret.name) changed in the cluster since you opened it. Reload to see the current values, then re-apply.",
                    isError: true
                )
            } else {
                showToast("Save failed — your changes are still staged: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func discardChanges() {
        clearChanges()
        showToast("Changes discarded")
    }

    /// Discard asks first: it throws away every staged edit at once and has
    /// no undo, unlike staging a single delete.
    func requestDiscardChanges() {
        let count = modifications.count + additions.count + deletions.count
        confirm(
            title: "Discard \(count) unapplied change\(count == 1 ? "" : "s")?",
            message: "Your edits to \(selectedSecret?.name ?? "this secret") haven't been applied. Discarding them can't be undone.",
            confirmLabel: "Discard",
            destructive: true
        ) { [weak self] in
            self?.discardChanges()
        }
    }

    private func clearChanges() {
        modifications = [:]
        deletions = []
        additions = [:]
    }

    // MARK: - Auto-lock

    /// Drop decoded secret values after a period of inactivity.
    ///
    /// Decoded secrets are ordinary Swift strings held in observable state, so they
    /// can't be zeroed and may reach swap. Not holding them any longer than needed
    /// is the meaningful mitigation available without a locked-buffer type: an
    /// unattended laptop stops having a namespace of plaintext credentials sitting
    /// in a window.
    ///
    /// Staged edits are never discarded — locking with unsaved work would destroy
    /// exactly the thing the user cares about, so an edited secret stays open.
    static let autoLockInterval: TimeInterval = 5 * 60

    private var autoLockTask: Task<Void, Never>?

    var isLocked = false

    /// Pointer and key activity push the auto-lock back out. It never unlocks:
    /// a lock clears the values from memory, so only "Show values" (which
    /// re-fetches them) may end it. Unlocking here used to turn "Values hidden"
    /// into an empty secret the moment the mouse moved.
    func noteUserActivity() {
        guard !isLocked else { return }
        scheduleAutoLock()
    }

    func scheduleAutoLock() {
        autoLockTask?.cancel()
        guard selectedSecret != nil else { return }

        autoLockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.autoLockInterval))
            guard !Task.isCancelled, let self else { return }
            self.lockSecrets()
        }
    }

    func lockSecrets() {
        // Unsaved work outranks the lock.
        guard !hasChanges, selectedSecret != nil else { return }
        secretData = []
        secretResourceVersion = nil
        isLocked = true
    }

    /// Re-fetch after a lock, when the user comes back to the window.
    func unlockSecrets() async {
        isLocked = false
        await loadSecretData()
        scheduleAutoLock()
    }

    private var toastDismissTask: Task<Void, Never>?

    func dismissToast() {
        toastDismissTask?.cancel()
        toastMessage = nil
    }

    /// Reads a toast out with VoiceOver, which doesn't notice text that
    /// appears on its own.
    static func announce(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError

        // Matching on the message text meant two identical toasts in a row shared
        // a dismissal — the second vanished on the first one's timer, after as
        // little as a moment on screen. Cancelling the previous timer gives every
        // toast its own full three seconds.
        toastDismissTask?.cancel()
        Self.announce(isError ? "Error: \(message)" : message)
        // Errors stay until closed: a failure read in three seconds, or
        // missed while looking elsewhere, is a failure nobody knows about.
        guard !isError else { return }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}

struct DisplayKV: Identifiable, Hashable {
    let id: String  // stable identity based on key
    let key: String
    let value: String
    var originalValue: String?
    let status: Status
    var isBinary = false

    enum Status { case none, modified, added, deleted }
}

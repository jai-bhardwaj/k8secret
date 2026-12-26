import SwiftUI

// MARK: - List

struct IngressesListView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
        PaneHeader(
            title: "Ingresses",
            subtitle: state.listSubtitle(for: .ingresses),
            changeScope: { state.namespaceMenuOpen = true })
        FilterField(prompt: "Filter ingresses…", text: $state.ingressSearch)
        List(state.filteredIngresses) { ing in
            IngressRow(ingress: ing, showNamespace: state.allNamespaces)
                .favouriteRow(.ingress, namespace: ing.namespace, name: ing.name)
                .vnextRow(isSelected: state.selectedIngress?.id == ing.id)
                .onTapGesture { state.selectedIngress = ing }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Theme.line)
                .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
        }
        .vnextKeyboardSelection(items: state.filteredIngresses, selection: $state.selectedIngress)
        .overlay {
            if state.isInitialLoad {
                ProgressView()
            } else if let reason = state.listFailure(for: .ingresses) {
                EmptyPane(icon: "exclamationmark.triangle", title: "Couldn't read Ingresses",
                          message: "In \(state.namespaceScopeName): \(reason).")
            } else if state.ingresses.isEmpty {
                EmptyPane(icon: "globe", title: "No Ingresses",
                          message: state.allNamespaces ? "No ingresses in any namespace." : "No ingresses in this namespace.")
            } else if state.filteredIngresses.isEmpty {
                EmptyPane(icon: "magnifyingglass", title: "No matches",
                          message: "No results for “\(state.ingressSearch)”.")
            }
        }
        }
        .vnextListPane()
        .motion(Motion.listChange, value: state.ingresses)
    }
}

struct IngressRow: View {
    let ingress: K8sIngress
    var showNamespace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(verbatim: ResourceNameText.wrappable(ingress.name))
                    .font(.system(size: 12.5, weight: .semibold))
                    .resourceName(ingress.name)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                StatusPill(text: ingress.tls ? "TLS" : "no TLS",
                           color: ingress.tls ? Theme.ok : Theme.warn)
                    .fixedSize()
                Text(ingress.age)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text3)
                    .monospacedDigit()
                    .fixedSize()
            }
            HStack(spacing: 6) {
                // Namespace leads the second line, as in every other list.
                if showNamespace { NamespaceBadge(name: ingress.namespace).fixedSize() }
                MetricChip(icon: "globe", text: ingress.primaryHost, hue: nil, truncates: true)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(ingress.name), host \(ingress.primaryHost)\(ingress.tls ? ", TLS" : ", no TLS")")
    }
}

// MARK: - Detail

struct IngressDetailView: View {
    @Environment(AppState.self) private var state

    enum DetailTab: String, CaseIterable { case overview = "Overview", yaml = "YAML" }
    @State private var tab = DetailTab.overview

    var body: some View {
        if let ing = state.selectedIngress {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    DetailBreadcrumb(type: "ingresses", namespace: ing.namespace)
                    HStack(spacing: 10) {
                        Text(verbatim: ing.name)
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                            .kerning(-0.25)
                            .fullName()
                        StatusPill(text: ing.tls ? "TLS terminated" : "no TLS",
                                   color: ing.tls ? Theme.ok : Theme.warn)
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)

                UnderlineTabBar(tabs: DetailTab.allCases.map { ($0, $0.rawValue) }, selection: $tab)
                    .padding(.top, 6)

                switch tab {
                case .yaml:
                    ResourceYAMLView(type: .ingresses, namespace: ing.namespace, name: ing.name)
                case .overview:
                    ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    section("Routing") {
                        KVGrid(rows: [
                            ("Host", ing.primaryHost, true),
                            ("Class", ing.className.isEmpty ? "—" : ing.className, false),
                            ("TLS", ing.tls ? "Terminated at ingress — \(ing.tlsHosts.joined(separator: ", "))" : "None", false),
                            ("Age", ing.age, false),
                        ])
                    }

                    section("Paths") {
                        pathsTable(ing)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .navigationTitle(ing.name)
        } else {
            ContentUnavailableView {
                Label("No Ingress Selected", systemImage: "globe")
            } description: {
                Text("Choose an ingress to see its hosts and paths.")
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Theme.text3)
            content()
        }
    }

    private func pathsTable(_ ing: K8sIngress) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("HOST").frame(maxWidth: 200, alignment: .leading)
                Text("PATH").frame(maxWidth: .infinity, alignment: .leading)
                Text("SERVICE")
            }
            .font(.system(size: 10.5, weight: .semibold))
            .kerning(0.5)
            .foregroundStyle(Theme.text3)
            .padding(.bottom, 6)
            ForEach(Array(ing.rules.enumerated()), id: \.offset) { i, rule in
                if i > 0 { Divider() }
                HStack(spacing: 12) {
                    Text(rule.host)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                        .lineLimit(1)
                    Text(rule.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    Spacer()
                    // The backend service is a link, not a label: routing
                    // questions end at the service, so take the user there.
                    Button {
                        jumpToService(rule.serviceName)
                    } label: {
                        Text("\(rule.serviceName):\(String(rule.servicePort))")
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(Theme.ChipButton())
                    .tip("Open service \(rule.serviceName)")
                }
                .padding(.vertical, 7)
            }
            if ing.rules.isEmpty {
                Text("No rules — this ingress routes nothing.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 7)
            }
        }
    }

    /// The backend lives in the ingress's own namespace; matching by name
    /// alone could open a same-named service somewhere else.
    private func jumpToService(_ name: String) {
        let namespace = state.selectedIngress?.namespace
        Task {
            await state.selectResourceType(.services)
            if let svc = state.services.first(where: {
                $0.name == name && (namespace == nil || $0.namespace == namespace)
            }) {
                state.selectedService = svc
            } else {
                state.showToast("Service \(name) isn't in the current namespace scope", isError: true)
            }
        }
    }
}

/// Label/value rows for detail panes — the prototype's `.kv` grid.
struct KVGrid: View {
    /// (label, value, monospaced)
    let rows: [(String, String, Bool)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0)
                        .foregroundStyle(Theme.text2)
                        .font(.system(size: 12))
                        .gridColumnAlignment(.leading)
                    Text(row.1)
                        .font(row.2 ? .system(.callout, design: .monospaced) : .callout)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}

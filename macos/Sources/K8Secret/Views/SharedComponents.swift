import SwiftUI

/// Small pieces every vNext row and detail pane shares. Centralised so a pod
/// row and a cronjob row can't drift apart — the design system lives in code
/// once, not per view.

// MARK: - Status pill

/// State as form before number: a tinted capsule with a leading dot. The dot
/// pulses only for in-progress states, so motion means "working", never
/// decoration.
struct StatusPill: View {
    let text: String
    let color: Color
    var pulses = false

    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .opacity(pulses && dim ? 0.35 : 1)
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .fixedSize()
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(Theme.soft(color), in: Capsule())
        .onAppear {
            guard pulses, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { dim = true }
        }
        .accessibilityLabel(text)
    }
}

// MARK: - Metric chip

/// A metric on the row itself: hue answers "what is this number" (blue = CPU,
/// violet = memory) before the number is read; the optional pressure badge
/// answers "should I care".
struct MetricChip: View {
    let icon: String
    let text: String
    /// nil = neutral chip (schedules, hosts); otherwise the metric's hue.
    let hue: Color?
    var pressure: Int? = nil
    /// For unbounded dynamic strings (hostnames, cron schedules): the chip
    /// yields and middle-truncates instead of refusing compression.
    var truncates = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
            Text(text)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .truncationMode(truncates ? .middle : .tail)
            if let pressure {
                // Inside its own soft badge, "comfortably below requests" is
                // worth saying in green — unlike a bare number on the canvas,
                // which is where colouring the healthy case went wrong.
                let level = pressure > 85 ? Theme.bad : (pressure > 60 ? Theme.warn : Theme.ok)
                Text("R\(pressure)%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 0.5)
                    .foregroundStyle(level)
                    .background(Theme.soft(level), in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .fixedSize(horizontal: !truncates, vertical: true)
        .foregroundStyle(hue ?? Color.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Namespace badge

/// Shown on rows only in All Namespaces scope — the one situation where a row
/// needs to say where it lives.
struct NamespaceBadge: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .foregroundStyle(Theme.text2)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 5))
            .lineLimit(1)
    }
}

// MARK: - Stat card

/// The detail pane's summary row: label above, value below, big and tabular.
struct StatCard: View {
    /// Every stat card is this tall, so a row of them reads as one grid
    /// whatever the label or value.
    static let height: CGFloat = 78
    let label: String
    let value: String
    /// The prototype's `<small>` inside the value — "3 / 5", where the total
    /// is context rather than the number you are reading.
    var suffix: String? = nil
    var mono = false
    var valueColor: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            (Text(value)
                .font(.system(size: 19, weight: .bold, design: mono ? .monospaced : .default))
                .foregroundStyle(valueColor ?? Theme.text)
             + Text(suffix ?? "")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.text3))
                .kerning(-0.3)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .frame(height: Self.height)
        // No border: the prototype's stat is a raised pane on the canvas, and
        // a hairline around it turned it into a box.
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)\(suffix ?? "")")
    }
}

// MARK: - List column chrome (the prototype's listhead / filterrow / rows)

/// Pane header: bold title, muted count subtitle, optional trailing action —
/// the prototype's `.listhead`, living inside the pane instead of the toolbar.
struct PaneHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    /// Set on namespaced lists: the subtitle ("12 in payments") becomes a
    /// button that opens the namespace picker, right where the scope is read.
    var changeScope: (() -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    private var titleText: some View {
        Text(title)
            .font(.system(size: 26, weight: .medium))
            .kerning(-0.39)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
    }

    @ViewBuilder
    private var subtitleText: some View {
        let text = Text(subtitle)
            .font(.system(size: 13))
            .lineLimit(1)
            .truncationMode(.middle)
        if let changeScope {
            ScopeSubtitleButton(label: text, action: changeScope)
        } else {
            text.foregroundStyle(Theme.text3)
        }
    }

    var body: some View {
        // The prototype's `.listhead`: the pane's name is a heading, not a
        // label — 26px at medium weight, with the count beside it.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                titleText
                subtitleText
                Spacer(minLength: 4)
                trailing
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    titleText
                    Spacer(minLength: 4)
                    trailing
                }
                subtitleText
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }
}

extension PaneHeader where Trailing == EmptyView {
    init(title: String, subtitle: String, changeScope: (() -> Void)? = nil) {
        self.init(title: title, subtitle: subtitle, changeScope: changeScope) { EmptyView() }
    }
}

private struct ScopeSubtitleButton<Label: View>: View {
    let label: Label
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                label
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(hovering ? Theme.text : Theme.text3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .tip("Change namespace")
    }
}

/// The in-pane filter input — an inset well, not a toolbar item.
struct FilterField: View {
    @Environment(\.clusterAccent) private var accent
    @Environment(AppState.self) private var state
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(focused ? accent : Theme.line, lineWidth: 1)
            )
            .focused($focused)
            // Esc in the field clears it first, then leaves it — Finder's
            // and Mail's search behaviour.
            .onExitCommand {
                if text.isEmpty { focused = false } else { text = "" }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .motion(Motion.stateChange, value: focused)
            // ⌘F jumps into the list's filter, as in every Mac list app.
            .background {
                // Off while a panel is over the list, so ⌘F there stays the
                // panel's own (find in the YAML editor, say).
                let overlaid = state.showYAMLEditor || state.settingsOpen || state.paletteOpen
                    || state.confirmAction != nil || state.clusterSwitcherOpen || state.namespaceMenuOpen
                Button("Filter") { focused = true }
                    .disabled(overlaid)
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
    }
}

/// Row chrome with the prototype's three states: rest, hover (inset), and
/// selected (accent-soft). Applied to row *content*; the List's own selection
/// drawing is disabled with a clear listRowBackground.
struct VNextRow: ViewModifier {
    let isSelected: Bool
    var hoverKey: String? = nil
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let hoverKey,
                   ProcessInfo.processInfo.environment["K8SECRET_UITEST_HOVERROW"] == hoverKey {
                    hovering = true
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background {
                // Prototype selection grammar: sel-row fill + theme-aware
                // ring; hover is the recessed wash. Rounded 12 like the
                // prototype's cards-on-canvas rows.
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.selRow)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.selRing, lineWidth: 1)
                        )
                } else if hovering {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.inset)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .motion(Motion.stateChange, value: hovering)
            // VoiceOver reads a row as one item ("api-gateway, payments, 3 of
            // 3 ready") that opens on activate and says when it's selected,
            // instead of a scatter of loose labels with no action.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The star that pins a row to the top of its list (issue #11): filled when
/// starred, offered on hover, and in the row's right-click menu. In list rows
/// it sits in its own fixed leading slot, inside the row highlight, so it never
/// touches the name and nothing shifts when it appears. The namespace menu
/// keeps it in the row's leading padding (`inGutter: false`).
struct FavouriteRow: ViewModifier {
    @Environment(AppState.self) private var state
    let kind: Favourites.Kind
    let namespace: String
    let name: String
    var inGutter = true
    @State private var hovering = false

    /// Width the star slot takes in list rows; ListColumnHeader matches it.
    static let gutter: CGFloat = 18

    func body(content: Content) -> some View {
        let starred = state.isFavourite(kind, namespace: namespace, name: name)
        Group {
            if inGutter {
                HStack(spacing: 0) {
                    star(starred: starred, visible: starred || hovering)
                        .frame(width: Self.gutter, alignment: .leading)
                    content
                }
            } else {
                content
                    .overlay(alignment: .leading) {
                        star(starred: starred, visible: starred || hovering)
                    }
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button {
                state.toggleFavourite(kind, namespace: namespace, name: name)
            } label: {
                Label(starred ? "Remove from Favourites" : "Add to Favourites",
                      systemImage: starred ? "star.slash" : "star")
            }
        }
    }

    @ViewBuilder
    private func star(starred: Bool, visible: Bool) -> some View {
        if visible {
            Button {
                state.toggleFavourite(kind, namespace: namespace, name: name)
            } label: {
                Image(systemName: starred ? "star.fill" : "star")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(starred ? Theme.warn : Theme.text3)
                    .frame(width: 14, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tip(starred ? "Unpin from the top of the list" : "Pin to the top of the list")
            .accessibilityLabel(starred ? "Remove \(name) from favourites" : "Add \(name) to favourites")
        } else {
            Color.clear.frame(width: 14, height: 20)
        }
    }
}

extension View {
    func vnextRow(isSelected: Bool, hoverKey: String? = nil) -> some View {
        modifier(VNextRow(isSelected: isSelected, hoverKey: hoverKey))
    }

    func favouriteRow(_ kind: Favourites.Kind, namespace: String, name: String,
                      inGutter: Bool = true) -> some View {
        modifier(FavouriteRow(kind: kind, namespace: namespace, name: name, inGutter: inGutter))
    }

    /// Arrow-key selection for the custom lists. The native List selection is
    /// deliberately unused — its focused state paints the system accent over
    /// the row, which is exactly the look the design forbids — so the pane
    /// takes focus itself and moves selection with ↑↓.
    func vnextKeyboardSelection<Item: Identifiable & Equatable>(
        items: @escaping @autoclosure () -> [Item],
        selection: Binding<Item?>
    ) -> some View {
        self
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.downArrow) {
                let list = items()
                guard !list.isEmpty else { return .ignored }
                let i = list.firstIndex { $0.id == selection.wrappedValue?.id }
                selection.wrappedValue = list[min(list.count - 1, (i ?? -1) + 1)]
                return .handled
            }
            .onKeyPress(.upArrow) {
                let list = items()
                guard !list.isEmpty else { return .ignored }
                let i = list.firstIndex { $0.id == selection.wrappedValue?.id }
                selection.wrappedValue = list[max(0, (i ?? 1) - 1)]
                return .handled
            }
    }

    /// The pane-level styling every vNext list column shares.
    func vnextListPane() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.panel)
    }
}

/// Compact empty state — the prototype's small-icon center, not the giant
/// native ContentUnavailableView.
struct EmptyPane: View {
    let icon: String
    let title: String
    let message: String
    /// Shows "Try Again" under the message.
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 26))
                .foregroundStyle(Theme.text3)
            Text(title)
                .font(.system(size: 13.5, weight: .bold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if let retry {
                Button("Try Again", action: retry)
                    .buttonStyle(Theme.SoftPill())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .background(Theme.panel)
    }
}

/// In place of a list that could not be read: which one, where, why, and a way
/// to ask again. Rights are often given while the refusal is on screen.
struct UnreadableListPane: View {
    @Environment(AppState.self) private var state
    let type: ResourceType
    let reason: String

    var body: some View {
        EmptyPane(icon: "exclamationmark.triangle", title: "Couldn't read \(type.rawValue)",
                  message: "In \(state.namespaceScopeName): \(reason).") {
            Task { await state.refreshCurrentDestination() }
        }
    }
}

// MARK: - Underline tabs (the prototype's detail tabs)

struct UnderlineTabBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.0) { tab, label in
                TabButton(
                    label: label,
                    isActive: selection == tab,
                    namespace: underline
                ) { selection = tab }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .motion(Motion.stateChange, value: selection)
    }

    private struct TabButton: View {
        @Environment(\.clusterAccent) private var accent
        let label: String
        let isActive: Bool
        let namespace: Namespace.ID
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                Text(label)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isActive ? Color.primary : (hovering ? Theme.text2 : Theme.text3))
                    .padding(.horizontal, 13)
                    .padding(.top, 7)
                    .padding(.bottom, 9)
                    .overlay(alignment: .bottom) {
                        if isActive {
                            accent
                                .frame(height: 2)
                                .matchedGeometryEffect(id: "underline", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }
}

/// The prototype's rollout ring: a determinate arc, not a spinner. A rollout
/// has a number — showing a spinner instead throws it away.
struct ProgressRing: View {
    let fraction: Double
    var size: CGFloat = 16
    var lineWidth: CGFloat = 3
    @Environment(\.clusterAccent) private var accent

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.soft(accent), lineWidth: lineWidth)
            Circle()
                // A sliver even at zero, so the ring reads as "started".
                .trim(from: 0, to: max(0.03, min(1, fraction)))
                .stroke(accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .motion(Motion.progress, value: fraction)
        .accessibilityHidden(true)
    }
}

/// "**api** rolling out — 197 of 300 replicas ready … 62%", to the prototype's
/// `.banner` spec: accent ring, accent border, accent-soft fill.
struct RolloutBanner: View {
    let name: String
    let ready: Int
    let total: Int
    /// Set when the deployment controller has given up on this rollout. The
    /// banner then says so, in the error color, instead of a percentage that
    /// reads as "still going" (a stuck rollout used to sit at "0%" for ever).
    var failure: String? = nil
    /// Pods of it that keep crashing. "Rolling out, 0%" is then not the news.
    var crashing = 0
    var onDismiss: (() -> Void)? = nil
    @Environment(\.clusterAccent) private var clusterAccent

    private var fraction: Double { total > 0 ? Double(ready) / Double(total) : 0 }
    private var accent: Color { failure == nil && crashing == 0 ? clusterAccent : Theme.bad }
    private var crashText: String { "\(crashing) pod\(crashing == 1 ? "" : "s") crash-looping" }

    var body: some View {
        HStack(spacing: 10) {
            ProgressRing(fraction: fraction)
                .environment(\.clusterAccent, accent)

            Group {
                if let failure {
                    Text(name).bold() + Text(" rollout failed — \(ready) of \(total) replicas ready. \(failure)")
                } else if crashing > 0 {
                    Text(name).bold() + Text(" — \(crashText), \(ready) of \(total) replicas ready")
                } else {
                    Text(name).bold() + Text(" rolling out — \(ready) of \(total) replicas ready")
                }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.text)
            .lineLimit(failure == nil ? 1 : 2)
            .truncationMode(.middle)
            .tip(failure ?? "")

            Spacer(minLength: 8)

            Group {
                if failure != nil {
                    Text("Failed")
                } else if crashing > 0 {
                    Text("Crash-looping")
                } else {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .contentTransition(.numericText())
                }
            }
            .font(.system(size: 12.5, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(accent)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.text3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tip("Stop watching this rollout")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.soft(accent), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(accent, lineWidth: 1)
        )
        // Replica counts arrive in steps from the poll; the banner moves
        // between them rather than snapping.
        .motion(Motion.progress, value: ready)
        .motion(Motion.progress, value: total)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(failure.map { "\(name) rollout failed, \(ready) of \(total) replicas ready. \($0)" }
                            ?? "\(name) \(crashing > 0 ? crashText : "rolling out"), \(ready) of \(total) replicas ready")
    }
}

/// The prototype's `.cols`: a muted header over a grid list, so the numbers
/// beside a name are labelled rather than guessed at.
struct ListColumnHeader: View {
    let columns: [(String, CGFloat?)]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                if let width = column.1 {
                    Text(column.0.uppercased())
                        .frame(width: width, alignment: .trailing)
                } else {
                    Text(column.0.uppercased())
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.system(size: 10, weight: .semibold))
        .kerning(0.8)
        .foregroundStyle(Theme.text3)
        .padding(.horizontal, 16)
        // Rows start after the favourite star's slot; keep NAME over the names.
        .padding(.leading, FavouriteRow.gutter)
        .padding(.bottom, 6)
    }
}

// MARK: - Detail chrome (the prototype's breadcrumb + SPEC grammar)

/// The line above every detail pane: `ctx / namespace / type` — where am I,
/// answered before the name.
struct DetailBreadcrumb: View {
    @Environment(AppState.self) private var state
    let type: String
    /// The open resource's own namespace. With "All namespaces" chosen the
    /// scope alone said "all", so two same-named resources looked identical
    /// once opened.
    var namespace: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            Text(state.context)
            Text("/").foregroundStyle(Theme.text3)
            Text(namespace ?? (state.allNamespaces ? "all" : (state.selectedNamespace?.name ?? "—")))
            Text("/").foregroundStyle(Theme.text3)
            Text(type)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.text3)
        .lineLimit(1)
    }
}

/// The prototype's SPEC/PLACEMENT row: muted label column, mono value.
struct KVDetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.text3)
                .frame(width: 170, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3.5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

// MARK: - Resource names

enum ResourceNameText {
    /// The name with a zero-width break after each separator ("-", "_",
    /// ".", "/"), for display only. Line breaking won't split "-" before a
    /// digit ("cd-4mm8b"), so pod names broke mid-token, and keys such as
    /// STRIPE_LIVE_WEBHOOK_… had nowhere to break at all. Hover text and
    /// anything copied use the real name.
    static func wrappable(_ name: String) -> String {
        var out = ""
        out.reserveCapacity(name.count + 8)
        for ch in name {
            out.append(ch)
            if ch == "-" || ch == "_" || ch == "." || ch == "/" { out.append("\u{200B}") }
        }
        return out
    }
}

extension View {
    /// One rule for every resource name in a list, menu or row: wrap onto a
    /// second line rather than cut (Kubernetes names break cleanly at their
    /// hyphens), cut in the middle only past two lines, and always show the
    /// whole name on hover. Detail headers use `fullName()` instead.
    func resourceName(_ name: String, lines: Int = 2) -> some View {
        self
            .lineLimit(lines)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
            .tip(name)
    }

    /// A selected resource's name in its detail header: always in full,
    /// wrapping as needed, and selectable for copying.
    func fullName() -> some View {
        self
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

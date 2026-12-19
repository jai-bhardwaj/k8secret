import SwiftUI

/// The guided tour: five coach marks over the real interface.
///
/// Nothing here is a screenshot or a mock — each stop spotlights the actual
/// control by measuring it (`TourSpotKey`), so the tour cannot drift out of
/// sync with the app the way a hand-drawn onboarding always eventually does.
/// A stop whose control isn't on screen (rail collapsed, window compact) is
/// simply skipped rather than pointing at nothing.
enum TourSpot: Hashable, CaseIterable {
    case rail, namespaceScope, search, secrets, clusterSwitcher
}

struct TourSpotKey: PreferenceKey {
    static let defaultValue: [TourSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TourSpot: Anchor<CGRect>],
                       nextValue: () -> [TourSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Publish this control's bounds so the tour can spotlight it.
    func tourSpot(_ spot: TourSpot) -> some View {
        anchorPreference(key: TourSpotKey.self, value: .bounds) { [spot: $0] }
    }

    /// The same, for one item inside a loop.
    @ViewBuilder
    func tourSpotIf(_ condition: Bool, _ spot: TourSpot) -> some View {
        if condition { tourSpot(spot) } else { self }
    }
}

struct TourStep {
    let spot: TourSpot
    let title: String
    let body: String
    /// Toolbar controls are hosted by NSToolbar, outside SwiftUI's preference
    /// tree, so a preference cannot measure them — AppKit can, and the tour is
    /// handed those rectangles separately.
    var inToolbar = false
    /// A stop that opens the thing it is describing. Talking about switching
    /// clusters while the switcher is shut teaches nothing — the tour opens it,
    /// spotlights the real panel, and closes it again on the way out.
    var opensClusterSwitcher = false
    /// Same, for the namespace menu.
    var opensNamespaceMenu = false
}

let tourSteps: [TourStep] = [
    TourStep(spot: .rail,
             title: "Your cluster, by shape",
             body: "Workloads, network and config each keep their own place, and the counts follow whatever scope you're in."),
    TourStep(spot: .namespaceScope,
             title: "One namespace, or all of them",
             body: "This menu sets your scope. Everything downstream — lists, counts, events, the health ring — follows it.",
             opensNamespaceMenu: true),
    TourStep(spot: .search,
             title: "Jump straight to anything",
             body: "⌘K finds a pod, a secret or a namespace by name, wherever in the cluster it lives, and takes you there.",
             inToolbar: true),
    TourStep(spot: .secrets,
             title: "Secrets stay covered",
             body: "Values are masked until you ask for them, and nothing leaves the window without you saying so."),
    TourStep(spot: .clusterSwitcher,
             title: "Every window is one cluster",
             body: "This is the cluster switcher (⌃⌘K, or the cluster pill in the toolbar). Pick a cluster to move this window, or ⌘N to open another cluster in a window of its own.",
             opensClusterSwitcher: true),
]

/// The overlay itself. Sits above the app, dims everything except the control
/// it is talking about, and moves between stops in one continuous motion.
struct GuidedTourView: View {
    @Binding var step: Int?
    let spots: [TourSpot: Anchor<CGRect>]
    /// Toolbar items, measured through AppKit in the same coordinates.
    let toolbarSpots: [TourSpot: CGRect]
    let proxy: GeometryProxy

    @Environment(\.colorScheme) private var scheme
    @Environment(AppState.self) private var state
    /// The spotlight's own state, so a rectangle that arrives late — a panel
    /// this stop opened, a list still settling — glides in rather than
    /// appearing where the last one was.
    @State private var spot: CGRect?

    /// Snappy, and no overshoot: a spotlight that springs past its target and
    /// comes back reads as a glitch, however brief.
    private static let travel = Animation.spring(response: 0.32, dampingFraction: 0.92)

    /// Stops that can be shown here: either their control was measured, or
    /// they live in the titlebar and don't need to be.
    private var visibleSteps: [TourStep] {
        let usable = tourSteps.filter {
            spots[$0.spot] != nil || toolbarSpots[$0.spot] != nil
                || $0.opensClusterSwitcher || $0.opensNamespaceMenu
        }
        return usable.isEmpty ? tourSteps : usable
    }

    private var current: TourStep? {
        guard let step else { return nil }
        return visibleSteps[min(max(0, step), visibleSteps.count - 1)]
    }

    /// Where the spotlight belongs right now, measured this instant — from the
    /// view tree where it can be, from the toolbar where it can't.
    private var measured: CGRect? {
        guard let current else { return nil }
        if let anchor = spots[current.spot] {
            return proxy[anchor].insetBy(dx: -8, dy: -8)
        }
        if let toolbar = toolbarSpots[current.spot] {
            return toolbar.insetBy(dx: -6, dy: -6)
        }
        return nil
    }

    /// What the spotlight is actually drawn at — the last measurement, held
    /// while a new one is on its way.
    private var rect: CGRect? { spot }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let current {
                // The scrim, with the spotlight punched out of it.
                Rectangle()
                    .fill(.black.opacity(0.55))
                    .overlay(alignment: .topLeading) {
                        if let rect {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
                    .ignoresSafeArea()
                    .onTapGesture { advance(1) }

                if let rect {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .shadow(color: .white.opacity(0.28), radius: 12)
                        .allowsHitTesting(false)
                }

                card(current)
                    .offset(x: cardOrigin.x, y: cardOrigin.y)

                // Esc ends the tour from anywhere. `onExitCommand` alone only
                // heard it while the tour itself had keyboard focus, which it
                // usually didn't, so Esc did nothing.
                Button("End tour") { finish() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .animation(Self.travel, value: spot)
        .animation(Self.travel, value: step)
        .onExitCommand { finish() }
        .onChange(of: measured, initial: true) { _, new in
            // A missing rectangle for the *current* stop means its target is
            // still settling, so the last one is held and glided from. A stop
            // that has no target at all clears it — otherwise the spotlight
            // stayed on the previous control while the card talked about
            // something else entirely.
            if let new {
                withAnimation(Self.travel) { spot = new }
            } else if current.map({ spots[$0.spot] == nil && toolbarSpots[$0.spot] == nil }) ?? true {
                withAnimation(Self.travel) { spot = nil }
            }
        }
        .onChange(of: step, initial: true) { _, _ in
            let switcher = current?.opensClusterSwitcher ?? false
            let namespaces = current?.opensNamespaceMenu ?? false
            // The tour says "the cluster pill in the toolbar", so the switcher
            // opens there, not above the status bar.
            if switcher { state.clusterSwitcherFromToolbar = true }
            if state.clusterSwitcherOpen != switcher { state.clusterSwitcherOpen = switcher }
            if state.namespaceMenuOpen != namespaces { state.namespaceMenuOpen = namespaces }
        }
    }

    /// One card, which glides. Only its contents change — giving the whole
    /// card an identity per stop meant two glass panels and two sets of words
    /// cross-fading on top of each other while it moved.
    private func card(_ stepModel: TourStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            copy(stepModel)
                .id(step)
                .transition(.asymmetric(
                    // The old words leave before the new ones arrive, so the
                    // two are never legible at once.
                    insertion: .opacity.animation(.easeOut(duration: 0.16 * Motion.scale)
                        .delay(0.13 * Motion.scale)),
                    removal: .opacity.animation(.easeIn(duration: 0.11 * Motion.scale))))
        }
        .padding(16)
        .frame(width: Self.cardWidth, alignment: .leading)
        .popGlass(radius: 16)
        .shadow(color: .black.opacity(0.35), radius: 26, y: 12)
    }

    private func copy(_ stepModel: TourStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(stepModel.title)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)

            Text(stepModel.body)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    ForEach(visibleSteps.indices, id: \.self) { i in
                        Circle()
                            .fill(i == (step ?? 0) ? Theme.text : Theme.text3.opacity(0.45))
                            .frame(width: 5, height: 5)
                    }
                }
                Spacer(minLength: 12)
                if (step ?? 0) > 0 {
                    Button("Back") { advance(-1) }
                        .buttonStyle(Theme.SoftPill())
                }
                Button((step ?? 0) == visibleSteps.count - 1 ? "Done" : "Next") { advance(1) }
                    .buttonStyle(Theme.PrimaryPill())
            }
            .padding(.top, 2)
        }
    }

    private static let cardWidth: CGFloat = 300

    /// Put the card beside the spotlight, on whichever side has room, and keep
    /// it inside the window no matter how small the window is.
    private var cardOrigin: CGPoint {
        let size = proxy.size
        let height: CGFloat = 170, gap: CGFloat = 16, pad: CGFloat = 14

        guard let rect else {
            return CGPoint(x: (size.width - Self.cardWidth) / 2, y: (size.height - height) / 2)
        }

        // Beside the spotlight is always the first choice — a card talking
        // about a full-height rail must not end up shoved against the titlebar.
        func vertical() -> CGFloat {
            min(max(pad, rect.midY - height / 2), max(pad, size.height - height - pad))
        }
        if rect.maxX + gap + Self.cardWidth <= size.width - pad {
            return CGPoint(x: rect.maxX + gap, y: vertical())
        }
        if rect.minX - gap - Self.cardWidth >= pad {
            return CGPoint(x: rect.minX - gap - Self.cardWidth, y: vertical())
        }

        // No room on either side: below the spotlight, or above it when the
        // window's bottom is closer.
        let x = min(max(pad, rect.midX - Self.cardWidth / 2), max(pad, size.width - Self.cardWidth - pad))
        let below = rect.maxY + gap
        let y = below + height <= size.height - pad ? below : max(pad, rect.minY - gap - height)
        // At the smallest window sizes neither side may fit; keep the card
        // inside the window rather than half off its bottom edge.
        return CGPoint(x: x, y: min(y, max(pad, size.height - height - pad)))
    }

    private func advance(_ delta: Int) {
        let next = (step ?? 0) + delta
        if next < 0 { return }
        if next >= visibleSteps.count { finish(); return }
        // One transaction for the move: the modifiers above carry it, so this
        // does not start a second animation racing the first.
        step = next
    }

    private func finish() {
        Welcome.completeTour()
        state.clusterSwitcherOpen = false
        state.namespaceMenuOpen = false
        withAnimation(Theme.easeOut) { step = nil }
    }
}

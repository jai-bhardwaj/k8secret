import SwiftUI
import AppKit

// MARK: - The app's one tooltip
//
// Replaces macOS's `.help` tooltip everywhere: that one is the system's pale
// box, arrives after a long wait, and looks nothing like the rest of the app.
// This one uses the app's own glass, appears after a short pause, sits under
// the control (or over it near the window's bottom edge), always stays inside
// the window, and goes away the moment you click.
//
// It draws on a layer at the top of each window (`tooltipHost()`), not inside
// the hovered view, so no list, scroll view or panel can clip it.

/// The tooltip currently showing in one window.
@MainActor
@Observable
final class TooltipCenter {
    struct Tip: Equatable {
        let id: UUID
        let text: String
        /// The hovered control, in window coordinates.
        let frame: CGRect
    }

    private(set) var current: Tip?

    func show(_ tip: Tip) { current = tip }

    func hide(_ id: UUID) {
        if current?.id == id { current = nil }
    }

    /// Bumped by every click, key or scroll, so a tip still waiting to show
    /// for a control you've already clicked never appears after the click.
    private(set) var inputGeneration = 0

    func hideAll() {
        inputGeneration &+= 1
        if current != nil { current = nil }
    }

    /// Any click, key or scroll in the app hides the tip. Watched, not
    /// handled: the event still goes where it was going. (A tap gesture on
    /// the hovered view did this before, and it swallowed row clicks.)
    private var monitor: Any?

    func startWatchingInput() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        ) { [weak self] event in
            self?.hideAll()
            return event
        }
    }

    func stopWatchingInput() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

extension View {
    /// Shows `text` in the app's tooltip on hover. Use instead of `.help`.
    /// Outside a `tooltipHost()` it falls back to the system tooltip.
    func tip(_ text: String) -> some View {
        modifier(TipModifier(text: text))
    }

    /// Gives a window (or a sheet, which is a window of its own) its tooltip
    /// layer. Put once at the root.
    func tooltipHost() -> some View {
        modifier(TooltipHost())
    }
}

private struct TooltipHost: ViewModifier {
    @State private var center = TooltipCenter()

    func body(content: Content) -> some View {
        content
            .environment(center)
            .overlay { TooltipLayer().environment(center) }
            .onAppear { center.startWatchingInput() }
            .onDisappear { center.stopWatchingInput() }
    }
}

private struct TipModifier: ViewModifier {
    let text: String
    @Environment(TooltipCenter.self) private var center: TooltipCenter?
    @State private var id = UUID()
    @State private var frame: CGRect = .zero
    @State private var pending: Task<Void, Never>?

    /// Long enough not to flash while the pointer crosses the window, short
    /// enough to feel like an answer (the system's is about a second).
    static let delay: Duration = .milliseconds(450)

    @ViewBuilder
    func body(content: Content) -> some View {
        if text.isEmpty {
            content
        } else if let center {
            content
                .background {
                    GeometryReader { geo in
                        let f = geo.frame(in: .global)
                        Color.clear
                            .onAppear { frame = f }
                            .onChange(of: f) { _, new in frame = new }
                    }
                }
                .onHover { inside in
                    pending?.cancel()
                    guard inside else { center.hide(id); return }
                    let generation = center.inputGeneration
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: Self.delay)
                        guard !Task.isCancelled, center.inputGeneration == generation else { return }
                        center.show(.init(id: id, text: text, frame: frame))
                    }
                }
                .onDisappear {
                    pending?.cancel()
                    center.hide(id)
                }
                .accessibilityHint(text)
        } else {
            content.help(text)
        }
    }
}

/// Draws the current tip beside its control, clamped inside the window.
private struct TooltipLayer: View {
    @Environment(TooltipCenter.self) private var center
    @State private var size: CGSize = .zero

    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            if let tip = center.current {
                let origin = geo.frame(in: .global).origin
                let control = tip.frame.offsetBy(dx: -origin.x, dy: -origin.y)
                let half = CGSize(width: size.width / 2, height: size.height / 2)
                let below = control.maxY + Self.gap + half.height
                let fitsBelow = below + half.height <= geo.size.height - Self.margin
                let y = fitsBelow ? below : control.minY - Self.gap - half.height
                let x = min(max(control.midX, half.width + Self.margin),
                            geo.size.width - half.width - Self.margin)
                TipCard(text: tip.text)
                    .background {
                        GeometryReader { card in
                            Color.clear
                                .onAppear { size = card.size }
                                .onChange(of: card.size) { _, new in size = new }
                        }
                    }
                    .position(x: x, y: max(y, half.height + Self.margin))
                    // Hidden until measured, so it never flashes in the corner.
                    .opacity(size == .zero ? 0 : 1)
                    .transition(.opacity)
                    .id(tip.id)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .motion(Motion.stateChange, value: center.current)
    }
}

/// The tooltip's look: the flyout glass over a solid base, so text under it
/// never reads through, with the app's type. Short tips hug their text; long
/// ones wrap at 340 pt, and the card grows to fit every line.
struct TipCard: View {
    let text: String
    @Environment(\.colorScheme) private var scheme
    @State private var natural: CGFloat?

    private static let maxWidth: CGFloat = 340
    private static let font = Font.system(size: 12)

    /// Breaks only at separators ("-", "_", ".", "/") or spaces, never mid-word:
    /// a long key used to wrap as "EU_WES / T_1".
    private var shown: String { ResourceNameText.wrappable(text) }

    var body: some View {
        Text(verbatim: shown)
            .font(Self.font)
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading)
            // Laid out at a definite width, so the height is that of the
            // wrapped text (sizing to the unwrapped line drew a one-line
            // card under four lines of text).
            .frame(width: natural.map { min($0, Self.maxWidth) }, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                // The text on one line, unseen, to learn its natural width.
                Text(verbatim: shown)
                    .font(Self.font)
                    .fixedSize()
                    .hidden()
                    .background {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { natural = ceil(geo.size.width) }
                                .onChange(of: geo.size.width) { _, w in natural = ceil(w) }
                        }
                    }
            }
            .opacity(natural == nil ? 0 : 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(scheme == .dark ? Color(hex: 0x16223D).opacity(0.94) : Color.white.opacity(0.94))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(scheme == .dark ? 0.16 : 0.5), lineWidth: 1)
            }
            .floatGlass(radius: 8)
            .fixedSize()
    }
}

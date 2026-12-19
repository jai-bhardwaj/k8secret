import SwiftUI

/// Shared motion vocabulary.
///
/// Two reasons this is central rather than sprinkled through the views. Values
/// arrive on their own here — a watch stream inserts and removes rows while the
/// user is reading — so the motion telling them what changed has to be
/// consistent, not per-view improvisation. And every one of these has to honour
/// Reduce Motion: animation in a tool people keep open all day is a liability if
/// it can't be turned off.
enum Motion {
    /// Rows appearing or leaving a list.
    static let listChange = Animation.easeOut(duration: 0.22 * scale)
    /// Small state flips — a spinner, a badge, a reveal.
    static let stateChange = Animation.easeOut(duration: 0.15 * scale)
    /// Panels and banners entering or leaving.
    static let panel = Animation.easeInOut(duration: 0.25 * scale)
    /// A bar or count moving to a new value (rollout progress, ready counts):
    /// slow enough to read as a change, not a jump.
    static let progress = Animation.easeInOut(duration: 0.5 * scale)

    /// Debug-only: stretches every duration so a 250ms transition can be
    /// inspected frame by frame. Inert without the environment variable, same
    /// contract as the UI test hooks.
    static let scale: Double = {
        Double(ProcessInfo.processInfo.environment["K8SECRET_UITEST_SLOWMO"] ?? "") ?? 1
    }()
}

extension View {
    /// Animate `value`, unless the user has asked the system for less motion.
    ///
    /// SwiftUI does not apply Reduce Motion to `.animation` automatically, so
    /// without this every transition would keep playing for someone who has
    /// explicitly turned motion off.
    func motion<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// Put once at a window's root. With Reduce Motion on, every change in
    /// the window lands without animation: explicit `withAnimation` blocks,
    /// implicit `.animation` modifiers and looping effects alike. Without it,
    /// only the few views using `motion(_:value:)` listened to the setting.
    func respectsReduceMotion() -> some View {
        modifier(ReduceMotionRoot())
    }
}

private struct ReduceMotionRoot: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { transaction in
            guard reduceMotion else { return }
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

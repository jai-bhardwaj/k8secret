import SwiftUI

/// Editing a secret as YAML — the same surface grammar as everything else:
/// the cluster's canvas behind it, our type scale, and the accent it shares
/// with the window it came from.
struct YAMLEditorView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.clusterAccent) private var accent

    @State private var editedYAML: String = ""
    @State private var hasEdits = false
    /// Bumped to hand the keyboard back to the text (after a dialog).
    @State private var focusToken = 0

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.selectedSecret?.name ?? "YAML")
                        .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                        .kerning(-0.2)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text("Applied as one write, on the version you opened")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.text3)
                        // The one place values are not masked, said plainly.
                        // They cannot be: this text is what gets written back,
                        // so a redacted line would overwrite a real secret with
                        // the word that hid it.
                        Label("values in full", systemImage: "eye")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.warn)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.soft(Theme.warn), in: Capsule())
                    }
                    .lineLimit(1)
                }

                Spacer(minLength: 12)

                if hasEdits {
                    StatusPill(text: "Modified", color: accent)
                }

                // Close asks before discarding edits (AppState). Its Escape
                // shortcut stands down while a confirmation is up, so Escape
                // answers that dialog rather than re-asking.
                Button("Close") { state.requestCloseYAMLEditor() }
                    .buttonStyle(Theme.SoftPill())
                    .focusEffectDisabled()
                    .modifier(CancelShortcutIf(enabled: state.confirmAction == nil))

                if hasEdits {
                    // The editor stays open through the confirmation and the
                    // write; it closes only once the Apply has landed.
                    Button("Apply") { state.requestApplyRawYAML(text: editedYAML) }
                        .buttonStyle(Theme.PrimaryPill())
                        .disabled(state.saving)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }

            // Editor
            if state.loadingYAML {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("Reading the manifest…")
                        .foregroundStyle(Theme.text3)
                        .font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // A native text view that recolours as you type. SwiftUI's
                // TextEditor on a String can't carry colour at all, so the
                // editor was plain white while the read-only tab was coloured.
                YAMLCodeEditor(text: $editedYAML, focusToken: focusToken)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .background(Theme.inset)
                    .onChange(of: editedYAML) { _, newValue in
                        hasEdits = newValue != state.rawYAML
                        guard !state.loadingYAML, !state.yamlResourcePath.isEmpty else { return }
                        state.yamlDraft = hasEdits
                            ? AppState.YAMLDraft(path: state.yamlResourcePath, text: newValue) : nil
                    }
            }
        }
        // Bounded, not fixed: a hard 720×540 overflowed a window at the app's
        // own minimum size, clipping the editor's own Close button.
        .frame(maxWidth: 720, maxHeight: 540)
        .padding(24)
        .popGlass(radius: 20)
        .shadow(color: .black.opacity(0.4), radius: 40, y: 20)
        // The editor fetches its own manifest and follows it in. It used to
        // copy `rawYAML` once, on appear — which happens before the fetch it
        // was waiting on returns, so the editor opened empty and stayed empty.
        .task {
            var path: String?
            if let secret = state.selectedSecret {
                let apiPath = AppState.apiPath(for: .secrets,
                                               namespace: secret.namespace,
                                               name: secret.name)
                path = apiPath
                await state.loadRawYAML(apiPath: apiPath)
            }
            // Unsaved edits for this resource come back as they were left.
            // They keep the resourceVersion they were written against, so an
            // Apply after someone else's change still meets a conflict.
            if let draft = state.yamlDraft, draft.path == path {
                editedYAML = draft.text
            } else {
                state.yamlDraft = nil
                editedYAML = state.rawYAML
            }
            hasEdits = editedYAML != state.rawYAML
        }
        // A confirmation answered with "Cancel" (keep editing, or a declined
        // Apply) hands the keyboard back to the text.
        .onChange(of: state.confirmAction == nil) { _, dismissed in
            if dismissed && state.showYAMLEditor { focusToken += 1 }
        }
        .onChange(of: state.rawYAML) { _, loaded in
            guard !hasEdits else { hasEdits = editedYAML != loaded; return }
            editedYAML = loaded
        }
    }
}

private struct CancelShortcutIf: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.keyboardShortcut(.cancelAction) } else { content }
    }
}


// MARK: - Highlighting text view

/// The YAML editor's text view: plain-text editing (undo, selection, find)
/// with the same colours as the read-only YAML tab, reapplied in place after
/// every edit. Only colours change, never the text, so the cursor, selection
/// and undo history stay where they were.
struct YAMLCodeEditor: NSViewRepresentable {
    @Binding var text: String
    var focusToken: Int

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.drawsBackground = false
        view.font = YAMLColors.font
        view.textColor = YAMLColors.plain
        view.insertionPointColor = YAMLColors.key
        view.textContainerInset = NSSize(width: 8, height: 8)
        // YAML is code: no smart quotes, dashes or replacements, which
        // silently turned "value" into a different string.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        view.string = text
        YAMLColors.apply(to: view)
        context.coordinator.lastFocusToken = focusToken
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        // Text set from outside (the manifest loading, a draft restored).
        if view.string != text {
            view.string = text
            YAMLColors.apply(to: view)
        }
        if focusToken != context.coordinator.lastFocusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: YAMLCodeEditor
        var lastFocusToken = 0
        init(_ parent: YAMLCodeEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            YAMLColors.apply(to: view)
            parent.text = view.string
        }
    }
}

/// The YAML tab's colours as AppKit attributes, applied by range.
enum YAMLColors {
    static let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    static var plain: NSColor { NSColor(Theme.text2) }
    static var key: NSColor { NSColor(Theme.accent) }
    static var quoted: NSColor { NSColor(Theme.warn) }
    static var comment: NSColor { NSColor(Theme.text3) }

    /// Colour ranges for one document, by the same rules as `YAMLHighlighter`:
    /// `#` comment lines, `key:` up to the first colon, quoted values.
    static func ranges(in text: String) -> [(NSRange, NSColor)] {
        let ns = text as NSString
        var out: [(NSRange, NSColor)] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            let content = ns.substring(with: line)
            if content.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                out.append((line, comment)); return
            }
            let colon = (content as NSString).range(of: ":")
            guard colon.location != NSNotFound else { return }
            out.append((NSRange(location: line.location, length: colon.location + 1), key))
            let rest = NSRange(location: line.location + colon.location + 1,
                               length: line.length - colon.location - 1)
            if ns.substring(with: rest).contains("\"") { out.append((rest, quoted)) }
        }
        return out
    }

    static func apply(to view: NSTextView) {
        guard let storage = view.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttribute(.font, value: font, range: all)
        storage.addAttribute(.foregroundColor, value: plain, range: all)
        for (range, color) in ranges(in: storage.string) {
            storage.addAttribute(.foregroundColor, value: color, range: range)
        }
        storage.endEditing()
        // New typing picks up the plain colour, not the last run's.
        view.typingAttributes = [.font: font, .foregroundColor: plain]
    }
}

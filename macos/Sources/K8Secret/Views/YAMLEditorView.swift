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
    @FocusState private var editorFocused: Bool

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
                TextEditor(text: $editedYAML)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.inset)
                    .focused($editorFocused)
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
            if dismissed && state.showYAMLEditor { editorFocused = true }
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

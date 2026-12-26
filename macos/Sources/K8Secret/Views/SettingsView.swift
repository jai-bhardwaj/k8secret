import SwiftUI
import AppKit

/// App settings — deliberately small. Cluster color is a safety feature
/// dressed as personalization: the tint marks *which cluster this window is*
/// (context dot + status bar edge), so amber-for-staging and rose-for-prod
/// become glanceable habits. Appearance follows macOS unless chosen.
struct SettingsView: View {
    @Environment(AppState.self) private var state
    @AppStorage("appearanceOverride") private var appearanceOverride = "system"
    @State private var showFeedback = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.text)

            // Cluster color — paints the whole canvas.
            VStack(alignment: .leading, spacing: 6) {
                Text("Cluster color — \(state.context)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Paints this whole window's canvas — rose for prod means prod is unmistakable from across the room. Saved per context.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    ForEach(Theme.ClusterTint.allCases) { tint in
                        Button {
                            withAnimation(Theme.easeOut) { state.setClusterTint(tint) }
                        } label: {
                            Circle()
                                .fill(tint.color)
                                .frame(width: 26, height: 26)
                                .overlay {
                                    if state.clusterTint == tint {
                                        Circle().strokeBorder(.white, lineWidth: 2.5)
                                            .shadow(color: .black.opacity(0.3), radius: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .tip(tint.label)
                        .accessibilityLabel("\(tint.label)\(state.clusterTint == tint ? ", selected" : "")")
                    }
                }
                .padding(.top, 4)
            }

            Divider().overlay(Theme.line)

            // Appearance
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Appearance")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("Follows macOS unless you choose.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.text2)
                }
                Spacer()
                Theme.SegmentedPills(
                    options: [("light", "Light"), ("system", "System"), ("dark", "Dark")],
                    selection: $appearanceOverride)
                    .frame(width: 220)
                    .onChange(of: appearanceOverride) { _, newValue in
                        Self.apply(appearanceOverride: newValue)
                    }
            }

            Divider().overlay(Theme.line)

            // Feedback
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Feedback")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("Opens a prefilled GitHub issue — bugs, ideas, anything.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.text2)
                }
                Spacer()
                Button("Send feedback…") { showFeedback = true }
                    .buttonStyle(Theme.SoftPill())
            }

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Guide")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("Five stops over the real window — the rail, scope, search, secrets and clusters.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Show me around") {
                    state.settingsOpen = false
                    state.tourStep = 0
                }
                .buttonStyle(Theme.SoftPill())
            }

            Divider().overlay(Theme.line)

            HStack {
                Text(AppConstants.kitLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("See what you get") {
                    if let url = URL(string: AppConstants.kitURL) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(Theme.SoftPill())
            }

            HStack {
                Spacer()
                Button("Done") { state.settingsOpen = false }
                    .buttonStyle(Theme.PrimaryPill())
                    .keyboardShortcut(.defaultAction)
                    // Esc closes Settings too, like every other panel.
                    .background {
                        Button("") { state.settingsOpen = false }
                            .keyboardShortcut(.cancelAction)
                            .opacity(0)
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
            }
        }
        .padding(26)
        .frame(maxWidth: 460)
        .fixedSize(horizontal: false, vertical: true)
        .popGlass(radius: 22)
        .sheet(isPresented: $showFeedback) { FeedbackSheet().tooltipHost() }
    }

    /// Applied at launch too, from K8SecretApp.
    ///
    /// `NSApplication.shared`, never the `NSApp` global: this runs inside
    /// `App.init()`, before AppKit has populated `NSApp`, and the global is an
    /// implicitly-unwrapped optional — using it there crashed the app on
    /// launch before the first frame.
    static func apply(appearanceOverride: String) {
        let app = NSApplication.shared
        switch appearanceOverride {
        case "light": app.appearance = NSAppearance(named: .aqua)
        case "dark": app.appearance = NSAppearance(named: .darkAqua)
        default: app.appearance = nil
        }
    }
}

/// Feedback goes to GitHub issues — no backend, no account of ours, and the
/// diagnostics disclosure is explicit about what is included and, for a
/// secrets manager more importantly, what never is.
struct FeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var state
    @State private var message = ""
    @State private var includeDiagnostics = true

    private var diagnostics: String {
        """
        ---
        \(AppConstants.appName) \(AppConstants.version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        contexts: \(state.availableContexts.count) · k8s: \(state.k8sVersion.isEmpty ? "n/a" : state.k8sVersion)
        """
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Send feedback").font(.system(size: 13, weight: .semibold))
            Text("What's broken, confusing, or missing? This opens a GitHub issue with your text prefilled.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.text2)

            TextEditor(text: $message)
                .font(.system(size: 12.5))
                .frame(minHeight: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))

            Toggle(isOn: $includeDiagnostics) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include diagnostics")
                    Text("App version, macOS version, context count. Never secret values, kubeconfig contents, or cluster names.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.text2)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Open GitHub issue") { send() }
                    .buttonStyle(Theme.PrimaryPill())
                    .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 460)
        .background(Theme.CanvasBackground(tint: state.clusterTint, hero: false))
    }

    /// A title for the issue, taken from what the user actually wrote.
    ///
    /// GitHub will not create an issue without a title, so leaving it blank
    /// handed every reporter an extra thing to invent at the moment they were
    /// already annoyed. What people did instead was type their whole report
    /// into the title and leave the body — with the diagnostics in it — empty,
    /// which is exactly how this bug was reported.
    ///
    /// The first sentence or line is the title; the full text still goes in the
    /// body, so nothing is lost to the summarising.
    static func title(from message: String) -> String {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "Feedback" }

        // First line, then first sentence within it — people write both ways.
        var candidate = text.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? text
        candidate = candidate.trimmingCharacters(in: .whitespaces)
        if let stop = candidate.firstIndex(where: { $0 == "." || $0 == "!" || $0 == "?" }) {
            let sentence = candidate[candidate.startIndex..<stop]
                .trimmingCharacters(in: .whitespaces)
            // A trailing "." on a short phrase is a sentence; "e.g." is not.
            if sentence.count >= 15 { candidate = sentence }
        }

        let limit = 72
        guard candidate.count > limit else { return candidate }
        // Cut on a word boundary rather than mid-word.
        let clipped = String(candidate.prefix(limit))
        if let space = clipped.lastIndex(of: " "), clipped.distance(from: clipped.startIndex, to: space) > 30 {
            return String(clipped[clipped.startIndex..<space]) + "…"
        }
        return clipped + "…"
    }

    private func send() {
        var body = message
        if includeDiagnostics { body += "\n\n" + diagnostics }
        var components = URLComponents(string: AppConstants.projectURL + "/issues/new")!
        components.queryItems = [
            URLQueryItem(name: "title", value: Self.title(from: message)),
            URLQueryItem(name: "body", value: body),
        ]
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
        dismiss()
    }
}

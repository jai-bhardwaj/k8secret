import SwiftUI

struct DisconnectedView: View {
    @Environment(AppState.self) private var state
    @Environment(\.clusterAccent) private var accent
    let message: String

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            // Nothing failed when the login file simply has other clusters in it.
            Image(systemName: state.missingContext == nil ? "exclamationmark.triangle" : "server.rack")
                .font(.system(size: 34))
                .foregroundStyle(Theme.text3)

            Text(state.missingContext == nil ? "Can't reach the cluster" : "Choose a cluster")
                .font(.system(size: 16, weight: .bold))

            // The raw error in the prototype's errbox: mono, red hairline —
            // the actual message is the debugging clue, so it gets the frame.
            if let missing = state.missingContext {
                Text("The cluster \"\(missing)\" is not in the login file in use now. \(AppConstants.appName) does not go to another one by itself.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 400)
            } else {
                Text(message)
                    .font(.system(size: 12, design: .monospaced))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 440)
                    .background(Theme.soft(Theme.bad), in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.bad, lineWidth: 1))
                    .textSelection(.enabled)
            }

            // Context picker — lets the user choose which cluster to connect to
            if !state.availableContexts.isEmpty {
                VStack(spacing: 10) {
                    Text("Pick a cluster to connect")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.text2)

                    VStack(spacing: 4) {
                        ForEach(state.availableContexts, id: \.self) { ctx in
                            Button {
                                Task {
                                    // Another cluster is a switch: nothing of the old one may stay.
                                    if ctx == state.context { await state.connect(toContext: ctx) }
                                    else { await state.switchContext(ctx) }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "server.rack")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.text2)
                                        .frame(width: 20)

                                    Text(verbatim: ResourceNameText.wrappable(ctx))
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .resourceName(ctx)

                                    Spacer()

                                    Image(systemName: "arrow.right.circle")
                                        .font(.system(size: 14))
                                        .foregroundStyle(Theme.text3)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .frame(maxWidth: 380)
                }
                .padding()
                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
            }

            if state.missingContext == nil {
                VStack(alignment: .leading, spacing: 8) {
                    hintRow(icon: "terminal", text: "kubectl config use-context <name>")
                    hintRow(icon: "doc.text", text: "Check \(Self.loginFile) exists")
                    hintRow(icon: "network", text: "Ensure the cluster is reachable")
                }
                .padding()
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }

            Button {
                Task { await state.connect() }
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(Theme.PrimaryPill())
            .keyboardShortcut(.defaultAction)   // Return retries
            .controlSize(.large)
            .tint(accent)

            Spacer()
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The file the app reads: KUBECONFIG when it is set, as in KubeConfig.
    private static var loginFile: String {
        let set = ProcessInfo.processInfo.environment["KUBECONFIG"] ?? ""
        return set.isEmpty ? "~/.kube/config" : (set as NSString).abbreviatingWithTildeInPath
    }

    private func hintRow(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(Theme.text2)
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.text2)
                .textSelection(.enabled)
        }
    }
}

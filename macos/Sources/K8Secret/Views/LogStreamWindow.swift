import SwiftUI

struct LogStreamWindow: View {
    @Environment(\.colorScheme) private var scheme
    let logID: LogStreamID

    /// Its own window, so nothing hands it the cluster accent — it reads the
    /// tint saved for the context whose logs it is streaming.
    private var accent: Color {
        let raw = UserDefaults.standard.string(forKey: "clusterTint.\(logID.context)") ?? ""
        return (Theme.ClusterTint(rawValue: raw) ?? .default).accent(scheme)
    }
    @State private var state: LogStreamState

    init(logID: LogStreamID) {
        self.logID = logID
        self._state = State(initialValue: LogStreamState(id: logID))
    }

    /// The saved tint of the cluster this stream belongs to, so this window
    /// wears the same canvas as its parent — no per-theme code.
    private var contextTint: Theme.ClusterTint {
        let raw = UserDefaults.standard.string(forKey: "clusterTint.\(logID.context)") ?? ""
        return Theme.ClusterTint(rawValue: raw) ?? .default
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            logContent
            Divider()
            statusBar
        }
        .background(Theme.CanvasBackground(tint: contextTint, hero: false))
        .overlay {
            if let toast = copyToast {
                VStack {
                    Text(toast)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        // LiveMaterial, not a stock one: a stock material greys
                        // out whenever this window isn't frontmost.
                        .background(LiveMaterial(material: .popover)
                            .clipShape(RoundedRectangle(cornerRadius: 6)))
                        .transition(.opacity)
                    Spacer()
                }
                .padding(.top, 50)
                .onAppear {
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation { copyToast = nil }
                    }
                }
            }
        }
        .frame(minWidth: 700, minHeight: 400)
        .navigationTitle("\(logID.pod) — \(logID.container)")
        .task {
            await state.start()
        }
        .onDisappear {
            state.stop()
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            // Search
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text3)
                TextField("Search logs...", text: Binding(
                    get: { state.search },
                    set: { state.search = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 11, design: .monospaced))
                .focused($searchFocused)
                // Esc clears; ⌘F jumps here — same as the lists' filters.
                .onExitCommand { state.search = "" }
                .background {
                    Button("Search") { searchFocused = true }
                        .keyboardShortcut("f", modifiers: .command)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }

                if !state.search.isEmpty {
                    Button {
                        state.search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.text3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            .frame(maxWidth: 300)

            // Level filter pills
            levelFilters

            Spacer()

            // Wrap toggle
            Button {
                state.wrapLines.toggle()
            } label: {
                Image(systemName: "text.word.spacing")
                    .font(.system(size: 12))
                    .foregroundStyle(state.wrapLines ? Theme.text : Theme.text3)
            }
            .buttonStyle(.plain)
            .help(state.wrapLines ? "Disable line wrap" : "Enable line wrap")
            .accessibilityLabel(state.wrapLines ? "Disable line wrap" : "Enable line wrap")

            // Jump to bottom
            // Shown once you scroll up, which pauses following; it scrolls
            // back down and resumes following new lines.
            if !followTail {
                Button {
                    jumpToken += 1
                } label: {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 12))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
                .help("Jump to bottom and follow new lines")
                .accessibilityLabel("Jump to bottom and follow new lines")
            }

            Divider().frame(height: 16)

            // Copy filtered logs
            Button {
                let text = state.filteredLines.map { line in
                    let ts = line.timestamp.map { "\($0) " } ?? ""
                    return "\(ts)\(line.text)"
                }.joined(separator: "\n")
                SecretPasteboard.copyPlain(text)
                copyToast = "Copied \(state.filteredLines.count) lines"
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .help("Copy all visible logs")
            .accessibilityLabel("Copy all visible logs")

            // Clear
            Button {
                state.clear()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .help("Clear logs")
            .accessibilityLabel("Clear logs")

            // Stream toggle
            Button {
                if state.isStreaming {
                    state.stop()
                } else {
                    Task { await state.start() }
                }
            } label: {
                Image(systemName: state.isStreaming ? "pause.fill" : "play.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(state.isStreaming ? Theme.warn : Theme.ok)
            }
            .buttonStyle(.plain)
            .help(state.isStreaming ? "Pause stream" : "Resume stream")
            .accessibilityLabel(state.isStreaming ? "Pause stream" : "Resume stream")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.inset)
    }

    // MARK: - Level filters

    private var levelFilters: some View {
        HStack(spacing: 4) {
            ForEach(LogStreamState.LogLevel.allCases.filter { $0 != .other }) { level in
                let count = state.levelCounts[level] ?? 0
                let isActive = state.levelFilter == level

                Button {
                    state.levelFilter = isActive ? nil : level
                } label: {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(level.color)
                            .frame(width: 6, height: 6)
                        Text(level.rawValue)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        if count > 0 {
                            Text(verbatim: "\(count)")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(level.color)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        isActive ? level.color.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(isActive ? level.color.opacity(0.3) : Color.clear, lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .foregroundStyle(isActive ? Theme.text : Theme.text2)
            }
        }
    }

    // MARK: - Log content

    @State private var copyToast: String?
    @FocusState private var searchFocused: Bool

    /// True while the view sticks to the newest line. Scrolling up turns it
    /// off; scrolling back to the end or Jump to bottom turns it on again.
    @State private var followTail = true
    @State private var jumpToken = 0

    private var logContent: some View {
        SelectableLogView(
            lines: state.filteredLines,
            search: state.search,
            wrapLines: state.wrapLines,
            follow: $followTail,
            jumpToken: jumpToken
        )
        .background(Color.black.opacity(0.3))
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            // Stream status
            HStack(spacing: 5) {
                Circle()
                    .fill(state.isStreaming ? Theme.ok : Theme.bad)
                    .frame(width: 6, height: 6)
                Text(state.isStreaming ? "Streaming" : "Paused")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            }

            Rectangle().fill(.quaternary).frame(width: 1, height: 12)

            // Line count
            Text(verbatim: "\(state.filteredLines.count) lines")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.text2)

            if state.filteredLines.count != state.lines.count {
                Text(verbatim: "(\(state.lines.count) total)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }

            // The buffer is capped, so say when history has scrolled out of it
            // rather than presenting a truncated view as if it were complete.
            if state.droppedLines > 0 {
                Text("· \(state.droppedLines) earlier lines dropped")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.text3)
                    .help("The log buffer holds the most recent lines only. Older output is no longer in memory.")
                    .accessibilityLabel("\(state.droppedLines) earlier lines dropped from the buffer")
            }

            Spacer()

            // Error
            if let err = state.error {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.bad)
                    Text(err)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.bad)
                        .lineLimit(1)
                }
            }

            // Pod info
            Text("\(logID.namespace)/\(logID.pod)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.text3)

            Text(logID.container)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text2)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Theme.inset)
    }
}

// MARK: - Native selectable log view backed by NSTextView

struct SelectableLogView: NSViewRepresentable {
    let lines: [LogStreamState.LogLine]
    let search: String
    let wrapLines: Bool
    @Binding var follow: Bool
    let jumpToken: Int

    func makeNSView(context: Context) -> NSScrollView {
        // AppKit's own factory sets the text view up to grow with its text
        // (vertically resizable, width-tracking, unbounded max size). A bare
        // NSTextView() kept its first frame, so the scroll range stayed a few
        // lines tall and "scroll to end" landed near the top.
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = true
        textView.usesFontPanel = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 4)

        if wrapLines {
            textView.textContainer?.widthTracksTextView = true
            textView.isHorizontallyResizable = false
        } else {
            textView.textContainer?.widthTracksTextView = false
            textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            textView.isHorizontallyResizable = true
            textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = !wrapLines
        scrollView.drawsBackground = false

        context.coordinator.textView = textView
        context.coordinator.observe(scrollView) { atEnd in
            if follow != atEnd { follow = atEnd }
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }

        // Update wrap mode
        if wrapLines {
            textView.textContainer?.widthTracksTextView = true
            textView.isHorizontallyResizable = false
            scrollView.hasHorizontalScroller = false
        } else {
            textView.textContainer?.widthTracksTextView = false
            textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            textView.isHorizontallyResizable = true
            textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            scrollView.hasHorizontalScroller = true
        }

        // Only rebuild text if lines changed
        let newCount = lines.count
        if newCount != context.coordinator.lastLineCount || search != context.coordinator.lastSearch {
            let attributed = buildAttributedString()
            textView.textStorage?.setAttributedString(attributed)
            context.coordinator.lastLineCount = newCount
            context.coordinator.lastSearch = search

            if follow { context.coordinator.scrollToEnd() }
        }

        if jumpToken != context.coordinator.lastJumpToken {
            context.coordinator.lastJumpToken = jumpToken
            context.coordinator.scrollToEnd()
            if !follow { DispatchQueue.main.async { follow = true } }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var textView: NSTextView?
        var lastLineCount = 0
        var lastSearch = ""
        var lastJumpToken = 0
        private weak var scrollView: NSScrollView?
        private var onUserScroll: ((Bool) -> Void)?
        private var scrollingProgrammatically = false
        private var token: NSObjectProtocol?

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }

        /// Watches the clip view so a scroll by the user decides whether the
        /// view keeps following: away from the end pauses, back to it resumes.
        func observe(_ scrollView: NSScrollView, onUserScroll: @escaping (Bool) -> Void) {
            self.scrollView = scrollView
            self.onUserScroll = onUserScroll
            // Live-scroll notifications come only from the user (trackpad,
            // wheel, scroller), never from new text arriving or from our own
            // scroll to the end, so appending lines can't pause following.
            token = NotificationCenter.default.addObserver(
                forName: NSScrollView.didLiveScrollNotification, object: scrollView, queue: nil
            ) { [weak self] _ in
                guard let self, !self.scrollingProgrammatically else { return }
                let atEnd = self.isAtEnd
                DispatchQueue.main.async { self.onUserScroll?(atEnd) }
            }
        }

        var isAtEnd: Bool {
            guard let scrollView, let doc = scrollView.documentView else { return true }
            let visible = scrollView.contentView.bounds
            return visible.maxY >= doc.frame.height - 24
        }

        func scrollToEnd() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView else { return }
                self.scrollingProgrammatically = true
                if let container = textView.textContainer {
                    textView.layoutManager?.ensureLayout(for: container)
                }
                let end = (textView.string as NSString).length
                textView.scrollRangeToVisible(NSRange(location: end, length: 0))
                self.scrollingProgrammatically = false
            }
        }
    }

    private func buildAttributedString() -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        let monoFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        let lineNumFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        let tsFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)

        let defaultAttrs: [NSAttributedString.Key: Any] = [
            .font: monoFont,
            .foregroundColor: NSColor.textColor
        ]
        let lineNumAttrs: [NSAttributedString.Key: Any] = [
            .font: lineNumFont,
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let tsAttrs: [NSAttributedString.Key: Any] = [
            .font: tsFont,
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let errorAttrs: [NSAttributedString.Key: Any] = [
            .font: monoFont,
            .foregroundColor: NSColor.systemRed
        ]
        let warnAttrs: [NSAttributedString.Key: Any] = [
            .font: monoFont,
            .foregroundColor: NSColor.systemOrange
        ]
        let highlightAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.systemYellow,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]

        let podFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)

        for (i, line) in lines.enumerated() {
            let lineNum = NSAttributedString(string: String(format: "%4d  ", line.id), attributes: lineNumAttrs)
            result.append(lineNum)

            // Pod name prefix for multi-pod streams
            if let podName = line.podName {
                let shortName = shortenPodName(podName)
                let podAttrs: [NSAttributedString.Key: Any] = [
                    .font: podFont,
                    .foregroundColor: line.podColor ?? NSColor.secondaryLabelColor
                ]
                result.append(NSAttributedString(string: "[\(shortName)]  ", attributes: podAttrs))
            }

            if let ts = line.timestamp {
                let formatted = formatTimestamp(ts)
                result.append(NSAttributedString(string: "\(formatted)  ", attributes: tsAttrs))
            }

            let textAttrs: [NSAttributedString.Key: Any]
            switch line.level {
            case .error: textAttrs = errorAttrs
            case .warn: textAttrs = warnAttrs
            default: textAttrs = defaultAttrs
            }

            if !search.isEmpty {
                appendHighlighted(to: result, text: line.text, search: search, baseAttrs: textAttrs, highlightAttrs: highlightAttrs)
            } else {
                result.append(NSAttributedString(string: line.text, attributes: textAttrs))
            }

            if i < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: defaultAttrs))
            }
        }

        return result
    }

    private func appendHighlighted(to result: NSMutableAttributedString, text: String, search: String, baseAttrs: [NSAttributedString.Key: Any], highlightAttrs: [NSAttributedString.Key: Any]) {
        var remaining = text[text.startIndex...]

        while let range = remaining.range(of: search, options: .caseInsensitive) {
            if range.lowerBound > remaining.startIndex {
                result.append(NSAttributedString(string: String(remaining[remaining.startIndex..<range.lowerBound]), attributes: baseAttrs))
            }
            result.append(NSAttributedString(string: String(remaining[range]), attributes: highlightAttrs))
            remaining = remaining[range.upperBound...]
        }

        if !remaining.isEmpty {
            result.append(NSAttributedString(string: String(remaining), attributes: baseAttrs))
        }
    }

    private func formatTimestamp(_ ts: String) -> String {
        guard ts.count >= 19,
              let tIdx = ts.firstIndex(of: "T") else { return ts }
        let timeStart = ts.index(after: tIdx)
        let timeEnd = ts.index(timeStart, offsetBy: 8, limitedBy: ts.endIndex) ?? ts.endIndex
        return String(ts[timeStart..<timeEnd])
    }

    /// Shorten pod name to just the unique suffix (e.g., "app-6f7b8c9d-x4k2p" → "x4k2p")
    private func shortenPodName(_ name: String) -> String {
        let parts = name.split(separator: "-")
        if parts.count >= 3 {
            return String(parts.suffix(1).joined())
        }
        return String(name.suffix(8))
    }
}


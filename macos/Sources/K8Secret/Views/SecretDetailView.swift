import SwiftUI

struct SecretDetailView: View {
    @Environment(AppState.self) private var state
    @State private var tab = DetailTab.overview

    private var stagedNote: String? {
        let staged = state.modifications.count + state.additions.count + state.deletions.count
        guard staged > 0 else { return nil }
        return "includes \(staged) staged \(staged == 1 ? "change" : "changes") not yet saved to the cluster"
    }

    var body: some View {
        @Bindable var state = state

        Group {
            if state.selectedSecret == nil {
                // Only prompt for a selection when one is possible. With an empty
                // list this sat beside "No Secrets" telling the user to choose
                // from nothing — two placeholders contradicting each other.
                if !state.secrets.isEmpty {
                    ContentUnavailableView {
                        Label("Select a Secret", systemImage: "key")
                    } description: {
                        Text("Choose a secret to view and edit its data.")
                    }
                } else {
                    Color.clear
                }
            } else if state.loadingData || (!state.secretIsLoaded && state.secretLoadError == nil) {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading secret data...")
                        .foregroundStyle(Theme.text2)
                        .font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = state.secretLoadError {
                ContentUnavailableView {
                    Label("Could not load", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("\(state.selectedSecret?.name ?? "This secret") was not read. \(error)")
                } actions: {
                    Button("Try Again") {
                        Task { await state.unlockSecrets() }
                    }
                    .buttonStyle(Theme.PrimaryPill())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.isLocked {
                lockedView
            } else {
                detailContent
            }
        }
        // Any interaction with the window counts as activity and pushes the
        // auto-lock back out.
        .onHover { _ in state.noteUserActivity() }
        .sheet(item: $state.editingKey) { kv in
            EditSheet(
                key: kv.key,
                initialValue: currentValue(for: kv.key),
                isNew: false
            ) { value in
                state.stageEdit(key: kv.key, value: value)
            }
                .tooltipHost()
        }
        .sheet(isPresented: $state.isAddingKey) {
            AddKeySheet { key, value in
                state.stageAdd(key: key, value: value)
            }
                .tooltipHost()
        }
    }

    private var lockedView: some View {
        ContentUnavailableView {
            Label("Values hidden", systemImage: "lock.fill")
        } description: {
            Text("\(state.selectedSecret?.name ?? "This secret") was cleared from memory after \(Int(AppState.autoLockInterval / 60)) minutes of inactivity.")
        } actions: {
            Button("Show values") {
                Task { await state.unlockSecrets() }
            }
            .buttonStyle(Theme.PrimaryPill())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func currentValue(for key: String) -> String {
        if let mod = state.modifications[key] { return mod }
        if let add = state.additions[key] { return add }
        return state.secretData.first(where: { $0.key == key })?.value ?? ""
    }

    enum DetailTab: String, CaseIterable { case overview = "Overview", yaml = "YAML" }

    private var detailContent: some View {
        @Bindable var state = state

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                DetailBreadcrumb(type: "secrets", namespace: state.selectedSecret?.namespace)
                Text(state.selectedSecret?.name ?? "")
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                .kerning(-0.25)
                    .foregroundStyle(Theme.text)
                    .fullName()
                // The prototype's meta line: keys · type · age · rv.
                Text(metaLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)

            UnderlineTabBar(tabs: DetailTab.allCases.map { ($0, $0.rawValue) }, selection: $tab)
                .padding(.bottom, 2)

            if tab == .yaml, let secret = state.selectedSecret {
                ResourceYAMLView(type: .secrets, namespace: secret.namespace, name: secret.name,
                                 onEdit: { state.showYAMLEditor = true })
            } else {
            // Change summary bar
            if state.hasChanges {
                changeSummaryBar
            }

            // KV search bar — always visible; at narrow widths the actions
            // drop to their own row instead of crushing the field.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    kvSearchField
                    kvActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { kvSearchField }
                    HStack(spacing: 8) { kvActions }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.inset)
            .overlay(alignment: .bottom) { Divider().overlay(Theme.line) }

            // KV list
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(state.displayedKVs) { kv in
                        KVRow(kv: kv)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .overlay {
                if state.secretData.isEmpty && state.additions.isEmpty {
                    ContentUnavailableView {
                        Label("Empty Secret", systemImage: "tray")
                    } description: {
                        Text("This secret has no data. Add a key to get started.")
                    }
                } else if !state.kvSearch.isEmpty && state.displayedKVs.isEmpty {
                    ContentUnavailableView.search(text: state.kvSearch)
                }
            }
            }
        }
        .navigationTitle(state.selectedSecret?.name ?? "")
        .sheet(isPresented: $state.secretExportOpen) {
            EnvExportSheet(
                title: state.selectedSecret?.name ?? "secret",
                pairs: state.secretExportPairs,
                stagedNote: stagedNote,
                leftOut: state.secretExportLeftOut
            )
                .tooltipHost()
        }
        .sheet(isPresented: $state.showBulkImport) {
            BulkImportSheet()
                .tooltipHost()
        }
    }

    @ViewBuilder
    private var kvSearchField: some View {
        @Bindable var state = state
        Image(systemName: "magnifyingglass")
            .foregroundStyle(Theme.text2)
        TextField("Search keys & values...", text: $state.kvSearch)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: .monospaced))
            .onExitCommand { state.kvSearch = "" }   // Esc clears, as in list filters
        if !state.kvSearch.isEmpty {
            Button {
                state.kvSearch = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Theme.text2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")

            Text(verbatim: "\(state.displayedKVs.count) result\(state.displayedKVs.count == 1 ? "" : "s")")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.text2)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var kvActions: some View {
        // Whole-secret actions, in the pane they act on — the titlebar
        // belongs to scope and search alone. Add Key lives here rather than
        // floating over the last row, where it hid that row's actions.
        Button { state.isAddingKey = true } label: {
            Label("Add Key", systemImage: "plus")
        }
        .buttonStyle(Theme.SoftPill())
        .keyboardShortcut("n", modifiers: [.command, .option])
        .tip("Add a key (⌥⌘N)")
        Button { state.showBulkImport = true } label: {
            Label("Import", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(Theme.SoftPill())
        .tip("Paste keys from a .env or JSON file to stage them")
        Button { state.secretExportOpen = true } label: {
            Label("Export .env", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(Theme.SoftPill())
        .disabled(state.secretData.isEmpty && state.additions.isEmpty)
        .tip("Export every key as a .env file")
    }

    private var metaLine: String {
        var bits: [String] = []
        bits.append("\(state.secretData.count) key\(state.secretData.count == 1 ? "" : "s")")
        if let sec = state.selectedSecret {
            bits.append(sec.type)
            bits.append("created \(sec.age) ago")
        }
        if let rv = state.secretResourceVersion {
            bits.append("rv \(rv)")
        }
        return bits.joined(separator: " · ")
    }

    private var changeSummaryBar: some View {
        ViewThatFits(in: .horizontal) {
            changeBarRow(stacked: false)
            changeBarRow(stacked: true)
        }
    }

    @ViewBuilder
    private func changeBarRow(stacked: Bool) -> some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) { changeStatus }
                    HStack(spacing: 10) {
                        Spacer()
                        changeActions
                    }
                }
            } else {
                HStack(spacing: 16) {
                    changeStatus
                    Spacer()
                    changeActions
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Theme.warn.opacity(0.06))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ViewBuilder
    private var changeStatus: some View {
        Image(systemName: "pencil.circle.fill")
            .foregroundStyle(Theme.warn)

        Text(verbatim: "\(state.changeCount) unsaved change\(state.changeCount == 1 ? "" : "s")")
            .font(.system(size: 12, weight: .medium, design: .default))
            .lineLimit(1)

        if !state.modifications.isEmpty {
            badge("~\(state.modifications.count)", color: Theme.warn)
        }
        if !state.additions.isEmpty {
            badge("+\(state.additions.count)", color: Theme.ok)
        }
        if !state.deletions.isEmpty {
            badge("-\(state.deletions.count)", color: Theme.bad)
        }
    }

    @ViewBuilder
    private var changeActions: some View {
        Button("Discard…") {
            state.requestDiscardChanges()
        }
        .buttonStyle(Theme.SoftPill())

        Button {
            state.requestSaveChanges()
        } label: {
            if state.saving {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.small)
                    Text("Applying…")
                }
            } else {
                Text("Apply…")
            }
        }
        .buttonStyle(Theme.PrimaryPill())
        .controlSize(.small)
        .disabled(state.saving)
        .motion(Motion.stateChange, value: state.saving)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - KV Row

struct KVRow: View {
    @Environment(AppState.self) private var state
    let kv: DisplayKV

    @State private var isHovered = false

    @State private var showCopied = false

    /// Values start hidden. Reveal is per-row and resets whenever the row is
    /// rebuilt (different secret, namespace or context).
    @State private var isRevealed = false

    /// A revealed value hides itself again after this long, so a value left
    /// open doesn't stay on screen for the next screen share.
    static let revealDuration: Duration = .seconds(30)

    /// Fixed-width mask so the dots don't leak the length of the secret.
    /// Start and end visible, a *fixed* six dots between — enough to recognise
    /// which credential this is ("sk_l…dK2m") without revealing it, and the
    /// constant dot count still doesn't leak the value's length. Short values
    /// stay fully masked: showing 8 of 10 characters wouldn't be masking.
    static func mask(_ value: String) -> String {
        if value.isEmpty { return "(empty)" }
        guard value.count >= 12 else { return String(repeating: "•", count: 12) }
        return value.prefix(4) + "••••••" + value.suffix(4)
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                statusIcon

                // Keys follow the name rule: two lines, then a middle cut,
                // the full key in the tooltip.
                Text(verbatim: ResourceNameText.wrappable(kv.key))
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(keyColor)
                    .resourceName(kv.key)
            }
            .frame(width: 190, alignment: .leading)

            value

            HStack(spacing: 4) {
                // Nothing to reveal, copy or edit in a binary value: what is
                // held here is a description of it.
                if !kv.isBinary {
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                }
                .buttonStyle(IconButtonStyle())
                .tip(isRevealed ? "Hide value" : "Reveal value (hides again after 30 s)")
                .accessibilityLabel(isRevealed ? "Hide value for \(kv.key)" : "Reveal value for \(kv.key)")

                Button {
                    SecretPasteboard.copySecret(kv.value)
                    showCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { showCopied = false }
                } label: {
                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(showCopied ? Theme.ok : Theme.text3)
                }
                .buttonStyle(IconButtonStyle())
                .tip("Copy value (hidden from clipboard history, cleared after \(Int(SecretPasteboard.clearAfter))s)")
                .accessibilityLabel("Copy value for \(kv.key)")
                .disabled(kv.status == .deleted)
                }

                actions
            }
            .opacity(isHovered ? 1 : 0.55)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .onHover { isHovered = $0 }
        .motion(Motion.stateChange, value: isHovered)
    }

    /// Masked until explicitly revealed, so screen shares, screenshots and
    /// shoulder-surfing don't leak every secret in the namespace just because
    /// someone opened the app.
    private var value: some View {
        HStack(spacing: 0) {
                if kv.isBinary {
                    Label("\(kv.value) · locked, can't be edited here", systemImage: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text3)
                        .strikethrough(kv.status == .deleted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if isRevealed {
                    Text(kv.value)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(kv.status == .deleted ? Theme.text3 : Theme.text2)
                        .strikethrough(kv.status == .deleted)
                        // Revealed only: two lines, the whole value on hover
                        // and in the editor.
                        .resourceName(kv.value)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(Self.mask(kv.value))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                        .strikethrough(kv.status == .deleted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Value hidden for \(kv.key)")
                }
            }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // Only the eye button reveals. A click on a masked value does
        // nothing, since the editor would show it in plain text; once it is
        // revealed, a click opens the editor (so does the pencil button).
        .onTapGesture {
            if isRevealed, kv.status != .deleted {
                state.editingKey = K8sKeyValue(id: kv.key, key: kv.key, value: kv.value)
            }
        }
        .task(id: isRevealed) {
            guard isRevealed else { return }
            try? await Task.sleep(for: Self.revealDuration)
            if !Task.isCancelled { isRevealed = false }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch kv.status {
        case .modified:
            Image(systemName: "pencil.circle.fill")
                .foregroundStyle(Theme.warn)
                .font(.system(size: 14))
        case .added:
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(Theme.ok)
                .font(.system(size: 14))
        case .deleted:
            Image(systemName: "minus.circle.fill")
                .foregroundStyle(Theme.bad)
                .font(.system(size: 14))
        case .none:
            Image(systemName: "key.fill")
                .foregroundStyle(Theme.text2)
                .font(.system(size: 12))
        }
    }

    private var keyColor: Color {
        switch kv.status {
        case .modified: return Theme.warn
        case .added: return Theme.ok
        case .deleted: return Theme.bad
        case .none: return .accentColor
        }
    }

    private var rowBackground: Color {
        switch kv.status {
        case .modified: return Theme.warn.opacity(0.04)
        case .added: return Theme.ok.opacity(0.04)
        case .deleted: return Theme.bad.opacity(0.04)
        case .none: return isHovered ? Color.primary.opacity(0.03) : Color.clear
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 4) {
            if kv.status == .deleted {
                Button {
                    state.undoChange(key: kv.key)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12))
                }
                .buttonStyle(IconButtonStyle())
                .tip("Undo delete")
                .accessibilityLabel("Undo delete")
            } else {
                if !kv.isBinary {
                Button {
                    state.editingKey = K8sKeyValue(id: kv.key, key: kv.key, value: kv.value)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                }
                .buttonStyle(IconButtonStyle())
                .tip("Edit value")
                .accessibilityLabel("Edit value")
                }

                Button {
                    state.stageDelete(key: kv.key)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.bad)
                }
                .buttonStyle(IconButtonStyle())
                .tip("Delete key")
                .accessibilityLabel("Delete key")
            }

            if kv.status == .modified || kv.status == .added {
                Button {
                    state.undoChange(key: kv.key)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12))
                }
                .buttonStyle(IconButtonStyle())
                .tip("Undo change")
                .accessibilityLabel("Undo change")
            }
        }
    }
}

// MARK: - Edit Sheet

struct EditSheet: View {
    @Environment(AppState.self) private var state
    let key: String
    let initialValue: String
    let isNew: Bool
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var value: String = ""
    @FocusState private var isFocused: Bool
    @State private var confirmingDiscard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "pencil.circle.fill")
                    .foregroundStyle(Theme.warn)
                Text("Edit Value")
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("KEY")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.text2)
                Text(key)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("VALUE")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    Text(verbatim: "\(value.count) chars")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.text3)
                }
                TextEditor(text: $value)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(minHeight: 160)
                    .padding(4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
            }

            HStack {
                if value != initialValue {
                    Text("Modified")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.warn)
                }
                Spacer()
                // Escape no longer throws a typed value away unasked.
                Button("Cancel") {
                    if value != initialValue { confirmingDiscard = true } else { dismiss() }
                }
                    .buttonStyle(Theme.SoftPill())
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(value)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(Theme.PrimaryPill())
                .disabled(value == initialValue)
            }
        }
        .padding(24)
        .frame(width: 580)
        // Sheets wear the window's canvas like every other panel, not the
        // system's grey.
        .background(Theme.CanvasBackground(tint: state.clusterTint, hero: false))
        .onAppear {
            value = initialValue
            isFocused = true
        }
        .alert("Discard your edit to \(key)?", isPresented: $confirmingDiscard) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("The new value hasn't been staged.")
        }
    }
}

// MARK: - Add Key Sheet

struct AddKeySheet: View {
    let onAdd: (String, String) -> Void

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var value = ""
    @FocusState private var keyFieldFocused: Bool
    @FocusState private var valueFieldFocused: Bool
    @State private var confirmingDiscard = false

    private var trimmedKey: String { key.trimmingCharacters(in: .whitespaces) }
    private var isDuplicate: Bool { !trimmedKey.isEmpty && state.keyExists(trimmedKey) }
    private var canAdd: Bool { !trimmedKey.isEmpty && !isDuplicate }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Theme.ok)
                Text("Add Key")
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("KEY")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    if isDuplicate {
                        Label("Key already exists", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.bad)
                    }
                }
                TextField("e.g. DATABASE_URL, API_KEY", text: $key)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .focused($keyFieldFocused)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isDuplicate ? Theme.bad.opacity(0.5) : Color.clear, lineWidth: 1)
                    )
                    .onSubmit { valueFieldFocused = true }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("VALUE")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    if !value.isEmpty {
                        Text(verbatim: "\(value.count) chars")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.text3)
                    }
                }
                TextEditor(text: $value)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(minHeight: 140)
                    .padding(4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    .scrollContentBackground(.hidden)
                    .focused($valueFieldFocused)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    if !key.isEmpty || !value.isEmpty { confirmingDiscard = true } else { dismiss() }
                }
                    .buttonStyle(Theme.SoftPill())
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    onAdd(trimmedKey, value)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(Theme.PrimaryPill())
                .disabled(!canAdd)
            }
        }
        .padding(24)
        .frame(width: 580)
        // Sheets wear the window's canvas like every other panel, not the
        // system's grey.
        .background(Theme.CanvasBackground(tint: state.clusterTint, hero: false))
        .onAppear { keyFieldFocused = true }
        .alert("Discard this new key?", isPresented: $confirmingDiscard) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("It hasn't been staged.")
        }
    }
}

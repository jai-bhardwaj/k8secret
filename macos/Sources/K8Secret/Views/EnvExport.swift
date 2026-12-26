import SwiftUI
import AppKit

/// Render key/value pairs as a `.env` file.
///
/// Quoting is the whole job: a value with spaces, quotes, `#`, `$`, or a
/// newline written bare would parse back as a different value — or as several
/// lines — so anything that could round-trip wrong is double-quoted with
/// backslash escapes. Everything else stays bare, which is what people expect
/// a .env to look like.
enum EnvExport {
    static func quote(_ value: String) -> String {
        // By scalar, not Character: "\r\n" is one Character, equal to neither half.
        let needsQuoting = value.isEmpty || value.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0) || "#\"'\\$".unicodeScalars.contains($0)
        })
        guard needsQuoting else { return value }
        var escaped = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": escaped.append(contentsOf: "\\\\".unicodeScalars)
            case "\"": escaped.append(contentsOf: "\\\"".unicodeScalars)
            case "\n": escaped.append(contentsOf: "\\n".unicodeScalars)
            case "\r": escaped.append(contentsOf: "\\r".unicodeScalars)
            default: escaped.append(scalar)
            }
        }
        return "\"\(String(escaped))\""
    }

    /// `leftOut` keys are named in comments, which `parse` skips.
    static func render(_ pairs: [(String, String)], leftOut: [String] = []) -> String {
        (leftOut.map { "# Left out, its value is binary and not text: \($0)" }
            + pairs.map { "\($0.0)=\(quote($0.1))" }).joined(separator: "\n")
    }

    /// `render` with every value covered, for the screen.
    static func coveredPreview(_ pairs: [(String, String)], leftOut: [String] = []) -> String {
        ([render([], leftOut: leftOut)].filter { !$0.isEmpty }
            + pairs.map { "\($0.0)=\(KVRow.mask($0.1))" }).joined(separator: "\n")
    }

    /// Read a `.env` back: the inverse of `render`, so Export then Import
    /// returns the same values. Double-quoted values undo `quote`'s escapes
    /// (`\n`, `\"`, `\\`, `\t`) and may also span several raw lines, as a
    /// pasted certificate does. Single-quoted values are taken literally.
    /// Bare values are trimmed. Blank lines, `#` comments and an `export `
    /// prefix are skipped; lines without `=` are ignored.
    static func parse(_ text: String) -> [(String, String)] {
        var result: [(String, String)] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            var line = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)) }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            let raw = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)

            if raw.hasPrefix("\"") {
                // Gather raw lines until the closing unescaped quote.
                var body = String(raw.dropFirst())
                while closingQuote(in: body) == nil, i < lines.count {
                    body += "\n" + lines[i]
                    i += 1
                }
                if let end = closingQuote(in: body) {
                    body = String(body[..<end])
                }
                result.append((key, unescape(body)))
            } else if raw.hasPrefix("'"), raw.count >= 2, raw.hasSuffix("'") {
                result.append((key, String(raw.dropFirst().dropLast())))
            } else {
                result.append((key, raw))
            }
        }
        return result
    }

    /// Index of the first `"` not escaped by a backslash.
    private static func closingQuote(in s: String) -> String.Index? {
        var escaped = false
        for idx in s.indices {
            let c = s[idx]
            if escaped { escaped = false; continue }
            if c == "\\" { escaped = true; continue }
            if c == "\"" { return idx }
        }
        return nil
    }

    private static func unescape(_ s: String) -> String {
        var out = ""
        var escaped = false
        for c in s {
            if escaped {
                switch c {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                default: out.append(c)   // \\ and \" and anything else
                }
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else {
                out.append(c)
            }
        }
        if escaped { out.append("\\") }
        return out
    }
}

/// The export sheet both Secrets and ConfigMaps use.
///
/// A secret's values stay covered in the preview: the copy and the file hold
/// them in full, and choosing one of those is what asks for them. ConfigMap
/// values aren't sensitive, so their preview shows them.
struct EnvExportSheet: View {
    let title: String
    let pairs: [(String, String)]
    /// True for a secret: the preview then shows its keys and no values.
    let covered: Bool
    /// e.g. "includes 2 staged changes not yet saved" — nil when clean.
    let stagedNote: String?
    /// Keys with binary values, which this format can't hold.
    var leftOut: [String] = []

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var state

    private var rendered: String { EnvExport.render(pairs, leftOut: leftOut) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export \(title) as .env")
                .font(.system(size: 13, weight: .semibold))
            Text("\(pairs.count) keys\(stagedNote.map { " — \($0)" } ?? ""). This is plaintext: treat the result like the secrets themselves.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.text2)
            if !leftOut.isEmpty {
                Label("Left out, because the value is binary and not text: \(leftOut.joined(separator: ", "))",
                      systemImage: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(covered ? "PREVIEW (values covered here, in full in the copy and the file)" : "PREVIEW")
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Theme.text3)

            ScrollView {
                Text(covered ? EnvExport.coveredPreview(pairs, leftOut: leftOut) : rendered)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(minHeight: 120, maxHeight: 260)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save to file…") { saveToFile() }
                Button("Copy to clipboard") { copyAll() }
                    .buttonStyle(Theme.PrimaryPill())
            }
        }
        .padding(20)
        .frame(minWidth: 460)
        .background(Theme.CanvasBackground(tint: state.clusterTint, hero: false))
    }

    private func copyAll() {
        // The same concealed clipboard single-key copies use: invisible to
        // clipboard managers, cleared after SecretPasteboard.clearAfter.
        SecretPasteboard.copySecret(rendered)
        dismiss()
        state.showToast("\(title).env copied — clipboard clears in \(Int(SecretPasteboard.clearAfter)) s")
    }

    private func saveToFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(title).env"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try OwnerOnlyFile.write(rendered, to: url)
            dismiss()
            state.showToast("Saved \(url.lastPathComponent) — plaintext on disk outlives the app's protections")
        } catch {
            state.showToast("Save failed: \(error.localizedDescription)", isError: true)
        }
    }
}

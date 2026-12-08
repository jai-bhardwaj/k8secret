import Foundation

/// Matching for the ⌘K palette that forgives typos.
///
/// A palette that only does exact substring matching punishes the very thing
/// it exists for — typing fast. `paymnets` found nothing, `api-gatway` found
/// nothing, and the only fix was to notice, backspace and retype (issue #8).
///
/// Matches are tiered so a typo-tolerant hit never outranks a literal one:
/// exact, then prefix, then substring, then the query's letters in order
/// (`pmtapi` → `payments-api`), then within a small edit distance of some part
/// of the name.
enum FuzzyMatch {

    /// Higher is better; `nil` means no match. `query` is expected lowercased.
    static func score(_ query: String, in candidate: String) -> Int? {
        guard !query.isEmpty else { return 0 }
        let text = candidate.lowercased()

        if text == query { return 1000 }
        if text.hasPrefix(query) { return 900 }
        if let range = text.range(of: query) {
            return startsWord(range.lowerBound, in: text) ? 800 : 700
        }

        let q = Array(query)
        let t = Array(text)

        if let gaps = subsequenceGaps(q, in: t) {
            return 500 - min(gaps, 100)
        }

        let allowed = allowedTypos(for: q.count)
        if allowed > 0, let distance = substringDistance(q, in: t), distance <= allowed {
            return 300 - 50 * distance
        }
        return nil
    }

    /// How many edits a query of this length may contain. Short queries get
    /// none: with three letters, one typo away matches nearly everything.
    static func allowedTypos(for length: Int) -> Int {
        switch length {
        case ..<4: return 0
        case 4..<8: return 1
        default: return 2
        }
    }

    private static func startsWord(_ index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return true }
        let before = text[text.index(before: index)]
        return !before.isLetter && !before.isNumber
    }

    /// Total characters skipped between matched letters if every letter of
    /// `q` appears in `t` in order, else `nil`.
    private static func subsequenceGaps(_ q: [Character], in t: [Character]) -> Int? {
        var qi = 0
        var gaps = 0
        var last = -1
        for (ti, c) in t.enumerated() where qi < q.count && c == q[qi] {
            if last >= 0 { gaps += ti - last - 1 }
            last = ti
            qi += 1
        }
        return qi == q.count ? gaps : nil
    }

    /// The fewest edits (insert, delete, substitute, or swap two adjacent
    /// letters) that turn `q` into any substring of `t`.
    ///
    /// The usual edit-distance table, except that starting anywhere in `t` is
    /// free (first row all zeros) and so is stopping anywhere (minimum of the
    /// last row) — which is what makes it a search rather than a comparison.
    static func substringDistance(_ q: [Character], in t: [Character]) -> Int? {
        guard !q.isEmpty, !t.isEmpty else { return nil }
        let n = t.count
        var prevPrev = [Int](repeating: 0, count: n + 1)
        var prev = [Int](repeating: 0, count: n + 1)
        var row = [Int](repeating: 0, count: n + 1)

        for i in 1...q.count {
            row[0] = i
            for j in 1...n {
                let cost = q[i - 1] == t[j - 1] ? 0 : 1
                var best = min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, q[i - 1] == t[j - 2], q[i - 2] == t[j - 1] {
                    best = min(best, prevPrev[j - 2] + 1)
                }
                row[j] = best
            }
            (prevPrev, prev, row) = (prev, row, prevPrev)
        }
        return prev.min()
    }
}

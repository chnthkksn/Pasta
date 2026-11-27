import Foundation

/// Search used by the Quick Paste panel.
///
/// Every whitespace-separated token must match, either as a substring (strong) or as an
/// in-order subsequence of characters near the start of the text (weak). Higher scores are better.
///
/// For speed, callers that search the same texts repeatedly should `prepare` each text once
/// (case/diacritic folding is the expensive part) and reuse it with `score(_:prepared:)`.
public enum FuzzyMatch {
    /// How much of each clip is searched. Longer clips are matched on their beginning.
    public static let searchLimit = 20_000
    /// Subsequence ("fuzzy") matching only looks this far in, where it is still meaningful.
    static let subsequenceLimit = 2_000

    /// A query split into folded tokens, ready to score against prepared texts.
    public struct Query: Sendable {
        let tokens: [String]
        public var isEmpty: Bool { tokens.isEmpty }

        public init(_ query: String) {
            tokens = query.split(whereSeparator: { $0.isWhitespace }).map { FuzzyMatch.fold(String($0)) }
        }
    }

    /// Folds case and diacritics and trims to the searchable length. Cache the result per text.
    public static func prepare(_ text: String) -> String {
        fold(text.count > searchLimit ? String(text.prefix(searchLimit)) : text)
    }

    public static func score(_ query: Query, prepared haystack: String) -> Int? {
        guard !query.isEmpty else { return 0 }
        var total = 0
        for token in query.tokens {
            if let range = haystack.range(of: token, options: .literal) {
                let offset = haystack.utf8.distance(from: haystack.startIndex, to: range.lowerBound)
                var s = 1000 - min(offset, 900)
                if range.lowerBound == haystack.startIndex {
                    s += 500
                } else {
                    let before = haystack[haystack.index(before: range.lowerBound)]
                    if !before.isLetter && !before.isNumber { s += 200 }
                }
                total += s
            } else if let s = subsequenceScore(token, haystack) {
                total += s
            } else {
                return nil
            }
        }
        return total
    }

    /// Convenience for one-off matching.
    public static func score(query: String, in text: String) -> Int? {
        score(Query(query), prepared: prepare(text))
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Byte-level subsequence match (both sides are already folded).
    static func subsequenceScore(_ needle: String, _ haystack: String) -> Int? {
        let n = Array(needle.utf8)
        guard n.count >= 2 else { return nil }
        var i = 0
        var gaps = 0
        var started = false
        for byte in haystack.utf8.prefix(subsequenceLimit) {
            if byte == n[i] {
                started = true
                i += 1
                if i == n.count { return max(1, 300 - gaps) }
            } else if started {
                gaps += 1
                if gaps > 200 { return nil }
            }
        }
        return nil
    }
}

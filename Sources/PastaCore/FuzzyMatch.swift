import Foundation

public enum FuzzyMatch {
    /// Scores how well `query` matches `text`. Returns nil when it does not match.
    /// Every whitespace-separated token must match, either as a substring (strong)
    /// or as an in-order subsequence of characters (weak). Higher scores are better.
    public static func score(query: String, in text: String, limit: Int = 20_000) -> Int? {
        let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace })
        guard !tokens.isEmpty else { return 0 }
        let haystack = String(text.prefix(limit)).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)

        var total = 0
        for rawToken in tokens {
            let token = String(rawToken).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if let range = haystack.range(of: token) {
                let offset = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
                var s = 1000 - min(offset, 900)
                if range.lowerBound == haystack.startIndex { s += 500 }
                else {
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

    static func subsequenceScore(_ needle: String, _ haystack: String) -> Int? {
        guard needle.count >= 2 else { return nil }
        var it = needle.makeIterator()
        guard var want = it.next() else { return 0 }
        var gaps = 0
        var started = false
        for ch in haystack {
            if ch == want {
                started = true
                guard let next = it.next() else { return max(1, 300 - gaps) }
                want = next
            } else if started {
                gaps += 1
                if gaps > 200 { return nil }
            }
        }
        return nil
    }
}

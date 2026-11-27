import Foundation

/// A named text transformation that can be applied to a clipboard item before pasting.
public struct TextTransform: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
    public let apply: @Sendable (String) -> String

    public init(id: String, name: String, symbol: String, apply: @escaping @Sendable (String) -> String) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.apply = apply
    }
}

public enum TextTransforms {
    public static let all: [TextTransform] = [
        TextTransform(id: "plain", name: "Plain Text", symbol: "textformat.alt") { $0 },
        TextTransform(id: "upper", name: "UPPERCASE", symbol: "textformat.size.larger") { $0.uppercased() },
        TextTransform(id: "lower", name: "lowercase", symbol: "textformat.size.smaller") { $0.lowercased() },
        TextTransform(id: "title", name: "Title Case", symbol: "textformat") { $0.capitalized },
        TextTransform(id: "sentence", name: "Sentence case", symbol: "text.alignleft") { sentenceCase($0) },
        TextTransform(id: "camel", name: "camelCase", symbol: "chevron.left.forwardslash.chevron.right") { camelCase($0) },
        TextTransform(id: "pascal", name: "PascalCase", symbol: "chevron.left.forwardslash.chevron.right") { pascalCase($0) },
        TextTransform(id: "snake", name: "snake_case", symbol: "chevron.left.forwardslash.chevron.right") {
            words($0).map { $0.lowercased() }.joined(separator: "_")
        },
        TextTransform(id: "kebab", name: "kebab-case", symbol: "chevron.left.forwardslash.chevron.right") {
            words($0).map { $0.lowercased() }.joined(separator: "-")
        },
        TextTransform(id: "trim", name: "Trim Whitespace", symbol: "scissors") {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        },
        TextTransform(id: "collapse", name: "Collapse Whitespace", symbol: "arrow.left.and.right.text.vertical") {
            collapseWhitespace($0)
        },
        TextTransform(id: "oneline", name: "Join Lines", symbol: "arrow.right.to.line") {
            lines($0).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        },
        TextTransform(id: "noempty", name: "Remove Empty Lines", symbol: "line.3.horizontal.decrease") {
            lines($0).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
        },
        TextTransform(id: "sort", name: "Sort Lines", symbol: "arrow.up.arrow.down") {
            lines($0).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        },
        TextTransform(id: "unique", name: "Remove Duplicate Lines", symbol: "square.on.square") { uniqueLines($0) },
        TextTransform(id: "reverse", name: "Reverse Lines", symbol: "arrow.uturn.down") {
            lines($0).reversed().joined(separator: "\n")
        },
        TextTransform(id: "urlenc", name: "URL Encode", symbol: "link") {
            $0.addingPercentEncoding(withAllowedCharacters: urlAllowed) ?? $0
        },
        TextTransform(id: "urldec", name: "URL Decode", symbol: "link") { $0.removingPercentEncoding ?? $0 },
        TextTransform(id: "b64enc", name: "Base64 Encode", symbol: "lock") { Data($0.utf8).base64EncodedString() },
        TextTransform(id: "b64dec", name: "Base64 Decode", symbol: "lock.open") { base64Decode($0) },
        TextTransform(id: "jsonpretty", name: "Format JSON", symbol: "curlybraces") { formatJSON($0, pretty: true) },
        TextTransform(id: "jsonmin", name: "Minify JSON", symbol: "curlybraces") { formatJSON($0, pretty: false) },
        TextTransform(id: "htmlesc", name: "Escape HTML", symbol: "chevron.left.slash.chevron.right") { escapeHTML($0) },
        TextTransform(id: "striphtml", name: "Strip HTML Tags", symbol: "chevron.left.slash.chevron.right") { stripHTML($0) },
        TextTransform(id: "quote", name: "Wrap in Quotes", symbol: "quote.opening") { "\"\($0)\"" },
        TextTransform(id: "mdquote", name: "Markdown Quote", symbol: "text.quote") {
            lines($0).map { "> \($0)" }.joined(separator: "\n")
        },
        TextTransform(id: "bullets", name: "Bulleted List", symbol: "list.bullet") {
            lines($0).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { "- \($0)" }.joined(separator: "\n")
        },
    ]

    // MARK: - Helpers

    static let urlAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    public static func lines(_ s: String) -> [String] {
        s.components(separatedBy: .newlines)
    }

    /// Splits text into words, breaking on non-alphanumerics and camelCase boundaries.
    public static func words(_ s: String) -> [String] {
        var result: [String] = []
        var current = ""
        var previous: Character?
        for ch in s {
            if ch.isLetter || ch.isNumber {
                if let p = previous, p.isLowercase || p.isNumber, ch.isUppercase, !current.isEmpty {
                    result.append(current)
                    current = ""
                }
                current.append(ch)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
            previous = ch
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    public static func camelCase(_ s: String) -> String {
        let w = words(s)
        guard let first = w.first else { return "" }
        return first.lowercased() + w.dropFirst().map { $0.lowercased().capitalized }.joined()
    }

    public static func pascalCase(_ s: String) -> String {
        words(s).map { $0.lowercased().capitalized }.joined()
    }

    public static func sentenceCase(_ s: String) -> String {
        var out = ""
        var capitalizeNext = true
        for ch in s.lowercased() {
            if capitalizeNext, ch.isLetter {
                out.append(contentsOf: String(ch).uppercased())
                capitalizeNext = false
            } else {
                out.append(ch)
            }
            if ch == "." || ch == "!" || ch == "?" || ch == "\n" { capitalizeNext = true }
        }
        return out
    }

    public static func collapseWhitespace(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    public static func uniqueLines(_ s: String) -> String {
        var seen = Set<String>()
        return lines(s).filter { seen.insert($0).inserted }.joined(separator: "\n")
    }

    public static func base64Decode(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = trimmed.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while normalized.count % 4 != 0 { normalized += "=" }
        guard let data = Data(base64Encoded: normalized, options: .ignoreUnknownCharacters),
              let str = String(data: data, encoding: .utf8) else { return s }
        return str
    }

    public static func formatJSON(_ s: String, pretty: Bool) -> String {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return s }
        var opts: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes]
        if pretty { opts.insert(.prettyPrinted); opts.insert(.sortedKeys) }
        guard let out = try? JSONSerialization.data(withJSONObject: obj, options: opts),
              let str = String(data: out, encoding: .utf8) else { return s }
        return str
    }

    public static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func stripHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

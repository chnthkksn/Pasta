// Dependency-free checks for PastaCore. Run with: swift run PastaChecks
// (Works with just the Command Line Tools, which don't reliably ship XCTest/Swift Testing.)
import Foundation
import PastaCore

var failures = 0
var passed = 0

func check(_ condition: @autoclosure () -> Bool, _ label: String, line: Int = #line) {
    if condition() { passed += 1 } else { failures += 1; print("✘ line \(line): \(label)") }
}

func expectEqual(_ actual: String, _ expected: String, _ label: String, line: Int = #line) {
    check(actual == expected, "\(label): expected \(expected.debugDescription), got \(actual.debugDescription)", line: line)
}

func t(_ id: String, _ input: String) -> String {
    guard let transform = TextTransforms.all.first(where: { $0.id == id }) else {
        failures += 1; print("✘ missing transform \(id)"); return ""
    }
    return transform.apply(input)
}

// Case conversions
expectEqual(t("camel", "hello world-foo"), "helloWorldFoo", "camelCase")
expectEqual(t("pascal", "hello_world"), "HelloWorld", "PascalCase")
expectEqual(t("snake", "helloWorld Foo"), "hello_world_foo", "snake_case")
expectEqual(t("kebab", "HelloWorld"), "hello-world", "kebab-case")
expectEqual(t("sentence", "HELLO. WORLD"), "Hello. World", "Sentence case")

// Lines
expectEqual(t("sort", "b\na\nc"), "a\nb\nc", "sort lines")
expectEqual(t("unique", "a\nb\na"), "a\nb", "unique lines")
expectEqual(t("noempty", "a\n\n  \nb"), "a\nb", "remove empty lines")
expectEqual(t("oneline", " a \n b\n"), "a b", "join lines")

// Encoding
expectEqual(t("urlenc", "a b&c"), "a%20b%26c", "URL encode")
expectEqual(t("urldec", "a%20b"), "a b", "URL decode")
expectEqual(t("b64enc", "hi"), "aGk=", "Base64 encode")
expectEqual(t("b64dec", "aGk"), "hi", "Base64 decode (unpadded)")
expectEqual(t("b64dec", "not base64 !!"), "not base64 !!", "Base64 decode leaves invalid input alone")

// JSON & HTML
expectEqual(t("jsonmin", "{ \"a\" : [1, 2] }"), "{\"a\":[1,2]}", "minify JSON")
expectEqual(t("jsonpretty", "nope"), "nope", "format JSON leaves invalid input alone")
expectEqual(t("htmlesc", "<a href=\"x\">"), "&lt;a href=&quot;x&quot;&gt;", "escape HTML")
expectEqual(t("striphtml", "<b>bold</b> text"), "bold text", "strip HTML")

// Fuzzy search
if let a = FuzzyMatch.score(query: "git", in: "git status"), let b = FuzzyMatch.score(query: "git", in: "great item") {
    check(a > b, "substring match ranks above subsequence match")
} else {
    check(false, "fuzzy scores for git")
}
check(FuzzyMatch.score(query: "foo bar", in: "bar and foo") != nil, "all tokens match in any order")
check(FuzzyMatch.score(query: "foo zzz", in: "bar and foo") == nil, "every token is required")
check(FuzzyMatch.score(query: "cafe", in: "Café au lait") != nil, "case and diacritic insensitive")

print(failures == 0 ? "✔ \(passed) checks passed" : "✘ \(failures) failed, \(passed) passed")
exit(failures == 0 ? 0 : 1)

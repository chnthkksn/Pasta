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

// Search speed guard: 5000 prepared clips must stay fast to search (catches accidental
// re-folding per keystroke or other quadratic work). Generous limit for debug builds / CI.
do {
    let texts = (0..<5000).map { i in String(repeating: "line \(i) of some copied text ", count: i % 50 == 0 ? 400 : 6) }
    let prepared = texts.map(FuzzyMatch.prepare)
    let start = Date()
    var hits = 0
    for q in ["line 42", "text", "zzz", "copied 99", "l", "of some"] {
        let query = FuzzyMatch.Query(q)
        hits += prepared.compactMap { FuzzyMatch.score(query, prepared: $0) }.count
    }
    let perQuery = -start.timeIntervalSinceNow * 1000 / 6
    print(String(format: "  search: %.1f ms per query over 5000 clips (debug build)", perQuery))
    check(perQuery < 120, "search over 5000 clips stays fast (\(Int(perQuery)) ms per query)")
    check(hits > 0, "search benchmark found matches")
}

// Privacy: concealed copies and copies from excluded apps are never recorded.
check(CaptureRule.shouldSkip(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceBundleID: nil,
                             ignoreConcealed: true, excludedBundleIDs: []), "concealed copy is skipped")
check(!CaptureRule.shouldSkip(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceBundleID: nil,
                              ignoreConcealed: false, excludedBundleIDs: []), "concealed copy kept when the setting is off")
check(CaptureRule.shouldSkip(types: ["public.utf8-plain-text"], sourceBundleID: "com.example.vault",
                             ignoreConcealed: true, excludedBundleIDs: ["com.example.vault"]), "copy from excluded app is skipped")
check(!CaptureRule.shouldSkip(types: ["public.utf8-plain-text"], sourceBundleID: "com.example.editor",
                              ignoreConcealed: true, excludedBundleIDs: ["com.example.vault"]), "normal copy is recorded")

// MARK: - History store (SQLite persistence, dedupe, pruning, migration)

func tempDir() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("pasta-checks-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func textItem(_ s: String, pinned: Bool = false, ageMinutes: Double = 0) -> ClipItem {
    let date = Date().addingTimeInterval(-ageMinutes * 60)
    return ClipItem(kind: .text, text: s, created: date, lastUsed: date, pinned: pinned, contentHash: ClipItem.hash("text", s))
}

MainActor.assumeIsolated {
    // Items persist across reopen, newest first, with every field intact.
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        store.add(textItem("first", ageMinutes: 2))
        store.add(textItem("second", ageMinutes: 1))
        var rich = textItem("héllo 🍝\nline two")
        rich.kind = .richText
        rich.rtf = Data([0x7B, 0x5C, 0x72, 0x74, 0x66, 0x00, 0xFF])
        rich.sourceBundleID = "com.example.editor"
        rich.sourceAppName = "Editor"
        store.add(rich)
        let files = ClipItem(kind: .files, text: "/tmp/a\n/tmp/b c", filePaths: ["/tmp/a", "/tmp/b c"], contentHash: "files-hash")
        store.add(files)

        let reopened = HistoryStore(directory: dir)
        expectEqual(reopened.items.map(\.text).joined(separator: "|"),
                    store.items.map(\.text).joined(separator: "|"), "reopened store keeps order")
        let r = reopened.items.first { $0.kind == .richText }
        check(r?.rtf == rich.rtf, "RTF blob round-trips")
        check(r?.text == rich.text, "unicode text round-trips")
        check(r?.sourceAppName == "Editor" && r?.sourceBundleID == "com.example.editor", "source app round-trips")
        check(reopened.items.first { $0.kind == .files }?.filePaths == ["/tmp/a", "/tmp/b c"], "file paths round-trip")
        check(abs((r?.created.timeIntervalSince1970 ?? 0) - rich.created.timeIntervalSince1970) < 0.001, "dates round-trip")
    }

    // Dedupe: bump moves an existing item to the top and persists that order.
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        store.add(textItem("a", ageMinutes: 3))
        store.add(textItem("b", ageMinutes: 2))
        store.add(textItem("c", ageMinutes: 1))
        let bumped = store.bump(hash: ClipItem.hash("text", "a"))
        check(bumped?.text == "a", "bump returns the existing item")
        expectEqual(store.items.map(\.text).joined(), "acb", "bump moves item to top")
        check(store.bump(hash: ClipItem.hash("text", "zzz")) == nil, "bump of unknown content returns nil")
        check(store.items.count == 3, "bump does not duplicate")
        expectEqual(HistoryStore(directory: dir).items.map(\.text).joined(), "acb", "bumped order persists")
    }

    // Pruning keeps pinned items and only counts unpinned ones toward the limit.
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        store.limit = { 2 }
        store.add(textItem("old-pinned", pinned: true, ageMinutes: 10))
        for (i, s) in ["u1", "u2", "u3", "u4"].enumerated() { store.add(textItem(s, ageMinutes: Double(5 - i))) }
        let texts = Set(store.items.map(\.text))
        check(texts == ["old-pinned", "u4", "u3"], "prune keeps pinned + newest unpinned (got \(texts.sorted()))")
        check(Set(HistoryStore(directory: dir).items.map(\.text)) == texts, "pruned rows are deleted from disk")
    }

    // Pin toggling, delete and clear(keepPinned:).
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        store.add(textItem("keep"))
        store.add(textItem("drop1"))
        store.add(textItem("drop2"))
        let keepID = store.items.first { $0.text == "keep" }!.id
        store.togglePin(keepID)
        check(HistoryStore(directory: dir).item(id: keepID)?.pinned == true, "pin persists")
        store.delete(store.items.first { $0.text == "drop1" }!.id)
        check(HistoryStore(directory: dir).items.count == 2, "delete persists")
        store.clear(keepPinned: true)
        expectEqual(HistoryStore(directory: dir).items.map(\.text).joined(), "keep", "clear keeps pinned items")
        store.togglePin(keepID)
        store.clear(keepPinned: true)
        check(HistoryStore(directory: dir).items.isEmpty, "clear removes unpinned items")
    }

    // Deleted text doesn't linger in the database files (secure_delete + WAL truncation).
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        let secret = "SECRET-\(UUID().uuidString)"
        store.add(textItem(secret))
        store.add(textItem("harmless"))
        store.delete(store.items.first { $0.text == secret }!.id)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let leaked = files.filter { $0.lastPathComponent.hasPrefix("history.sqlite") }
            .contains { (try? Data(contentsOf: $0))?.range(of: Data(secret.utf8)) != nil }
        check(!leaked, "deleted clip text is not left in database files")
    }

    // Image files are removed when their item is deleted.
    do {
        let dir = tempDir()
        let store = HistoryStore(directory: dir)
        let name = "test.png"
        let file = store.imagesDirectory.appendingPathComponent(name)
        try? Data([1, 2, 3]).write(to: file)
        store.add(ClipItem(kind: .image, imageFile: name, imageWidth: 10, imageHeight: 20, contentHash: "img"))
        check(HistoryStore(directory: dir).items.first?.imageWidth == 10, "image metadata persists")
        store.delete(store.items[0].id)
        check(!FileManager.default.fileExists(atPath: file.path), "deleting an image removes its file")
    }

    // Migration from the JSON history used by earlier versions.
    do {
        let dir = tempDir()
        let legacy = [textItem("from-json-newer", ageMinutes: 1), textItem("from-json-older", pinned: true, ageMinutes: 5)]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(legacy).write(to: dir.appendingPathComponent("history.json"))
        let store = HistoryStore(directory: dir)
        expectEqual(store.items.map(\.text).joined(separator: ","), "from-json-newer,from-json-older", "legacy JSON migrated in order")
        check(store.items.last?.pinned == true, "legacy pin state migrated")
        check(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("history.json").path), "legacy file deleted after import")
        check(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("history.json.migrated").path), "no backup copy left behind")
        check(HistoryStore(directory: dir).items.count == 2, "migration runs once")
    }

    // An unreadable history file is reported instead of silently running in memory.
    do {
        let dir = tempDir()
        try? Data("not a database".utf8).write(to: dir.appendingPathComponent("history.sqlite"))
        check(HistoryStore(directory: dir).storageError != nil, "unreadable database is reported")
        check(HistoryStore(directory: tempDir()).storageError == nil, "healthy database reports no error")
    }

    // ClipItem helpers.
    check(textItem("https://example.com/a?b=1").isLink, "URL detected as link")
    check(!textItem("see https://example.com").isLink, "sentence with URL is not a link")
    check(!textItem("https://example.com/" + String(repeating: "a", count: 5000)).isLink, "huge clip is not a link")
    expectEqual(textItem("\n\n  first line  \nsecond").title, "first line", "title is first non-empty line")
}

print(failures == 0 ? "✔ \(passed) checks passed" : "✘ \(failures) failed, \(passed) passed")
exit(failures == 0 ? 0 : 1)

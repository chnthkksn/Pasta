// Performance benchmark for PastaCore. Run in release mode:
//   swift run -c release PastaBench                 (default 5000 items)
//   swift run -c release PastaBench 1000
//   swift run -c release PastaBench --markdown      (table for CI summaries / release notes)
// Uses a temporary directory; your real history is never touched.
import Foundation
import PastaCore

let args = CommandLine.arguments.dropFirst()
let markdown = args.contains("--markdown")
let count = args.compactMap(Int.init).first ?? 5000
var rows: [(String, String)] = []

func ms(since start: Date) -> Double { -start.timeIntervalSinceNow * 1000 }

func residentMB() -> Double {
    var info = mach_task_basic_info()
    var size = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &size)
        }
    }
    return Double(info.resident_size) / 1_048_576
}

func row(_ name: String, _ value: String) {
    rows.append((name, value))
    if !markdown { print(name.padding(toLength: 34, withPad: " ", startingAt: 0) + value) }
}

MainActor.assumeIsolated {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pasta-bench-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    // Mostly short clips, with a long one (~12 KB) every 50 items.
    let texts = (0..<count).map { i in
        String(repeating: "line \(i) of some copied text ", count: i % 50 == 0 ? 400 : 6)
    }

    if !markdown { print("PastaBench: \(count) items\n") }

    let store = HistoryStore(directory: dir)
    store.limit = { count }
    var t = Date()
    for text in texts {
        store.add(ClipItem(kind: .text, text: text, contentHash: ClipItem.hash("text", text)))
    }
    let addMs = ms(since: t)
    row("Save copied item", String(format: "%.2f ms each", addMs / Double(count)))

    t = Date()
    let reopened = HistoryStore(directory: dir)
    row("Load history at launch", String(format: "%.0f ms (%d items)", ms(since: t), reopened.items.count))

    t = Date()
    let bumps = stride(from: 0, to: reopened.items.count, by: max(1, count / 100)).map { reopened.items[$0].contentHash }
    for hash in bumps { reopened.bump(hash: hash) }
    row("Re-copy existing item (dedupe)", String(format: "%.2f ms each", ms(since: t) / Double(bumps.count)))

    // Search the way the panel does it: prepare each clip once, then score per keystroke.
    t = Date()
    let prepared = reopened.items.map { FuzzyMatch.prepare($0.text) }
    row("Prepare search index (once)", String(format: "%.0f ms", ms(since: t)))

    let queries = ["line 42", "text", "zzz", "copied 99", "l", "of some"]
    t = Date()
    var hits = 0
    for q in queries {
        let query = FuzzyMatch.Query(q)
        hits += prepared.compactMap { FuzzyMatch.score(query, prepared: $0) }.count
    }
    row("Search per keystroke", String(format: "%.1f ms (avg of %d queries)", ms(since: t) / Double(queries.count), queries.count))

    let dbBytes = (try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("history.sqlite").path)[.size] as? Int) ?? 0
    row("Database size", "\(dbBytes / 1024) KB")
    row("Process memory (resident)", String(format: "%.0f MB", residentMB()))
    _ = hits
}

if markdown {
    var machine = utsname()
    uname(&machine)
    let arch = withUnsafeBytes(of: &machine.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    let os = ProcessInfo.processInfo.operatingSystemVersion
    print("### Performance (\(count) clipboard items)\n")
    print("| Operation | Result |")
    print("|---|---|")
    for (name, value) in rows { print("| \(name) | \(value) |") }
    print("\n<sub>PastaBench, release build, \(arch), macOS \(os.majorVersion).\(os.minorVersion). " +
          "Run it yourself: `swift run -c release PastaBench`</sub>")
}

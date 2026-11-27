# AGENTS.md

Guidance for AI coding agents (and humans) working on Pasta, a free, open-source macOS
clipboard manager: a menu bar app with a Quick Paste panel, search, text transforms and a
sequential paste queue.

## Commands

```sh
swift build                          # debug build
swift run PastaChecks                # checks for PastaCore (transforms, search, history store, search speed); run before committing
swift run -c release PastaBench      # performance numbers for 5000 items (or: PastaBench 1000); uses a temp dir
./scripts/build-app.sh               # release app → build/<arch>/Pasta.app (ARCH=arm64|x86_64)
./scripts/make-dmg.sh                # → build/Pasta-<version>-<apple-silicon|intel>.dmg
open build/$(uname -m)/Pasta.app     # run it (pkill -x Pasta first to restart)
/usr/bin/log show --last 5m --info --predicate 'subsystem == "io.github.chnthkksn.pasta"' --style compact
```

In zsh, `log` is a shell builtin, so always call `/usr/bin/log`.

## Hard constraints

- **The build must work with only the Xcode Command Line Tools.** Their macro plugins are missing, so:
  - No SwiftUI `@State` (it's a macro on current SDKs). Use a small `@MainActor final class …: ObservableObject` held in `@StateObject`; see `GeneralState` / `RecorderState` in `SettingsView.swift`. `@StateObject`, `@ObservedObject`, `@Published`, `@FocusState` and `@Binding` are fine.
  - No XCTest or Swift Testing (`@Test` / `#expect`). Tests are plain checks in `Sources/PastaChecks/main.swift`; add new ones there.
  - Don't add `#Preview` or other macro-based APIs.
- **New SDK APIs need guards:** `#if compiler(>=6.2)` plus `if #available(macOS 26.0, *)` (see the Liquid Glass panel in `PanelController.makeGlassContainer`). Minimum deployment target is macOS 14.
- **No third-party dependencies.** AppKit, SwiftUI, Carbon (hotkeys), CryptoKit, SQLite3 (system library) and ServiceManagement only.
- **Never mention other apps or vendors** (competing clipboard managers, password managers, etc.) in the README, UI text, comments, commit messages, release notes or screenshots. Functional identifiers in code, such as the default excluded bundle IDs and pasteboard marker types, are fine, but give them no display names.
- **No network access or telemetry.** History stays in `~/Library/Application Support/Pasta` (`history.sqlite` + `images/`).

## Architecture

```
Sources/PastaCore/      No AppKit; covered by PastaChecks
  ClipItem              Model (text, richText, image, files) + content hashing
  ClipDatabase          SQLite wrapper; one row per clip, WAL mode
  HistoryStore          @MainActor ObservableObject: in-memory list for the UI, writes each change to
                        SQLite; dedupe by contentHash, pruning keeps pinned items; migrates old history.json
  TextTransforms, FuzzyMatch
Sources/PastaChecks/    Executable of assertions against PastaCore (store checks use temp directories)
Sources/PastaBench/     Release-mode benchmark: save, load, dedupe, search, DB size, memory
Sources/Pasta/
  main.swift            NSApplication bootstrap, AppDelegate (accessory / menu bar app)
  AppController         Owns everything: status item menu, global hotkeys, paste flow, queue, share
  ClipboardMonitor      Polls NSPasteboard.changeCount (0.35 s); privacy markers, excluded apps; files > text > image
  PanelController       Borderless, non-activating NSPanel + ALL in-panel keyboard handling (local key monitor)
  PanelModel            Query/filter/selection state; results recomputed with Combine
  PanelView             SwiftUI list, preview pane, transform pane, footer hints
  Paster                Pasteboard writes, ⌘V synthesis, Accessibility checks/reset
  HotKeyCenter          Carbon RegisterEventHotKey wrapper
  PasteStack            Sequential paste queue: FIFO of item IDs, saved in UserDefaults; ⌃⌘C never clears it
  Preferences           UserDefaults-backed settings, KeyCombo, ExcludedApp
  SettingsView          Settings window (General / Shortcuts / Privacy)
```

Key behaviours to preserve:

- The panel is **non-activating**, so the previous app stays frontmost and a synthetic ⌘V lands there. Don't activate the app when showing the panel.
- After Pasta writes to the pasteboard, call `monitor.ignoreCurrentContents()` so its own write isn't recorded.
- `Paster.sendPasteKeystroke` waits for ⌃⌥⇧ to be released before posting ⌘V. Without that, a hotkey like ⌃⌘V turns the paste into ⌃⌘V.
- Search must stay cheap per keystroke: `PanelModel` caches `FuzzyMatch.prepare(...)` per clip ID, and
  `FuzzyMatch.score(_:prepared:)` must not re-fold text. PastaChecks enforces a time limit; run PastaBench
  before and after touching search or storage.
- Clipboard polling is adaptive (0.35 s while copying, 0.75 s after 20 s idle, coalesced, stopped while
  displays sleep). Keep it that way; it is the only work Pasta does constantly.
- Keyboard shortcuts live in `PanelController.handle(_:)`. When you change one, also update the footer hints (`PanelView`), the shortcut list in `SettingsView`, and the README table.

## Default shortcuts

Global: ⇧⌘V Quick Paste · ⌃⌘C start/stop collecting into the queue · ⌃⌘V paste next from the queue.
Panel: ↩ paste · 1–9, 0 paste by position (search empty) · ⌘↩ transform · ⇧⌘↩ last transform ·
⇧↩ share · ⌥↩ plain text · ⌥⌘↩ copy only · space preview · →/← queue add/remove ·
⌘←/⌘→ or ⇥ filters · ⌘P pin · ⌫ (search empty) / ⌘⌫ delete · esc close.

## Signing, permissions and releases

- Builds are signed with the self-signed certificate **"Pasta Self-Signed"** when it is in the keychain (`scripts/create-signing-cert.sh`), otherwise ad-hoc. A stable certificate is what keeps macOS's Accessibility permission valid across rebuilds and updates; ad-hoc builds lose it every time.
- CI signs with the same certificate through the repo secrets `SIGNING_P12_BASE64` / `SIGNING_P12_PASSWORD`. **Don't replace the certificate**: every user would have to re-grant Accessibility.
- Never commit `*.p12`, `*.pem` or `*.p12.password` (they are git-ignored).
- To release: bump `VERSION`, commit, push, then `git tag vX.Y.Z && git push origin vX.Y.Z`. GitHub Actions (`.github/workflows/build.yml`, `macos-26` runner) runs the checks, builds both architectures, and attaches `Pasta-X.Y.Z-apple-silicon.dmg` and `Pasta-X.Y.Z-intel.dmg` to the release.

## Verifying changes

`swift run PastaChecks` only covers PastaCore. For app changes, rebuild, relaunch, and check:

- **Capture:** copy something, then `sqlite3 ~/Library/Application\ Support/Pasta/history.sqlite "select text from clips order by last_used desc limit 5"`.
- **Panel:** `open build/$(uname -m)/Pasta.app` while it's running opens the panel (reopen handler); take a screenshot with `screencapture`.
- **Keystrokes:** synthetic keystrokes from scripts are usually blocked, so ask the user to try keyboard flows and read the `io.github.chnthkksn.pasta` log afterwards.

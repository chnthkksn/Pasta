<p align="center">
  <img src="docs/icon.png" width="128" alt="Pasta icon: a nest of spaghetti on a clipboard">
</p>

<h1 align="center">Pasta</h1>

<p align="center"><b>A free, open-source, keyboard-first clipboard manager for macOS.</b><br>
Everything you copy, one shortcut away. No subscription, no account, no cloud. Your clipboard stays on your Mac.</p>

<p align="center">
  <a href="https://github.com/chnthkksn/Pasta/releases/latest"><b>Download for macOS</b></a> ·
  macOS 14 Sonoma or later · separate builds for Apple Silicon and Intel
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#performance">Performance</a> ·
  <a href="#install">Install</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#project-layout">Project layout</a> ·
  <a href="#contributing">Contributing</a> ·
  <a href="#license">License</a>
</p>

<p align="center"><img src="docs/screenshot.png" width="420" alt="Pasta Quick Paste window listing recent clipboard items"></p>

## Features

- **Clipboard history**: text, rich text, links, images and files, with the app each clip came from.
- **Quick Paste**: press <kbd>⇧⌘V</kbd> anywhere, pick an item, and Pasta pastes it straight into the app you were using.
- **Instant search**: just start typing; fuzzy, typo-tolerant search across your whole history.
- **Number keys**: <kbd>1</kbd>–<kbd>9</kbd>, <kbd>0</kbd> paste one of your last ten clips instantly.
- **Preview on demand**: compact list by default; <kbd>space</kbd> opens a preview of text, images and files.
- **Sequential paste**: <kbd>⌃⌘C</kbd> starts collecting, copy several things, then <kbd>⌃⌘V</kbd> pastes them back in order. Or queue existing clips with <kbd>→</kbd>. The queue survives restarts.
- **25+ text transforms** with live preview (<kbd>⌘↩</kbd>): plain text, change case, `camelCase`/`snake_case`/`kebab-case`, trim, sort/dedupe lines, URL & Base64 encode/decode, format/minify JSON, strip HTML, Markdown quote, bullets… <kbd>⇧⌘↩</kbd> repeats the last one.
- **Share** any clip through the macOS share sheet (<kbd>⇧↩</kbd>).
- **Pins**: keep snippets you reuse forever (<kbd>⌘P</kbd>). Pinned items survive history limits and "Clear History".
- **Filters**: All / Pinned / Text / Links / Images / Files, cycled with <kbd>⌘←</kbd> <kbd>⌘→</kbd> or <kbd>⇥</kbd>.
- **Privacy first**:
  - Ignores passwords and other data marked *concealed* or *transient* (the [nspasteboard.org](http://nspasteboard.org) convention that password managers use).
  - Never records from apps you exclude (password managers excluded by default).
  - One-click pause.
  - Stored only locally in `~/Library/Application Support/Pasta` (a SQLite database plus image files). No network access, no telemetry.
- **Liquid Glass**: the Quick Paste panel uses macOS 26's glass material, with a translucent blur on older systems.
- **Light**: native Swift/AppKit/SwiftUI, a ~1.7 MB download. Uses about 25 MB of memory and ~0% CPU at idle; search stays under 10 ms per keystroke even with 5,000 items.
- **Customisable**: your own global shortcuts, history size (100 – 5000), launch at login.

## Performance

Pasta is built to be invisible until you need it. Measured on an Apple Silicon Mac:

| | |
|---|---|
| Memory at idle | ~25 MB |
| CPU at idle | ~0% (clipboard check slows to every 0.75 s when idle, pauses while the display sleeps) |
| App download | ~1.7 MB |
| Search per keystroke, 5,000 items | ~10 ms |
| Saving a copied item | ~0.4 ms |
| Loading 5,000 items at launch | ~10 ms |
| Disk space, 5,000 text items | ~3.4 MB |

Every build runs the benchmark on GitHub Actions; the results are on each
[workflow run's summary](https://github.com/chnthkksn/Pasta/actions/workflows/build.yml) and in the
[release notes](https://github.com/chnthkksn/Pasta/releases/latest). Run it yourself with
`swift run -c release PastaBench`.

## Install

1. Download the latest DMG for your Mac from [Releases](https://github.com/chnthkksn/Pasta/releases/latest):
   - `Pasta-x.y.z-apple-silicon.dmg` for M-series Macs
   - `Pasta-x.y.z-intel.dmg` for Intel Macs

   Not sure which you have? Apple menu › About This Mac shows "Chip: Apple M…" or "Processor: Intel…".
2. Open it and drag **Pasta** to **Applications**.
3. The first time, **right-click Pasta → Open** (the app is free and not notarized by Apple, so Gatekeeper asks once).
   Or run: `xattr -dr com.apple.quarantine /Applications/Pasta.app`
4. When asked, allow Pasta in **System Settings › Privacy & Security › Accessibility**. That's what lets it paste for you.
   Without it, Pasta still copies the item and you press <kbd>⌘V</kbd> yourself.
   If Pasta is switched on there but still says it needs access (this happens after updating), open
   **Settings › General** in Pasta and click **Reset**, then switch Pasta on again.

## Keyboard shortcuts

**Global** (change them in Settings › Shortcuts)

| Shortcut | Action |
|---|---|
| <kbd>⇧⌘V</kbd> | Open / close Quick Paste |
| <kbd>⌃⌘C</kbd> | Start / stop sequential paste (collect copies into a queue) |
| <kbd>⌃⌘V</kbd> | Paste next item from the queue |

**Inside Quick Paste**

| Shortcut | Action |
|---|---|
| <kbd>↩</kbd> | Paste |
| <kbd>1</kbd> … <kbd>9</kbd>, <kbd>0</kbd> | Paste one of the last ten items (also <kbd>⌘1</kbd> … <kbd>⌘0</kbd>) |
| <kbd>⌘↩</kbd> | Choose a transform, then paste |
| <kbd>⇧⌘↩</kbd> | Paste with the last transform |
| <kbd>⇧↩</kbd> | Share |
| <kbd>⌥↩</kbd> | Paste as plain text |
| <kbd>⌥⌘↩</kbd> | Copy without pasting |
| <kbd>space</kbd> | Show / hide preview |
| <kbd>→</kbd> / <kbd>←</kbd> | Add to / remove from the sequential paste queue |
| <kbd>⌘←</kbd> / <kbd>⌘→</kbd> or <kbd>⇥</kbd> | Previous / next filter |
| <kbd>↑</kbd> <kbd>↓</kbd> | Move selection (<kbd>⌘↑</kbd>/<kbd>⌘↓</kbd> jump to top/bottom) |
| <kbd>⌘P</kbd> | Pin / unpin |
| <kbd>⌫</kbd> or <kbd>⌘⌫</kbd> | Delete (plain <kbd>⌫</kbd> while the search field is empty) |
| just type | Search (number keys paste only while the search field is empty) |
| <kbd>esc</kbd> | Close |

## Build from source

Requires macOS 14+ and Swift 5.10+ (the Xcode Command Line Tools are enough; full Xcode is not needed).

```sh
git clone https://github.com/chnthkksn/Pasta.git
cd Pasta
swift run PastaChecks      # checks for transforms, search & history storage
swift run -c release PastaBench   # performance benchmark (5000 items)
./scripts/build-app.sh     # → build/<arch>/Pasta.app for this Mac
./scripts/make-dmg.sh      # → build/Pasta-<version>-<apple-silicon|intel>.dmg
open build/$(uname -m)/Pasta.app
```

Set `ARCH=arm64` or `ARCH=x86_64` to build for a specific architecture (cross-compiling works with just the Command Line Tools).
Signing: run `./scripts/create-signing-cert.sh` once to create a free self-signed certificate. Builds then keep a stable identity, so macOS remembers the Accessibility permission across rebuilds; ad-hoc builds lose it every time. Or set `SIGN_IDENTITY="Developer ID Application: …"` to use your own certificate. For releases, export the certificate (`./scripts/create-signing-cert.sh pasta.p12`) and store it base64-encoded in the repo secrets `SIGNING_P12_BASE64` / `SIGNING_P12_PASSWORD`.
`swift scripts/make-icon.swift <dir>` regenerates the icon set.

Releases are built by GitHub Actions: push a tag like `v0.2.0` and the workflow attaches Apple Silicon and Intel DMGs to the release.

## Project layout

```
Sources/PastaCore/     Model, SQLite history store, text transforms, fuzzy search
Sources/PastaChecks/   Dependency-free checks for PastaCore
Sources/PastaBench/    Performance benchmark
Sources/Pasta/         The app
  ClipboardMonitor     Watches NSPasteboard, applies privacy rules
  PanelController      Floating non-activating window + keyboard handling
  PanelView            SwiftUI UI: list, preview, transforms
  AppController        Menu bar item, hotkeys, paste flow, sequential paste
  Paster / HotKeyCenter  Pasteboard writes, ⌘V synthesis, Carbon global hotkeys
```

## Contributing

Issues and pull requests are welcome. Ideas on the roadmap:

- iCloud / local-network sync between Macs
- Saved snippet collections with custom names and per-item shortcuts
- Custom user-defined transforms (regex replace, shell scripts)
- Optional OCR search inside copied images

## License

[MIT](LICENSE). Free for everyone, forever.

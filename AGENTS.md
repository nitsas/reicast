# Reicast — Project Context & Architecture Guide

This document provides essential context, architectural design decisions, security invariants, and technical gotchas for AI coding assistants and developers working on `reicast`.

---

## 1. Project Overview & Components

**Reicast** is a fast, native macOS application launcher, app switcher, live calculator, and system command runner built specifically for corporate/work Macs where security teams block full-featured launchers that monitor the clipboard or hook global keystrokes.

The project is a zero-external-dependency Swift Package (`macOS 13+`) split into two targets:
1. **`ReicastCore`** ([`Sources/ReicastCore/`](Sources/ReicastCore/)): Pure-Swift, unit-tested library containing catalog models, fuzzy/acronym matching, custom aliases, time-decayed frecency learning, unified search ranking, and the recursive-descent math & unit-conversion calculator.
2. **`Reicast`** ([`Sources/Reicast/`](Sources/Reicast/)): Native AppKit/SwiftUI accessory (`LSUIElement`) app implementing the Carbon global hotkey manager, filesystem app scanner, macOS System Settings & system power command providers, floating frosted-glass HUD panel, menu bar item, and Settings window.

---

## 2. Directory Layout & Build System

- [`Package.swift`](Package.swift): SwiftPM manifest (`ReicastCore`, `Reicast`, `ReicastCoreTests`).
- [`VERSION`](VERSION) & [`Sources/ReicastCore/ReicastVersion.swift`](Sources/ReicastCore/ReicastVersion.swift): Single-source version string (enforced in sync by unit tests).
- [`Sources/ReicastCore/`](Sources/ReicastCore/):
  - `Models/CatalogItem.swift`: Pre-normalized item model (`.application`, `.systemSetting`, `.systemCommand`, `.reicastCommand`) with camelCase/whitespace word splitting and acronym extraction.
  - `Search/FuzzyMatcher.swift`: Title, word-prefix, acronym, multi-word prefix, keyword, and gap-penalized subsequence matcher.
  - `Search/UsageStore.swift`: Thread-safe store persisting `aliases.json`, `usage.json`, and `preferences.json` under `~/Library/Application Support/Reicast/`.
  - `Search/SearchEngine.swift`: Combines alias priority, per-query frecency, global frecency, running-app state, fuzzy scores, and live calculator evaluation.
  - `Calculator/CalculatorEngine.swift`: Crash-proof recursive-descent math parser and unit converter.
- [`Sources/Reicast/`](Sources/Reicast/):
  - `main.swift` & `AppCoordinator.swift`: App lifecycle, focus restoration, menu bar `NSStatusItem`, and catalog wiring.
  - `HotKey/HotKeyManager.swift`: Carbon `RegisterEventHotKey` global shortcut handler (`⌘Space` default).
  - `Providers/AppProvider.swift`: Concurrent `.app` bundle scanner, `DispatchSource` directory watchers, `NSWorkspace` live running-app tracker, and `IconCache`.
  - `Providers/SystemSettingsProvider.swift`: Curated `x-apple.systempreferences:` panes + dynamic `/System/Library/ExtensionKit/Extensions/*.appex` discovery.
  - `Providers/SystemCommandProvider.swift`: Native `Lock Screen`, `Sleep`, `Sleep Displays`, `Start Screen Saver`, `Open Trash`, and internal commands.
  - `UI/LauncherPanel.swift`, `UI/LauncherRowViews.swift`, `UI/LauncherViewController.swift`: High-performance pure-AppKit floating HUD, calculator split card, and `⌘L` inline alias bar.
  - `UI/SettingsWindowController.swift`: SwiftUI Settings window (`General`, `Aliases`, `Security & Privacy`).
- [`Tests/ReicastCoreTests/ReicastCoreTests.swift`](Tests/ReicastCoreTests/ReicastCoreTests.swift): Unit tests for calculator, unit conversions, single-char noise filtering, frecency learning, aliases, and version sync.
- [`scripts/generate-icon.swift`](scripts/generate-icon.swift): Renders `AppIcon.icns` programmatically via CoreGraphics/AppKit + `iconutil`.
- [`scripts/build-app.sh`](scripts/build-app.sh) & [`scripts/build-dmg.sh`](scripts/build-dmg.sh): Universal (`arm64` + `x86_64`) release `dist/Reicast.app` bundler (with Mach-O symbol security audit + ad-hoc codesign) and `dist/Reicast-<version>-macOS.dmg` creator.
- [`Casks/reicast.rb`](Casks/reicast.rb): Homebrew Cask definition (`brew tap nitsas/reicast https://github.com/nitsas/reicast && brew install --cask reicast`), automatically updated with the release version and SHA-256 by `release.yml`.
- [`docs/`](docs/): Self-contained static GitHub Pages site (`index.html`, `styles.css`, `favicon.svg`, `.nojekyll`) with an interactive browser preview and client-side `?installed=<version>` update checker banner.
- [`.github/workflows/`](.github/workflows/): `ci.yml` (tests + source & binary security audit), `release.yml` (DMG release + SHA-256 on `v*` tags), `pages.yml` (GitHub Pages deployment).

### Quick Reference

| Task | Command |
|---|---|
| Run unit tests | `make test` *(or `swift test`)* |
| Build release `dist/Reicast.app` + run binary symbol audit | `make audit` *(or `make app`)* |
| Build `dist/Reicast-<version>-macOS.dmg` installer | `make dmg` |
| Build and install to `/Applications/Reicast.app` | `make install` |
| Verify source tree has zero prohibited API strings | `! grep -rnE "NSPasteboard\|CGEventTap\|AXIsProcessTrusted\|addGlobalMonitorForEvents\|IOHIDManager\|URLSession" Sources/` |

---

## 3. Critical Technical, Security & Domain Gotchas

### A. Non-Negotiable Security Invariants (Source & Binary Audit)
- **Zero Clipboard, Keystroke-Hook, TCC, or Network APIs**:
  - Reicast must **never** link or reference `NSPasteboard`, `CGEventTap`, `IOHIDManager`, `AXIsProcessTrusted`, `NSEvent.addGlobalMonitorForEvents`, or `URLSession` (unless explicitly approved by the user along with updating all security docs and audit rules).
  - **Comment/String Gotcha**: `ci.yml` and `release.yml` run a literal `grep -rnE` over `Sources/` for those exact symbol names *before* compiling, and `make audit` checks `nm dist/Reicast.app/Contents/MacOS/Reicast`. **Never write those literal identifier names even inside code comments or UI strings in `Sources/`** (use phrasing like *"macOS pasteboard API"* or *"global event-tap hooks"* instead).
- **Window-Local Key Monitoring Only**:
  - `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` in `LauncherViewController` is safe and permitted (it only sees events delivered to Reicast's own key window), provided it checks `event.window === self.view.window`. Never add a *global* monitor.

### B. Brand & Naming Neutrality
- Do **not** mention third-party commercial launcher brand names anywhere in `README.md`, `docs/`, UI strings, or code comments. Describe Reicast strictly on its own merits.
- Do **not** hardcode release version numbers inside [`README.md`](README.md) (keep version references generic pointing to GitHub Releases).

### C. Floating Panel, Full-Screen Spaces & Hotkey Conflicts
- **Zero-Lag Full-Screen Overlay**:
  - `NSApp.setActivationPolicy(.accessory)` + `LauncherPanel` (`styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView]`, `level = .statusBar`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]`, `animationBehavior = .none`).
  - Do **not** switch `LauncherPanel` to a normal activating `NSWindow`; doing so causes macOS to swipe away from full-screen Spaces when pressing `⌘Space`.
  - `AppCoordinator` captures `previousFrontmostApp` before showing the panel and restores focus on `Esc` dismiss (`hideLauncher(restoreFocus: true)`), while skipping focus restoration when launching/switching to another app (`restoreFocus: false`).
- **Carbon `RegisterEventHotKey` & Spotlight**:
  - `⌘Space` (`kVK_Space = 49`, `cmdKey = 256`) returns `eventHotKeyExistsErr` (`-9878`) if macOS Spotlight still owns `⌘Space`.
  - `HotKeyManager` surfaces `.conflict(displayString:)` in the menu bar and Settings window (with a deep link to `Keyboard` settings) and automatically retries registration when `com.apple.systempreferences` deactivates.

### D. Search Ranking, Frecency & Crash-Proof Calculator
- **Ranking Order (`SearchEngine`)**:
  1. Exact custom alias (`+10,000` — always wins immediately)
  2. Prefix of a custom alias (`750..900`)
  3. Per-query frecency (`UsageStore`: 14-day half-life exponential decay; `+1.0` weight for exact query, `+0.28` weight propagated to shorter prefixes `1..6` chars so typing `"chr"` → Chrome also gently teaches `"c"` and `"ch"`)
  4. Text match (`FuzzyMatcher`: exact title `260` > title prefix `210..245` > word/word-prefix `170..195` > acronym `175..190` > multi-word prefix `168` > substring/subsequence/keywords)
  5. Running app (`+14`) and global frecency tie-breakers.
- **1-Character Noise Guard**: For 1-character queries (`query.count == 1`), `FuzzyMatcher` deliberately rejects interior substring/subsequence matches so `"c"` matches `Chrome` and `Calendar` without matching the interior `'c'` in `Activity Monitor`.
- **Calculator (`CalculatorEngine`)**:
  - Never replace `MathParser` with `NSExpression` — `NSExpression(format:)` throws uncatchable Objective-C `NSInvalidArgumentException` crashes in Swift during live typing of incomplete input like `"12 + "`.
  - `parseRoot(requireOperator: true)` requires at least one operator, function call, radix literal (`0x`/`0b`/`0o`), `%`, or unit conversion so plain app queries (`"c"`, `"e"`, `"pi"`, `"42"`) never trigger calculator rows.
  - Because Reicast has no clipboard access, pressing `↵` or `⇥` on a calculator row inserts `rawAnswer` into the search field for chained calculations.

### E. Zero-Permission System Commands
- **Lock Screen**: Calls `SACLockScreenImmediate` loaded dynamically via `dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)` after a 30ms panel-hide delay (avoids needing Accessibility permissions to synthesize `⌃⌘Q`).
- **Sleep**: Calls `IOPMSleepSystem(IOPMFindPowerManagement(MACH_PORT_NULL))` with `/usr/bin/pmset sleepnow` fallback.

---

## 4. Local Storage & CI / Release Pipeline

- **User Data Directory**: `~/Library/Application Support/Reicast/`
  - `aliases.json`: `{ "<normalizedAlias>": "<itemID>" }`
  - `usage.json`: `{ "queryFrecency": ..., "globalFrecency": ... }`
  - `preferences.json`: `{ "hotKeyCode": 49, "hotKeyModifiers": 256, "showMenuBarIcon": true, "maxResults": 12 }`
- **GitHub Actions (Node.js 24 Requirement)**:
  - All workflow actions must use **Node.js 24** major versions (`actions/checkout@v7`, `softprops/action-gh-release@v3`, `actions/configure-pages@v6`, `actions/upload-pages-artifact@v5`, `actions/deploy-pages@v5`) to avoid GitHub runner Node 20 deprecation warnings.
- **Browser-Delegated Update Check**: `SystemCommandProvider.openUpdateCheckPage()` opens `https://nitsas.github.io/reicast/?installed=<version>` via `NSWorkspace.shared.open`, letting the user's web browser compare against GitHub Releases while keeping `Reicast.app` 100% network-free.
- **Releasing a New Version**:
  1. Update both [`VERSION`](VERSION) and `ReicastVersion.current` in [`Sources/ReicastCore/ReicastVersion.swift`](Sources/ReicastCore/ReicastVersion.swift), and document changes in [`CHANGELOG.md`](CHANGELOG.md).
  2. Run `swift test && make dmg`.
  3. Commit, create an annotated tag `git tag -a vX.Y.Z -m "Reicast X.Y.Z"`, and push `main` + `vX.Y.Z` (`release.yml` builds, audits, attaches `Reicast-X.Y.Z-macOS.dmg` and `SHA256SUMS.txt`, and auto-commits the updated `version` + `sha256` to `Casks/reicast.rb` on `main`).

---

## 5. Change Checklist

- [ ] Swift sources changed → run the `Sources/` prohibited-symbol `grep` check, `swift test`, and `make audit`.
- [ ] Comments or UI text added in `Sources/` → verify none contain the literal substrings `NSPasteboard`, `CGEventTap`, `AXIsProcessTrusted`, `addGlobalMonitorForEvents`, `IOHIDManager`, or `URLSession`.
- [ ] Public docs, UI, or comments updated → verify zero mentions of third-party launcher brand names, and no hardcoded version strings in `README.md`.
- [ ] Version bumped → update `VERSION`, `ReicastVersion.swift`, and `CHANGELOG.md` together (`testVersionMatchesVersionFile` enforces sync).
- [ ] Packaging or release scripts modified → run `make dmg` and `hdiutil verify dist/Reicast-*-macOS.dmg`.
- [ ] `docs/` website modified → update `docs/` on `main`; `pages.yml` deploys it automatically (repository Pages source is "GitHub Actions"; there is no `gh-pages` branch).
- [ ] Architecture, security invariants, or build steps changed → update `AGENTS.md` in the same change.

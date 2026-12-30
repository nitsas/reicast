# Reicast

**Reicast** is a fast, native macOS app launcher, app switcher, calculator, and system command runner — built **without clipboard access, keystroke monitoring, or network connectivity** for corporate/work Macs.

🌐 **Website & Interactive Preview:** [https://nitsas.github.io/reicast/](https://nitsas.github.io/reicast/)<br>
📦 **Releases:** https://github.com/nitsas/reicast/releases

---

## Features

- **Fast App Launcher & Switcher** — Sub-millisecond in-memory search across installed apps with live running indicators (`●`), instant window switching, and inline app quit (`⌘Q`).
- **1-Character Frecency Learning** — Remembers which app you mean even from a 1–2 character query (pick `Google Chrome` once for `c` and it ranks `#1` next time), plus acronym matching (`gc` → `Google Chrome`, `vsc` → `Visual Studio Code`).
- **Custom Aliases (`⌘L`)** — Assign explicit aliases (`c` → `Google Chrome`, `d` → `Displays`) inline with `⌘L` or in Settings (`⌘,`). Aliases always rank `#1`.
- **Live Calculator & Unit Converter** — Arithmetic, percentages (`15% of 240`, `200 + 15%`), powers (`2^10`), functions (`sqrt`, `sin`, `cos`, `ln`, `log`), hex/binary (`0xFF`), and units (`100 km in mi`, `72 f in c`, `2048 mib in gib`).
- **System Settings & Power Commands** — Open panes like `Displays`, `Bluetooth`, `Wi-Fi`, `Sound`, or `Keyboard` directly, and trigger **Lock Screen** or **Sleep** natively without Accessibility permissions.

---

## Quick Start

### Option 1: Direct `.dmg` Download

Download the latest `.dmg` from [**GitHub Releases**](https://github.com/nitsas/reicast/releases/), open it, and drag `Reicast.app` into `Applications`. Run **Check for Updates** inside Reicast anytime to see if a newer release is out.

### Option 2: Homebrew *(easy updates)*

```bash
brew tap nitsas/reicast https://github.com/nitsas/reicast
brew trust nitsas/reicast
brew install --cask reicast
open /Applications/Reicast.app
```

Check for new versions anytime via `brew outdated` / `brew upgrade --cask reicast`.

### Option 3: Build from Source

Requires macOS 13+ with Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/nitsas/reicast.git
cd reicast
make install
open /Applications/Reicast.app
```

### Replace Spotlight (`⌘Space`)

1. Open **System Settings → Keyboard → Keyboard Shortcuts… → Spotlight**.
2. Uncheck **Show Spotlight search** (`⌘Space`).
3. Reicast automatically claims `⌘Space` (or configure `⌥Space` / any custom shortcut in `⌘,` **Reicast Settings**).
4. *(Optional)* Open **Reicast Settings** (`⌘,`) and enable **Launch Reicast at Login**.

---

## Security Architecture (For Cyber Security Review)

Corporate security teams often block full-featured launchers because they bundle clipboard history managers, text-expansion keystroke hooks, Accessibility automation, or cloud/AI telemetry. **Reicast omits all of those capabilities at the source and binary level:**

| Risk Vector | Reicast Behavior | Technical Proof |
| :--- | :--- | :--- |
| **Clipboard Access** | **None** | Zero `NSPasteboard` references in source or binary. Calculator results insert into Reicast's own input field without touching the system clipboard. |
| **Keystroke Monitoring** | **None** | Zero `CGEventTap`, `IOHIDManager`, or `NSEvent.addGlobalMonitorForEvents`. Reicast cannot observe keystrokes typed in other apps. |
| **TCC / Accessibility** | **None required** | Global hotkey (`⌘Space`) uses Apple's Carbon `RegisterEventHotKey` API, which delivers an event *only* when that single registered shortcut is pressed. |
| **Network & Telemetry** | **100% Offline** | Zero `URLSession`, `Network.framework`, sockets, analytics, accounts, or auto-updaters. |
| **Data Storage** | **Local JSON only** | Stores only custom aliases, launch counts, and hotkey preferences in `~/Library/Application Support/Reicast/`. |

### Verify the Binary & Source

Every build runs an automated symbol check (`make audit`). Reviewers can inspect the source and compiled Mach-O binary directly:

```bash
# 1. Verify source tree contains zero prohibited APIs
! grep -rnE "NSPasteboard|CGEventTap|AXIsProcessTrusted|addGlobalMonitorForEvents|IOHIDManager|URLSession" Sources/

# 2. Build release bundle and verify compiled Mach-O symbol table
make audit
```

---

## Shortcuts

| Key | Action |
| :--- | :--- |
| `⌘Space` | Toggle Reicast |
| `↵` | Open / switch to selected item (or chain calculator answer) |
| `⌘1`…`⌘9` | Launch result 1–9 |
| `⌘L` | Set or clear custom alias inline |
| `⌘Q` | Quit highlighted running app |
| `⌘↵` | Reveal highlighted app in Finder |
| `⌘,` | Open Settings & Aliases |
| `⎋` | Dismiss Reicast |

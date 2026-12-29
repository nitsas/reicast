# Changelog

All notable changes to **Reicast** are documented in this file.

## [1.0.0] - 2026-12-29

### Added
- **Fast App Launcher & App Switcher**: In-memory indexing across macOS application directories with real-time workspace running indicators (`●`), window switching, inline app quit (`⌘Q`), and Reveal in Finder (`⌘↵`).
- **1-Character Frecency Learning**: Time-decayed per-query and prefix affinity learning stored locally in `~/Library/Application Support/Reicast/`, plus camelCase and acronym matching (`gc` → `Google Chrome`, `vsc` → `Visual Studio Code`).
- **Custom Aliases**: Inline alias editor (`⌘L`) directly inside the launcher HUD and full alias management table in Settings (`⌘,`).
- **Live Calculator & Unit Converter**: Recursive-descent evaluator supporting arithmetic, percentages (`15% of 240`, `200 + 15%`), powers, factorials, functions (`sqrt`, `sin`, `cos`, `ln`, `log`, `min`, `max`), hex/binary literals (`0xFF`), and unit conversions (`100 km in mi`, `72 f in c`, `2048 mib in gib`).
- **System Settings & System Commands**: Direct deep-linking into macOS System Settings panes (e.g., `Displays`, `Bluetooth`, `Sound`, `Wi-Fi`, `Keyboard`) plus native `Lock Screen`, `Sleep`, `Sleep Displays`, `Start Screen Saver`, and `Open Trash` commands.
- **Enterprise Security Architecture**: Built with zero clipboard access, zero global keystroke hooks, zero Accessibility/Input Monitoring permissions (uses Carbon `RegisterEventHotKey`), and zero network connectivity — enforced automatically via `make audit` and GitHub Actions CI.

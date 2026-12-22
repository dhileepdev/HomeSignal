# HomeSignal

HomeSignal is a local-first network monitor with native SwiftUI and WinUI 3 clients. Each installation probes its own active network and retains its own data. Cross-device sync is not part of V1.

## Project layout

- `Sources/HomeSignal/` — macOS app, direct ICMP probes, and SQLite storage.
- `Sources/HomeSignal/UI/` — system theme and layout tokens.
- `docs/` — brief, stories, platform plan, and integration research.
- `windows/` — Windows client project (WinUI 3/C#).
- `build.sh` — builds and installs the Mac app.

## Mac development

- Build and open: `./build.sh --open`.
- The Mac target is macOS 26+, Swift 6.2+, and SQLite.
- Local data is at `~/Library/Application Support/HomeSignal/network-history.sqlite`.
- Do not run tests unless requested. For UI changes, build the app and inspect the affected page in light and dark appearance.

## Windows development

- Use the .NET SDK and Windows App SDK documented in `windows/README.md`.
- Keep Windows probing semantics and SQLite field meanings aligned with `docs/DATA-CONTRACT.md`.
- Use WinUI 3 controls and Windows system settings; the Windows client should feel native to Windows rather than imitate macOS chrome.

## Design and data rules

- Design rules: `design/DESIGN-SYSTEM.md`. Use tokens; do not introduce arbitrary accent palettes or decorative glass content.
- Samples must include stable sample ID, origin device ID, target ID, timestamp, reachability, and optional round-trip latency.
- A timeout is a failed probe. A gap means no sample was collected. Never convert gaps to packet loss.
- Probe directly from the current device. Never log in to or change router settings.
- Any cross-device sync must be opt-in, versioned, and additive; local collection must work offline.

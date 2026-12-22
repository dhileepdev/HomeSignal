# HomeSignal Design Plan

## Window and menu bar

Keep the HomeSignal mark and name together in the sidebar and the menu bar panel. The native window title identifies the selected page. Use a single row of metrics above the timeline, then compare speeds with the previous seven days. The Devices list opens the selected target’s history.

## Navigation and status

- **Archetype:** Native sidebar window with Dashboard, Probe History, Devices, and Settings, plus a window-style menu bar status panel.
- **Information architecture:** Four flat sidebar destinations. Devices holds probe targets. Probe History summarizes a selected target and time range, aligns latency and throughput records, groups adjacent failed probes, and leaves raw samples collapsed until requested.
- **Command map:** Network menu and toolbar: Probe Now (⌘R). Network menu and Devices toolbar: Add Target (⌘N). Target context menu: Remove Target. View menu: standard sidebar and toolbar commands. App menu: Settings (⌘,).
- **Empty states:** Dashboard shows “Collecting” until first live probe. Probe History distinguishes target timeouts from collection gaps and shows when no speed checks exist in the selected window. Devices offers Add Target. Settings names local storage, retention, and background-with-window-closed collection.
- **Feeling:** Calm and trustworthy. Use macOS controls, system colors, monospaced measurements, and clear text labels for reachability. Never connect charts across failed probes or missing intervals.

## Icon concept

- A central network hub with three endpoints and a restrained cyan pulse, on a deep blue field.

Chosen: connected endpoints and hub with a signal pulse. The mark and horizontal wordmarks live in `Brand/`; the same symbol is used in the macOS Icon Composer layers.

## Windows counterpart

Keep the Mac client in SwiftUI and build a separate native Windows client in WinUI 3/C#. Each installation measures its own active connection and stores its own SQLite history. Keep probe semantics, target fields, retention, and the versioned interchange format in `docs/DATA-CONTRACT.md` aligned. Cross-device sync is a later service and must be opt-in. Do not make either desktop app a LAN server for the other by default.

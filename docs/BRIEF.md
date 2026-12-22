# HomeSignal

A native macOS app that measures the network this Mac is connected to and keeps local latency history.

**Bundle ID:** `com.dhileep.homesignal`

## Replaces

The need to sign in to a router or keep a separate Windows collector running for basic home-network latency history. HomeSignal probes from the Mac itself.

## Main jobs

1. See current reachability and WAN latency from the Mac's active network.
2. Review timestamped latency and failed probes, with gaps identified as times the Mac was asleep or HomeSignal was not running.
3. Manage named hosts to probe and retain measurement history locally.

## Data

- **Measurement:** stable ID, timestamp, target, reachability, and round-trip latency.
- **Target:** stable ID, display name, host or IP, and creation time.

## Shape

Sidebar window with **Dashboard**, **Probe History**, **Devices**, and **Settings**, plus a wider menu bar status panel. Target macOS 26 or later. Probe the discovered local gateway and independent public targets directly from this Mac; run an active download/upload throughput check at startup, hourly, and on demand. Store results in a local SQLite database for 90 days. Probe History summarizes the latest 24 hours by default, with 1-hour and 6-hour filters, and compares speed results with a rolling seven-day median. Collection continues while the app is running and the Mac is awake, including after the main window closes. No account or cloud dependency in V1; later sync can replicate stable, timestamped records across devices.

## System hooks

Use ICMP probes launched by HomeSignal, discover the current default gateway from macOS routing, and probe independent WAN targets. Persist measurements and configured hosts in SQLite under Application Support. Do not depend on router credentials, router statistics, Pingularity, or a Windows machine. Router settings and firmware are never changed.

## Reference

Reachability tools for the direct probe model; HomeSignal adds persistent, timestamped history and target management.

## Look

Use a native macOS layout and system accent. Label successful probes, failed probes, and collection gaps separately. Show local data retention and whether monitoring is active.

## Not in version one

- Monitoring while the app is quit or the Mac is asleep (requires a future background helper).
- Router login, router statistics, firmware changes, or claims that home probes prove the company laptop's exact AVD route.
- Public Internet exposure, accounts, cross-device sync, WhatsApp, or packet-content capture.

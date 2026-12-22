# HomeSignal

HomeSignal is a native home-network monitor. The Mac client probes its own connection and stores results locally. A separate WinUI client is in `windows/`; each install measures its own network and keeps its own history.

## Mac distribution

Run `./tools/package-release.sh --preview` to create a local universal ZIP, SHA-256 checksum and Homebrew cask under `dist/preview/`. For Developer ID signing, notarization, GitHub Releases and Homebrew installation, see [Publishing HomeSignal](docs/RELEASE.md).

## Build

Use Swift 6.2 or later on macOS 26 or later:

```sh
./build.sh --open
```

The script installs `~/Applications/HomeSignal.app`. If `actool` is missing, it installs with the branded ICNS icon.

## Local monitoring

The app discovers the current default gateway and probes it plus independent public DNS targets. Add more hosts or IP addresses from **Devices**. Each target receives one ICMP probe every 10 seconds while HomeSignal is running and the Mac is awake. Closing the main window leaves HomeSignal running in the menu bar; use its status item to check health, probe now, or reopen the window. Quit HomeSignal from its app menu to stop collection.

Probe History summarizes a selected target over 1, 6, or 24 hours with success rate, average and p95 latency, collection gaps, grouped failed-probe episodes, and speed checks. Expand the individual sample section when raw rows are needed.

Download and upload throughput are measured with macOS `networkQuality` at startup and hourly, with a manual **Check Speed Now** action. Results and a rolling seven-day median comparison are stored locally alongside 90 days of throughput history. Throughput checks transfer data to Apple's network-quality test service, so they run less often than the small latency probes.

Measurements are stored in `~/Library/Application Support/HomeSignal/network-history.sqlite`; 90 days are retained. History remains available if the network disconnects or the app restarts. Collection pauses when the app is quit or the Mac sleeps. No router settings are read or changed. The current Mac’s measurements describe its own network path and do not prove the company laptop’s AVD path.

Cross-device sync is not enabled yet. Stable target and sample IDs are stored so a future opt-in sync service can replicate records without moving the local collector off this Mac.

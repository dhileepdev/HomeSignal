# HomeSignal Stories

## M1 — Measure and retain

### S-001 Start local probing
As the user, I see reachability and latency measured from this Mac without configuring a router or remote collector.
Screens: Dashboard
Acceptance:
- [self] The app probes the discovered gateway and three independent WAN targets every ten seconds while open.
- [self] The menu bar status remains available and collection continues when the main window closes; quitting the app stops collection.
- [unit] Healthy, degraded, down, and collecting states reflect recent WAN target responses.
- [manual] A failed target is reported independently and does not alone mean the whole Internet is down.
UX:
- Flow: Open Dashboard -> current network probes begin -> read state and latency -> Probe Now starts a fresh round.
- Surface: Dashboard sidebar page.
- States: collecting “Waiting for first probe”; error explains local storage failure; stale data is not shown as current.
- Words: “WAN Reachability”, “Healthy”, “Degraded”, “Down”, “Collecting”, “Probe Now”.
- Access: action is keyboard reachable; statuses include symbols and text.

### S-002 Persist measurements locally
As the user, I keep timestamped reachability and latency samples on this Mac across app restarts.
Screens: Dashboard, Probe History
Depends: S-001
Acceptance:
- [unit] Each sample has a stable ID, target ID, timestamp, reachability, and optional latency.
- [unit] Samples are stored in SQLite under Application Support and records older than 90 days are pruned.
- [manual] Restarting the app retains prior samples while stale samples do not appear as current health.
UX:
- Flow: Probe round completes -> samples save locally -> dashboard chart updates -> relaunch restores history.
- Surface: Dashboard chart and Probe History sidebar page.
- States: no data says “Waiting for latency samples”; a missed interval is visually separate from a failed probe.
- Words: “Latency History”, “Failed Probe”, “Last Probe”.
- Access: chart announces the sample count; failed probes use a symbol as well as color.

### S-003 Add a network target
As the user, add a named host or IP address to probe.
Screens: Devices, Add Network Target
Acceptance:
- [manual] Add Target validates that name and host are non-empty and rejects duplicate hosts.
- [unit] The target persists in SQLite and is probed at the next round.
- [manual] Remove Target removes that target and its stored samples.
UX:
- Flow: Devices -> Add Target -> enter name and host -> Add Target closes and row appears; Cancel or Escape dismisses.
- Surface: Add Target sheet (one short task before continuing).
- States: empty targets offer “Add Target”; validation error appears in the sheet; target rows show waiting, reachable, or timed out.
- Words: “Devices”, “Add Target”, “Host or IP Address”, “Timed Out”, “Remove Target”.
- Access: Return submits, Escape cancels, and VoiceOver reads the field labels.

### S-004 Read local probe history
As the user, inspect timestamped results and distinguish an unanswered target from a collection gap.
Screens: Probe History, Dashboard
Depends: S-002
Acceptance:
- [manual] History summarizes a selected target over 1, 6, or 24 hours with success rate, mean and p95 latency, and collection gap count.
- [manual] Failed probes are grouped into episodes; individual samples remain available in a collapsed disclosure.
- [manual] Failed probes show “No response”; missing periods are not converted into failures.
- [manual] Dashboard chart draws successful latency segments and marks failed probes separately.
UX:
- Flow: Probe History -> choose target and time window -> scan summary statistics and the aligned timeline -> open a failed episode or expand individual samples.
- Surface: Probe History summary, timeline, throughput table, and optional sample list.
- States: empty periods name the selected range; gaps are unknown, failed samples are explicit, and unavailable targets do not show fabricated values.
- Words: “Probe History”, “Probe Success”, “95th Percentile”, “Collection Gaps”, “Failed Probe Episodes”.
- Access: each row includes status text, time, and target; color is not the only cue.

### S-006 Compare download and upload performance
As the user, compare recent measured throughput with latency and failed probes.
Screens: Dashboard, Probe History, Menu Bar
Depends: S-001
Acceptance:
- [manual] Speed samples include timestamp, download Mbps, upload Mbps, and optional idle RTT.
- [manual] History applies the chosen time range to throughput samples and labels each measurement with its timestamp.
- [manual] Raw probe rows are opt-in through a disclosure instead of the default history layout.
UX:
- Flow: choose a period -> compare success and latency summaries -> inspect download/upload checks from the same period.
- States: explain when a period has no throughput check; never fill missing speed data with zero.
- Access: numeric measurements use monospaced figures and each chart has a text summary.

### S-005 Keep network targets editable
As the user, see the host, latest result, and latency for each target.
Screens: Devices
Depends: S-003
Acceptance:
- [self] Each target row shows its current reachable, timed-out, or no-sample state.
- [unit] A custom target keeps the same ID and history after the app restarts.
- [manual] The default gateway is optional and is discovered from macOS routing without router credentials.
UX:
- Flow: Devices -> review target rows -> Add Target or remove a target from its contextual menu.
- Surface: Devices sidebar page (a place the user returns to).
- States: empty state offers the first target; errors are shown beside the target list.
- Words: “Local Gateway”, “Cloudflare DNS”, “Google DNS”, “Quad9 DNS”.
- Access: target rows expose name, host, latest status, and latency to VoiceOver.

## Later

- Continue collection while HomeSignal is quit or the Mac is asleep (requires a login/background helper).
- Add explicit, opt-in cross-device synchronization with conflict handling and clear data ownership.
- Add local notification delivery and configurable degradation thresholds.
- Add an iPhone companion view.

## Dropped

- Router login and router statistics, Pingularity or Windows collector dependency, cloud accounts by default, packet-content capture, and claims that home probes prove the company laptop's AVD path.

# Local Measurement Contract

Contract version: `1`.

Each installation collects from its own network. Local databases are separate; this contract supports a later explicit sync or export/import path. A missing sample is a collection gap, while a sample with `reachable = false` is a failed probe.

## Target

```json
{
  "id": "wan-cloudflare",
  "name": "Cloudflare DNS",
  "host": "1.1.1.1",
  "createdAt": "2026-12-21T12:00:00Z"
}
```

## Sample

```json
{
  "id": "2c1f...uuid",
  "deviceId": "e48a...uuid",
  "targetId": "wan-cloudflare",
  "observedAt": "2026-12-21T12:00:10Z",
  "reachable": true,
  "latencyMs": 12.4
}
```

`latencyMs` is nullable for a timed-out probe. Timestamps are UTC. Device and sample IDs are stable UUIDs; well-known target IDs are stable strings. Each platform stores the same meanings in SQLite. Future sync must deduplicate by sample ID, preserve device ID, and be opt-in.

## V1 collection rules

- Probe the current default gateway (if discoverable) plus independent WAN targets every 10 seconds while the app is running and the device is awake. On macOS, collection continues after the main window closes because the menu bar app remains running.
- Store active throughput samples separately from ICMP probe samples: timestamp, download Mbps, upload Mbps, and optional idle RTT. On macOS, use the system `networkQuality` tool at startup, hourly, and on demand. Retain 90 days and calculate degradation against a rolling seven-day median.
- A single target timeout is not a confirmed Internet outage.
- Do not read router counters or transmit traffic contents.

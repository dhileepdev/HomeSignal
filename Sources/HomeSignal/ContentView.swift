import Combine
import Foundation
import SwiftUI

enum HomePage: String, CaseIterable, Identifiable {
    case dashboard, incidents, devices, settings
    var id: String { rawValue }
    var title: String { self == .incidents ? "Probe History" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .dashboard: "waveform.path.ecg"
        case .incidents: "clock.arrow.circlepath"
        case .devices: "network"
        case .settings: "gearshape"
        }
    }
}

enum HistoryWindow: String, CaseIterable, Identifiable, Hashable {
    case hour, sixHours, day
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hour: "1 hour"
        case .sixHours: "6 hours"
        case .day: "24 hours"
        }
    }
    var duration: TimeInterval {
        switch self {
        case .hour: 60 * 60
        case .sixHours: 6 * 60 * 60
        case .day: 24 * 60 * 60
        }
    }
}

@MainActor
final class MonitorModel: ObservableObject {
    static let shared = MonitorModel()
    @Published var targets: [ProbeTarget] = []
    @Published var samples: [ProbeSample] = []
    @Published var speedSamples: [SpeedSample] = []
    @Published var message = "Starting local monitor"
    @Published var isProbing = false
    @Published var isSpeedTesting = false
    @Published var lastProbe: Date?
    @Published var error: String?
    @Published var speedError: String?
    private var store: LocalStore?
    private let deviceID: String

    init() {
        if let existingID = UserDefaults.standard.string(forKey: "homesignal.deviceID") {
            deviceID = existingID
        } else {
            let newID = UUID().uuidString
            UserDefaults.standard.set(newID, forKey: "homesignal.deviceID")
            deviceID = newID
        }
        do {
            let database = try LocalStore()
            store = database
            targets = try database.targets()
            if targets.isEmpty {
                for target in Self.defaultTargets() { try database.addTarget(target) }
                targets = try database.targets()
            }
            samples = try Self.loadRecentSamples(from: database, targets: targets)
            speedSamples = try database.speedSamples()
            message = "Monitoring from this Mac"
        } catch {
            self.error = "Unable to open local history: \(error.localizedDescription)"
            message = "Local storage unavailable"
        }
    }

    var primaryWAN: ProbeTarget? {
        targets.first { $0.id == "wan-cloudflare" } ?? targets.first { $0.id.hasPrefix("wan-") }
    }
    var chartSamples: [ProbeSample] {
        guard let id = primaryWAN?.id else { return [] }
        return samples.filter { $0.targetID == id }
    }
    var currentWAN: [String: ProbeSample] {
        Dictionary(targets.filter { $0.id.hasPrefix("wan-") }.compactMap { target in
            samples.last(where: { $0.targetID == target.id }).map { (target.id, $0) }
        }, uniquingKeysWith: { _, newer in newer })
    }
    var health: String {
        guard primaryWAN != nil else { return "Unavailable" }
        let latest = Array(currentWAN.values).filter { Date().timeIntervalSince($0.observedAt) < 30 }
        guard !latest.isEmpty else { return "Collecting" }
        let reachable = latest.filter(\.reachable).count
        if reachable == latest.count { return "Reachable" }
        if reachable == 0 { return "No replies" }
        return "Partial"
    }
    var mainLatency: String {
        guard let id = primaryWAN?.id, let sample = currentWAN[id], Date().timeIntervalSince(sample.observedAt) < 30,
              let value = sample.latencyMS else { return "—" }
        return String(format: "%.1f ms", value)
    }

    func start() async {
        await probeNow()
        await checkSpeedNow()
        var nextSpeedTest = Date().addingTimeInterval(60 * 60)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled {
                await probeNow()
                if Date() >= nextSpeedTest {
                    await checkSpeedNow()
                    nextSpeedTest = Date().addingTimeInterval(60 * 60)
                }
            }
        }
    }

    var latestSpeed: SpeedSample? { speedSamples.last }
    var downloadSpeedText: String { latestSpeed.map { Self.speedText($0.downloadMbps) } ?? "Waiting" }
    var uploadSpeedText: String { latestSpeed.map { Self.speedText($0.uploadMbps) } ?? "Waiting" }

    var speedWarning: String? {
        guard let latestSpeed, Date().timeIntervalSince(latestSpeed.observedAt) < 75 * 60 else { return nil }
        switch (isSpeedDegraded(for: \.downloadMbps), isSpeedDegraded(for: \.uploadMbps)) {
        case (true, true): return "Download and upload speeds are over 25% below their 7-day medians."
        case (true, false): return "Download speed is over 25% below its 7-day median."
        case (false, true): return "Upload speed is over 25% below its 7-day median."
        default: return nil
        }
    }

    func speedChangeText(for keyPath: KeyPath<SpeedSample, Double>) -> String {
        guard let latestSpeed, let baseline = speedBaseline(for: keyPath) else { return "Building 7-day baseline" }
        let current = latestSpeed[keyPath: keyPath]
        let change = (current - baseline) / baseline * 100
        return "\(change >= 0 ? "+" : "")\(change.rounded())% vs 7-day median"
    }

    func isSpeedDegraded(for keyPath: KeyPath<SpeedSample, Double>) -> Bool {
        guard let latestSpeed, let baseline = speedBaseline(for: keyPath) else { return false }
        return latestSpeed[keyPath: keyPath] < baseline * 0.75
    }

    private func speedBaseline(for keyPath: KeyPath<SpeedSample, Double>) -> Double? {
        let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let baselineValues = speedSamples.dropLast().filter { $0.observedAt >= cutoff }.map { $0[keyPath: keyPath] }.sorted()
        guard !baselineValues.isEmpty else { return nil }
        let middle = baselineValues.count / 2
        let baseline = (baselineValues[middle] + baselineValues[(baselineValues.count - 1) / 2]) / 2
        return baseline > 0 ? baseline : nil
    }

    func checkSpeedNow() async {
        guard !isSpeedTesting else { return }
        isSpeedTesting = true
        defer { isSpeedTesting = false }
        let result = await Task.detached(priority: .utility) { Self.runNetworkQuality() }.value
        do {
            guard let result else { throw StoreError("Apple's networkQuality test did not return throughput results.") }
            try store?.save(result)
            speedSamples = (try store?.speedSamples()) ?? speedSamples
            speedError = nil
        } catch {
            speedError = "Speed check unavailable: \(error.localizedDescription)"
        }
    }

    func probeNow() async {
        guard let store, !targets.isEmpty else { return }
        isProbing = true
        defer { isProbing = false }
        let configured = targets
        let round = await withTaskGroup(of: ProbeSample.self, returning: [ProbeSample].self) { group in
            for target in configured {
                let deviceID = self.deviceID
                group.addTask { Self.ping(target, deviceID: deviceID) }
            }
            var result: [ProbeSample] = []
            for await sample in group { result.append(sample) }
            return result
        }
        do {
            for sample in round { try store.save(sample) }
            samples = try Self.loadRecentSamples(from: store, targets: targets)
            lastProbe = Date()
            message = "Probing this network every 10 seconds"
            error = nil
        } catch {
            self.error = "Unable to save local history: \(error.localizedDescription)"
        }
    }

    func addTarget(name: String, host: String) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanHost.isEmpty, !cleanHost.contains(where: \.isWhitespace), cleanHost.count < 254 else {
            throw StoreError("Enter a name and a valid host or IP address.")
        }
        guard !targets.contains(where: { $0.host.caseInsensitiveCompare(cleanHost) == .orderedSame }) else {
            throw StoreError("That host is already monitored.")
        }
        let target = ProbeTarget(id: UUID().uuidString, name: cleanName, host: cleanHost, createdAt: Date())
        try store?.addTarget(target)
        targets = (try store?.targets()) ?? targets
        Task { await probeNow() }
    }

    func removeTarget(_ target: ProbeTarget) {
        do {
            try store?.removeTarget(target.id)
            targets = (try store?.targets()) ?? targets
            if let store { samples = (try? Self.loadRecentSamples(from: store, targets: targets)) ?? samples }
        } catch {
            self.error = "Unable to remove target: \(error.localizedDescription)"
        }
    }

    nonisolated private static func ping(_ target: ProbeTarget, deviceID: String) -> ProbeSample {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-n", "-c", "1", "-W", "1500", target.host]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let started = Date()
        var reachable = false
        var latency: Double?
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self)
            reachable = process.terminationStatus == 0
            if let range = text.range(of: #"time[=<]([0-9.]+)\s*ms"#, options: .regularExpression) {
                let match = String(text[range])
                latency = Double(match.filter { $0.isNumber || $0 == "." })
                if match.contains("<"), latency == 0 { latency = 0.1 }
            }
        } catch { reachable = false }
        return ProbeSample(id: UUID().uuidString, deviceID: deviceID, targetID: target.id, observedAt: started, latencyMS: latency, reachable: reachable)
    }

    nonisolated private static func runNetworkQuality() -> SpeedSample? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        process.arguments = ["-c", "-M", "20"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            guard process.terminationStatus == 0,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let downloadBPS = json["dl_throughput"] as? Double,
                  let uploadBPS = json["ul_throughput"] as? Double else { return nil }
            return SpeedSample(id: UUID().uuidString, observedAt: Date(), downloadMbps: downloadBPS / 1_000_000,
                               uploadMbps: uploadBPS / 1_000_000, idleLatencyMS: json["base_rtt"] as? Double)
        } catch { return nil }
    }

    nonisolated private static func speedText(_ mbps: Double) -> String {
        mbps >= 1000 ? String(format: "%.2f Gbps", mbps / 1000) : String(format: "%.1f Mbps", mbps)
    }

    private static func loadRecentSamples(from store: LocalStore, targets: [ProbeTarget]) throws -> [ProbeSample] {
        try targets.flatMap { try store.samples(targetID: $0.id, limit: 8_640) }.sorted { $0.observedAt < $1.observedAt }
    }

    private static func defaultTargets() -> [ProbeTarget] {
        var result: [ProbeTarget] = []
        if let gateway = defaultGateway() {
            result.append(ProbeTarget(id: "gateway-\(gateway)", name: "Local gateway", host: gateway, createdAt: Date()))
        }
        result += [
            ProbeTarget(id: "wan-cloudflare", name: "Cloudflare DNS", host: "1.1.1.1", createdAt: Date()),
            ProbeTarget(id: "wan-google", name: "Google DNS", host: "8.8.8.8", createdAt: Date()),
            ProbeTarget(id: "wan-quad9", name: "Quad9 DNS", host: "9.9.9.9", createdAt: Date())
        ]
        return result
    }

    private static func defaultGateway() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/route")
        process.arguments = ["-n", "get", "default"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run(); process.waitUntilExit()
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return text.split(separator: "\n").first(where: { $0.contains("gateway:") })?
                .split(whereSeparator: \.isWhitespace).last.map(String.init)
        } catch { return nil }
    }
}

struct ContentView: View {
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @StateObject private var monitor = MonitorModel.shared
    @StateObject private var navigation = NavigationState.shared

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                BrandLockup(logoSize: 25, compact: true)
                    .padding(.horizontal, Space.group)
                    .padding(.top, Space.group)
                    .padding(.bottom, Space.row)
                List(HomePage.allCases, selection: $navigation.page) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: Layout.sidebarMinimum, ideal: Layout.sidebarIdeal)
        } detail: {
            Group {
                switch navigation.page ?? .dashboard {
                case .dashboard: dashboard
                case .incidents: incidentList
                case .devices: devices
                case .settings: settings
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle((navigation.page ?? .dashboard).title)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if navigation.page == .devices {
                        Button("Add Target", systemImage: "plus") { navigation.showingAddTarget = true }
                            .help("Add a host to monitor (Command-N)")
                    }
                    Button("Probe Now", systemImage: "arrow.clockwise") { Task { await monitor.probeNow() } }
                        .disabled(monitor.isProbing)
                        .help("Measure the current network now (Command-R)")
                }
            }
        }
        .sheet(isPresented: $navigation.showingAddTarget) {
            AddTargetSheet { name, host in try monitor.addTarget(name: name, host: host) }
        }
        .confirmationDialog("Remove Target?", isPresented: $navigation.showingRemoveConfirmation, titleVisibility: .visible) {
            Button("Remove Target and History", role: .destructive) {
                if let target = navigation.targetToRemove {
                    monitor.removeTarget(target)
                    navigation.historyTargetID = selectedHistoryTarget?.id ?? ""
                }
                navigation.targetToRemove = nil
            }
            Button("Cancel", role: .cancel) { navigation.targetToRemove = nil }
        } message: {
            Text("This removes the target and its stored samples from this Mac.")
        }
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                VStack(alignment: .leading, spacing: Space.tight) {
                    Text("Network health").font(.title2.weight(.semibold))
                    HStack(spacing: Space.related) {
                        Text(monitor.message)
                        if let lastProbe = monitor.lastProbe {
                            Text("·")
                            Text("Updated \(lastProbe.formatted(date: .omitted, time: .shortened))")
                                .monospacedDigit()
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                if let error = monitor.error {
                    InlineNotice(message: error, symbol: "exclamationmark.triangle")
                }

                HStack(spacing: 0) {
                    MetricReading(title: "Internet", value: monitor.health, status: true)
                    metricDivider
                    MetricReading(title: "WAN latency", value: monitor.mainLatency)
                    metricDivider
                    MetricReading(title: "Last download", value: monitor.downloadSpeedText)
                    metricDivider
                    MetricReading(title: "Last upload", value: monitor.uploadSpeedText)
                }
                .padding(.vertical, Space.row)
                .accessibilityElement(children: .contain)

                if let warning = monitor.speedWarning {
                    InlineNotice(message: warning, symbol: "speedometer")
                }

                VStack(alignment: .leading, spacing: Space.row) {
                    SectionHeading(title: "Latency", detail: monitor.primaryWAN.map { "\($0.name) · last 2 hours" } ?? "No internet target configured")
                    LatencyChart(samples: monitor.chartSamples, duration: 2 * 60 * 60)
                        .frame(height: Layout.chartHeight)
                    Text("Red dots show unanswered probes. Orange dots exceed the scale. Blank intervals have no measurements.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: Space.row) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Speed compared with the past week").font(.headline)
                        Spacer()
                        Button(monitor.isSpeedTesting ? "Checking…" : "Check now", systemImage: "speedometer") {
                            Task { await monitor.checkSpeedNow() }
                        }
                        .disabled(monitor.isSpeedTesting)
                    }
                    if let latest = monitor.latestSpeed {
                        HStack(alignment: .top, spacing: Space.section) {
                            SpeedReading(title: "Download", change: monitor.speedChangeText(for: \.downloadMbps),
                                         degraded: monitor.isSpeedDegraded(for: \.downloadMbps))
                            SpeedReading(title: "Upload", change: monitor.speedChangeText(for: \.uploadMbps),
                                         degraded: monitor.isSpeedDegraded(for: \.uploadMbps))
                        }
                        Text("Measured \(latest.observedAt.formatted(date: .abbreviated, time: .shortened)) · checks run hourly")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if monitor.isSpeedTesting {
                        Label("Speed check running", systemImage: "speedometer")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("The first speed check has not completed yet.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if let speedError = monitor.speedError {
                        InlineNotice(message: speedError, symbol: "exclamationmark.triangle")
                    }
                }

                VStack(alignment: .leading, spacing: Space.row) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Monitored targets").font(.headline)
                        Spacer()
                        Button("Manage", systemImage: "chevron.right") { navigation.page = .devices }
                            .labelStyle(.titleAndIcon)
                    }
                    if monitor.targets.isEmpty {
                        ContentUnavailableView("No targets", systemImage: "network",
                            description: Text("Add a host or IP address to begin monitoring."))
                    } else {
                        ForEach(monitor.targets.prefix(4)) { target in
                            TargetSummaryRow(target: target, latest: monitor.samples.last(where: { $0.targetID == target.id }))
                        }
                    }
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .padding(Space.window)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metricDivider: some View {
        Rectangle().fill(.quaternary).frame(width: 1, height: 42).padding(.horizontal, Space.row)
    }

    private var incidentList: some View {
        let target = selectedHistoryTarget
        let probes = historySamples
        let summary = ProbeSummary(samples: probes)
        let incidents = failureEpisodes(probes)
        let cutoff = historyCutoff
        let speeds = monitor.speedSamples.filter { $0.observedAt >= cutoff }

        return ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                if target == nil {
                    ContentUnavailableView {
                        Label("No targets yet", systemImage: "network")
                    } description: {
                        Text("Add a host or IP address to begin collecting reachability and latency history.")
                    } actions: {
                        Button("Add Network Target") { navigation.showingAddTarget = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 360)
                } else {
                    HStack(spacing: Space.group) {
                        Picker("Target", selection: $navigation.historyTargetID) {
                            ForEach(monitor.targets) { item in Text(item.name).tag(item.id) }
                        }
                        .frame(maxWidth: 260)
                        Picker("Time range", selection: $navigation.historyWindow) {
                            ForEach(HistoryWindow.allCases) { window in Text(window.title).tag(window) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 300)
                        Spacer(minLength: 0)
                    }

                    Text("Measurements from this Mac · a failed probe means the selected target did not answer.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let error = monitor.error { InlineNotice(message: error, symbol: "exclamationmark.triangle") }

                    HStack(spacing: Space.row) {
                        HistoryMetric(title: "Successful probes", value: summary.successRate,
                                      note: "\(summary.successes) of \(summary.total)", emphasis: summary.failureCount > 0)
                        HistoryMetric(title: "Mean latency", value: summary.meanLatency, note: "answered probes")
                        HistoryMetric(title: "95th percentile", value: summary.p95Latency, note: "95% at or below")
                        HistoryMetric(title: "Collection gaps", value: "\(summary.gapCount)",
                                      note: "over 25 seconds", emphasis: summary.gapCount > 0)
                    }
                    .padding(.vertical, Space.related)

                    if let latest = probes.last, Date().timeIntervalSince(latest.observedAt) > 25 {
                        InlineNotice(message: "History is stale · last sample \(latest.observedAt.formatted(date: .abbreviated, time: .standard))",
                                     symbol: "clock.arrow.circlepath")
                    }

                    VStack(alignment: .leading, spacing: Space.row) {
                        HStack(alignment: .firstTextBaseline) {
                            SectionHeading(title: "Latency timeline", detail: target.map { "\($0.name) · \($0.host)" } ?? "No monitored target")
                            Spacer(minLength: Space.group)
                            Text("\(probes.count) samples · \(summary.latencyRange)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        LatencyChart(samples: probes, duration: navigation.historyWindow.duration)
                            .frame(height: Layout.chartHeight)
                            .accessibilityLabel("Latency timeline for \(target?.name ?? "selected target") over the last \(navigation.historyWindow.title)")
                        if probes.isEmpty {
                            Text(monitor.samples.contains(where: { $0.targetID == target?.id })
                                ? "No samples in this range. Choose a wider range to see older measurements."
                                : "The first probes are starting. Measurements will appear here shortly.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: Space.related) {
                            Label("Failed probe", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                            Text("Orange dots exceed the scale. Blank intervals have no measurements.").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }

                    VStack(alignment: .leading, spacing: Space.row) {
                        SectionHeading(title: "Unanswered probes · \(summary.failureCount)", detail: "Consecutive failures up to 25 seconds apart are grouped.")
                        if incidents.isEmpty {
                            Text("No failed probes in this period.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            DisclosureGroup("Show all \(incidents.count) episodes") {
                                ForEach(incidents) { episode in
                                    HStack(spacing: Space.row) {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                        VStack(alignment: .leading, spacing: Space.tight) {
                                            Text(episode.start.formatted(date: .abbreviated, time: .standard))
                                                .font(.callout.weight(.medium))
                                            Text(episode.end == episode.start
                                                ? "One unanswered probe"
                                                : "Last failure \(episode.end.formatted(date: .omitted, time: .standard))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text("\(episode.count) \(episode.count == 1 ? "probe" : "probes")")
                                            .font(.callout.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, Space.related)
                                    .overlay(alignment: .bottom) { Rectangle().fill(.quaternary).frame(height: 1) }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: Space.row) {
                        HStack {
                            SectionHeading(title: "Download and upload checks", detail: "This Mac’s connection · all targets share these results")
                            Spacer()
                            Button(monitor.isSpeedTesting ? "Checking…" : "Check now", systemImage: "speedometer") {
                                Task { await monitor.checkSpeedNow() }
                            }
                            .disabled(monitor.isSpeedTesting)
                        }
                        if speeds.isEmpty {
                            Text(monitor.isSpeedTesting
                                ? "Speed check running…"
                                : "No speed checks in this period. Run one now to add a measurement.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: Space.row) {
                                Text("Time").frame(maxWidth: .infinity, alignment: .leading)
                                Text("Download").frame(width: 110, alignment: .trailing)
                                Text("Upload").frame(width: 110, alignment: .trailing)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, Space.tight)
                            ForEach(speeds.reversed()) { speed in
                                HStack(spacing: Space.row) {
                                    Text(speed.observedAt.formatted(date: .abbreviated, time: .shortened))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .foregroundStyle(.secondary)
                                    Text("\(speed.downloadMbps, specifier: "%.1f") Mbps")
                                        .frame(width: 110, alignment: .trailing)
                                    Text("\(speed.uploadMbps, specifier: "%.1f") Mbps")
                                        .frame(width: 110, alignment: .trailing)
                                }
                                .font(.callout.monospacedDigit())
                                .padding(.vertical, Space.related)
                                .overlay(alignment: .bottom) { Rectangle().fill(.quaternary).frame(height: 1) }
                            }
                        }
                        if let error = monitor.speedError { InlineNotice(message: error, symbol: "exclamationmark.triangle") }
                    }

                    DisclosureGroup("Individual probes · \(probes.count)") {
                        LazyVStack(spacing: 0) {
                            ForEach(probes.reversed()) { sample in
                                SampleRow(sample: sample, target: target)
                                    .padding(.vertical, Space.related)
                                    .overlay(alignment: .bottom) { Rectangle().fill(.quaternary).frame(height: 1) }
                            }
                        }
                    }
                    .font(.callout.weight(.medium))
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .padding(Space.window)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var selectedHistoryTarget: ProbeTarget? {
        monitor.targets.first(where: { $0.id == navigation.historyTargetID }) ??
            monitor.targets.first(where: { $0.id == "wan-cloudflare" }) ?? monitor.targets.first
    }

    private var historyCutoff: Date { Date().addingTimeInterval(-navigation.historyWindow.duration) }
    private var historySamples: [ProbeSample] {
        guard let target = selectedHistoryTarget else { return [] }
        let cutoff = historyCutoff
        return monitor.samples.filter { $0.targetID == target.id && $0.observedAt >= cutoff }
    }

    private func failureEpisodes(_ samples: [ProbeSample]) -> [ProbeEpisode] {
        var episodes: [ProbeEpisode] = []
        var current: [ProbeSample] = []
        func finish() {
            guard let first = current.first, let last = current.last else { return }
            episodes.append(ProbeEpisode(id: first.id, start: first.observedAt, end: last.observedAt, count: current.count))
            current.removeAll(keepingCapacity: true)
        }
        for sample in samples {
            guard !sample.reachable else { finish(); continue }
            if let last = current.last, sample.observedAt.timeIntervalSince(last.observedAt) > 25 { finish() }
            current.append(sample)
        }
        finish()
        return episodes.reversed()
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            Text("This Mac checks each target about every 10 seconds. Select a target to view its history.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if monitor.targets.isEmpty {
                ContentUnavailableView {
                    Label("No targets", systemImage: "network")
                } description: {
                    Text("Add a host or IP address to start measuring its reachability and latency.")
                } actions: {
                    Button("Add target", systemImage: "plus") { navigation.showingAddTarget = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(monitor.targets) { target in
                        Button {
                            navigation.historyTargetID = target.id
                            navigation.page = .incidents
                        } label: {
                            HStack {
                                TargetSummaryRow(target: target, latest: monitor.samples.last(where: { $0.targetID == target.id }))
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove Target…", role: .destructive) {
                                    navigation.targetToRemove = target
                                    navigation.showingRemoveConfirmation = true
                                }
                            }
                            .listRowSeparator(.visible)
                            .listRowInsets(EdgeInsets(top: 0, leading: Space.row, bottom: 0, trailing: Space.row))
                        }
                }
                .listStyle(.plain)
            }
            Text("HomeSignal sends one ICMP echo per target. It does not log in to or change the router.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 1120, maxHeight: .infinity, alignment: .topLeading)
        .padding(Space.window)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var settings: some View {
        Form {
            Section("Menu bar") {
                Toggle("Show HomeSignal in the menu bar", isOn: $showMenuBarIcon)
                Text("Click the HomeSignal icon for live readings and quick actions. You can also use the Network menu while HomeSignal is active.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("Monitoring") {
                LabeledContent("Probe interval", value: "10 seconds")
                LabeledContent("Speed check", value: "Hourly")
                LabeledContent("History retention", value: "90 days")
                Text("Collection continues while HomeSignal is running and the Mac is awake. It pauses when the app is quit or the Mac sleeps.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Local data") {
                LabeledContent("Storage", value: "This Mac · Application Support/HomeSignal")
                Text("Measurements and target addresses are stored locally in SQLite. No router credentials or packet contents are collected.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Current connection") {
                LabeledContent("Internet", value: monitor.health)
                LabeledContent("WAN latency", value: monitor.mainLatency)
                LabeledContent("Last probe", value: monitor.lastProbe?.formatted(date: .abbreviated, time: .standard) ?? "No probe yet")
                if let error = monitor.error {
                    InlineNotice(message: error, symbol: "exclamationmark.triangle")
                }
                if let error = monitor.speedError {
                    InlineNotice(message: error, symbol: "exclamationmark.triangle")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: Layout.settingsMaximumWidth, alignment: .topLeading)
        .padding(.top, Space.row)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, Space.window)
    }

}

@MainActor
final class NavigationState: ObservableObject {
    static let shared = NavigationState()
    @Published var page: HomePage? = .dashboard
    @Published var showingAddTarget = false
    @Published var showingRemoveConfirmation = false
    @Published var targetToRemove: ProbeTarget?
    @Published var historyWindow: HistoryWindow = .day
    @Published var historyTargetID = "wan-cloudflare"
}

private struct AddTargetSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = AddTargetForm()
    let save: (String, String) throws -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            Text("Add Network Target").font(.headline)
            Form {
                TextField("Name", text: $form.name, prompt: Text("Home gateway"))
                TextField("Host or IP address", text: $form.host, prompt: Text("example.com"))
            }
            Text("Choose a device that replies to ping. Some devices block ping even when online.")
                .font(.callout).foregroundStyle(.secondary)
            if let error = form.error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Target") {
                    do { try save(form.name, form.host); dismiss() }
                    catch { form.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(form.name.trimmingCharacters(in: .whitespaces).isEmpty || form.host.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }.padding(Space.window).frame(width: Layout.addTargetSheetWidth)
    }
}

@MainActor
private final class AddTargetForm: ObservableObject {
    @Published var name = ""
    @Published var host = ""
    @Published var error: String?
}

private struct MetricReading: View {
    let title: String
    let value: String
    var status = false

    private var statusColor: Color {
        switch value {
        case "Reachable": .green
        case "No replies": .red
        case "Partial": .orange
        default: .primary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.medium).monospacedDigit())
                .foregroundStyle(status ? statusColor : Color.primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct HistoryMetric: View {
    let title: String
    let value: String
    let note: String
    var emphasis = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.medium).monospacedDigit())
                .foregroundStyle(emphasis ? Color.orange : Color.primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct SectionHeading: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(title).font(.headline)
            if let detail {
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct InlineNotice: View {
    let message: String
    let symbol: String

    var body: some View {
        Label(message, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(message)
    }
}

private struct SpeedReading: View {
    let title: String
    let change: String
    let degraded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(change)
                .font(.body.monospacedDigit())
                .foregroundStyle(degraded ? Color.orange : Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TargetSummaryRow: View {
    let target: ProbeTarget
    let latest: ProbeSample?

    private var isCurrent: Bool { latest.map { Date().timeIntervalSince($0.observedAt) < 30 } ?? false }
    private var status: String {
        guard let latest else { return "Waiting for first probe" }
        guard isCurrent else { return "Stale · last checked \(latest.observedAt.formatted(date: .omitted, time: .shortened))" }
        return "\(latest.reachable ? "Reachable" : "Timed out") · \(latest.observedAt.formatted(date: .omitted, time: .shortened))"
    }
    private var symbol: String {
        guard let latest, isCurrent else { return "clock" }
        return latest.reachable ? "checkmark.circle.fill" : "xmark.circle.fill"
    }
    private var statusColor: Color {
        guard let latest, isCurrent else { return .secondary }
        return latest.reachable ? .green : .red
    }
    private var latency: String {
        guard let latest, isCurrent else { return "—" }
        return latest.latencyMS.map { String(format: "%.1f ms", $0) } ?? (latest.reachable ? "—" : "Timeout")
    }

    var body: some View {
        HStack(spacing: Space.row) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(statusColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.tight) {
                Text(target.name).font(.body.weight(.medium))
                Text(target.host).font(.caption.monospaced()).foregroundStyle(.secondary)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.group)
            Text(latency)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.vertical, Space.related)
        .accessibilityElement(children: .combine)
    }
}

private struct ProbeEpisode: Identifiable {
    let id: String
    let start: Date
    let end: Date
    let count: Int
}

private struct SampleRow: View {
    let sample: ProbeSample
    let target: ProbeTarget?
    var body: some View {
        HStack {
            Image(systemName: sample.reachable ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(sample.reachable ? .green : .red)
            VStack(alignment: .leading) {
                Text(target?.name ?? "Removed target")
                Text(sample.observedAt.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(sample.latencyMS.map { String(format: "%.1f ms", $0) } ?? "No response").font(.callout.monospacedDigit())
        }
    }
}

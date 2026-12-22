import AppKit
import SwiftUI

@main
struct HomeSignalApp: App {
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @Environment(\.openWindow) private var openWindow

    private func show(_ page: HomePage) {
        NavigationState.shared.page = page
        openWindow(id: "main")
        NSApp.activate()
    }

    init() {
        // Keep collection alive after the main window closes. The menu bar
        // scene remains available until the user quits HomeSignal.
        Task { await MonitorModel.shared.start() }
    }

    var body: some Scene {
        Window("HomeSignal", id: "main") {
            ContentView()
                .themed()
                .frame(minWidth: Layout.windowMinimumWidth, minHeight: Layout.windowMinimumHeight)
        }
        .defaultSize(width: 1120, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandMenu("Network") {
                Button("Probe Now") { Task { await MonitorModel.shared.probeNow() } }
                    .keyboardShortcut("r")
                Button("Check Speed") { Task { await MonitorModel.shared.checkSpeedNow() } }
                Divider()
                ForEach(HomePage.allCases) { page in
                    Button(page.title) { show(page) }
                }
                Divider()
                Toggle("Show HomeSignal in Menu Bar", isOn: $showMenuBarIcon)
                Button("Add Target") {
                    show(.devices)
                    NavigationState.shared.showingAddTarget = true
                }
                .keyboardShortcut("n")
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings") { show(.settings) }
                    .keyboardShortcut(",")
            }
        }

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarStatusMenu()
        } label: {
            MenuBarStatusLabel()
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarStatusLabel: View {
    @ObservedObject private var monitor = MonitorModel.shared

    // MenuBarExtra gets one image at its final logical size, including the badge.
    private static func icon(_ color: NSColor) -> NSImage {
        guard let logo = BrandLockup.logo else {
            return NSImage(systemSymbolName: "network", accessibilityDescription: "HomeSignal")!
        }
        return NSImage(size: NSSize(width: 22, height: 18), flipped: false) { rect in
            logo.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 15, y: 0, width: 7, height: 7)).fill()
            return true
        }
    }

    private static let connected = icon(.systemGreen)
    private static let warning = icon(.systemOrange)
    private static let offline = icon(.systemRed)
    private static let waiting = icon(.systemGray)

    private var image: NSImage {
        switch monitor.health {
        case "Reachable": monitor.speedWarning == nil ? Self.connected : Self.warning
        case "No replies": Self.offline
        case "Partial": Self.warning
        default: Self.waiting
        }
    }

    var body: some View {
        Image(nsImage: image)
            .renderingMode(.original)
            .accessibilityLabel("HomeSignal, \(monitor.health)")
            .help("HomeSignal · \(monitor.health)")
    }
}

private struct MenuBarStatusMenu: View {
    @ObservedObject private var monitor = MonitorModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                MetricTile(title: "Latency", value: monitor.mainLatency, symbol: "timer")
                MetricTile(title: "Last probe", value: lastProbeText, symbol: "clock")
                MetricTile(title: "Download", value: monitor.downloadSpeedText, symbol: "arrow.down")
                MetricTile(title: "Upload", value: monitor.uploadSpeedText, symbol: "arrow.up")
            }

            if let latest = monitor.latestSpeed {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    HStack {
                        trendLabel("Download", keyPath: \.downloadMbps, symbol: "arrow.down")
                        Spacer(minLength: 12)
                        trendLabel("Upload", keyPath: \.uploadMbps, symbol: "arrow.up")
                    }
                    Text("Checked \(latest.observedAt.formatted(date: .abbreviated, time: .shortened)) · next check hourly")
                        .font(.caption).foregroundStyle(.secondary)
                }

            }

            if let warning = monitor.speedWarning {
                Label(warning, systemImage: "speedometer")
                    .font(.callout).foregroundStyle(.orange)
            }
            if let error = monitor.error ?? monitor.speedError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await monitor.probeNow() }
                } label: {
                    Label("Probe", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .disabled(monitor.isProbing)
                .buttonStyle(.bordered)

                Button {
                    Task { await monitor.checkSpeedNow() }
                } label: {
                    Label(monitor.isSpeedTesting ? "Checking…" : "Check Speed", systemImage: "speedometer")
                        .frame(maxWidth: .infinity)
                }
                .disabled(monitor.isSpeedTesting)
                .buttonStyle(.borderedProminent)
            }

            Divider()
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    destination(.dashboard)
                    destination(.incidents)
                }
                GridRow {
                    destination(.devices)
                    destination(.settings)
                }
            }
            Divider()
            Button("Quit HomeSignal", systemImage: "power", role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(18)
        .frame(width: 404, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func destination(_ page: HomePage) -> some View {
        Button {
            NavigationState.shared.page = page
            openWindow(id: "main")
            NSApp.activate()
        } label: {
            Label(page.title, systemImage: page.symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandLockup(logoSize: 28)
            Spacer()
            Label(monitor.health, systemImage: statusSymbol)
                .font(.headline)
                .foregroundStyle(statusColor)
        }
    }

    private func trendLabel(_ title: String, keyPath: KeyPath<SpeedSample, Double>, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(monitor.speedChangeText(for: keyPath)).font(.caption.weight(.medium))
                    .foregroundStyle(monitor.isSpeedDegraded(for: keyPath) ? Color.orange : Color.primary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    private var statusSymbol: String {
        switch monitor.health {
        case "Reachable": "checkmark.circle.fill"
        case "No replies": "exclamationmark.triangle.fill"
        case "Partial": "waveform.path"
        default: "clock"
        }
    }

    private var lastProbeText: String {
        monitor.lastProbe?.formatted(date: .omitted, time: .shortened) ?? "Waiting…"
    }

    private var statusColor: Color {
        switch monitor.health {
        case "Reachable": monitor.speedWarning == nil ? .green : .orange
        case "No replies": .red
        case "Partial": .orange
        default: .secondary
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

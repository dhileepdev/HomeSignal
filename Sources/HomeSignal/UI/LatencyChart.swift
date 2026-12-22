import SwiftUI

struct LatencyChart: View {
    let samples: [ProbeSample]
    let duration: TimeInterval

    private let now: Date
    private let step: Double
    private let accessibilitySummary: String
    private var scaleMaximum: Double { step * 4 }

    init(samples: [ProbeSample], duration: TimeInterval) {
        let end = Date()
        let start = end.addingTimeInterval(-duration)
        let visible = samples.filter { $0.observedAt >= start && $0.observedAt <= end }
        let summary = ProbeSummary(samples: visible)
        now = end
        self.duration = duration
        self.samples = visible
        step = max(1, ceil((summary.percentile ?? 0) / 4))
        accessibilitySummary = "\(summary.successes) replies, \(summary.failureCount) failures, \(summary.gapCount) gaps. 95th percentile \(summary.p95Latency). Range \(summary.latencyRange)."
    }

    var body: some View {
        GeometryReader { proxy in
            let plotHeight = max(1, proxy.size.height - 22)
            let plotWidth = max(1, proxy.size.width - 56 - Space.related)
            HStack(alignment: .top, spacing: Space.related) {
                ZStack(alignment: .topTrailing) {
                    ForEach(0..<5, id: \.self) { index in
                        Text("\(Int(scaleMaximum - Double(index) * step)) ms")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                            .position(x: 28, y: CGFloat(index) * plotHeight / 4)
                    }
                }
                .frame(width: 56, height: plotHeight)

                VStack(spacing: Space.tight) {
                    GeometryReader { graphSize in
                        let graph = paths(in: graphSize.size)
                        ZStack {
                            grid(in: graphSize.size)
                                .stroke(.quaternary, lineWidth: 1)
                            graph.line
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: ChartMetrics.lineWidth, lineCap: .round, lineJoin: .round))
                            graph.slow.fill(.orange)
                            graph.failures.fill(.red)
                        }
                        .clipped()
                    }
                    .frame(width: plotWidth, height: plotHeight)

                    ZStack {
                        ForEach(0..<4, id: \.self) { index in
                            let x = plotWidth * CGFloat(index) / 3
                            Text(axisDate(at: index).formatted(date: .omitted, time: .shortened))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .fixedSize()
                                .position(x: min(plotWidth - 32, max(32, x)), y: 9)
                        }
                    }
                    .frame(width: plotWidth, height: 18)
                }
            }
            if samples.isEmpty {
                Text("No measurements in this period")
                    .foregroundStyle(.secondary)
                    .padding(Space.related)
                    .background(.background)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latency")
        .accessibilityValue(accessibilitySummary)
    }

    private func axisDate(at index: Int) -> Date {
        now.addingTimeInterval(-duration + duration * Double(index) / 3)
    }

    private func grid(in size: CGSize) -> Path {
        var path = Path()
        for index in 0...4 {
            let y = CGFloat(index) * size.height / 4
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
        }
        return path
    }

    private func paths(in size: CGSize) -> (line: Path, failures: Path, slow: Path) {
        var line = Path()
        var failures = Path()
        var slow = Path()
        let start = now.addingTimeInterval(-duration)
        var connectedToPrevious = false
        var previousSuccessAt: Date?

        for sample in samples {
            let x = size.width * CGFloat(max(0, min(1, sample.observedAt.timeIntervalSince(start) / duration)))
            if sample.reachable, let value = sample.latencyMS {
                let aboveScale = value > scaleMaximum
                let y = size.height * (1 - CGFloat(min(value, scaleMaximum) / scaleMaximum))
                if aboveScale {
                    slow.addEllipse(in: CGRect(x: x - 3, y: 1, width: 6, height: 6))
                }
                if connectedToPrevious, let previousSuccessAt,
                   sample.observedAt.timeIntervalSince(previousSuccessAt) <= 25 {
                    line.addLine(to: CGPoint(x: x, y: y))
                } else {
                    line.move(to: CGPoint(x: x, y: y))
                    line.addLine(to: CGPoint(x: x + 0.1, y: y))
                }
                connectedToPrevious = true
                previousSuccessAt = sample.observedAt
            } else {
                failures.addEllipse(in: CGRect(x: x - 3, y: size.height - 7, width: 6, height: 6))
                connectedToPrevious = false
                previousSuccessAt = nil
            }
        }
        return (line, failures, slow)
    }
}

struct ProbeSummary {
    let total: Int
    let successes: Int
    let failureCount: Int
    let gapCount: Int
    let meanLatency: String
    let percentile: Double?
    let p95Latency: String
    let latencyRange: String

    init(samples: [ProbeSample]) {
        total = samples.count
        successes = samples.filter(\.reachable).count
        failureCount = total - successes
        let latencies = samples.compactMap(\.latencyMS).sorted()
        if latencies.isEmpty {
            meanLatency = "—"
            percentile = nil
            p95Latency = "—"
            latencyRange = "No latency range"
        } else {
            meanLatency = String(format: "%.1f ms", latencies.reduce(0, +) / Double(latencies.count))
            let value = latencies[Int(ceil(Double(latencies.count) * 0.95)) - 1]
            percentile = value
            p95Latency = String(format: "%.1f ms", value)
            latencyRange = String(format: "%.1f–%.1f ms", latencies[0], latencies[latencies.count - 1])
        }
        gapCount = zip(samples, samples.dropFirst()).filter { pair in
            pair.1.observedAt.timeIntervalSince(pair.0.observedAt) > 25
        }.count
    }

    var successRate: String { total == 0 ? "—" : String(format: "%.1f%%", Double(successes) / Double(total) * 100) }
}

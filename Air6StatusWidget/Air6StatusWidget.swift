import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Home Screen Widget Provider

struct Air6StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: Air6WidgetSnapshot
}

struct Air6StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> Air6StatusEntry {
        Air6StatusEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (Air6StatusEntry) -> Void) {
        let snap = Air6SharedStore.loadSnapshot() ?? .placeholder
        completion(Air6StatusEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Air6StatusEntry>) -> Void) {
        let snap = Air6SharedStore.loadSnapshot() ?? .placeholder
        let entry = Air6StatusEntry(date: Date(), snapshot: snap)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - Home Screen Widget Views

struct Air6StatusWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Air6StatusEntry

    private var snap: Air6WidgetSnapshot { entry.snapshot }
    private var quality: SignalQuality { SignalQuality.fromRSRP(snap.rsrp) }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            default:
                mediumView
            }
        }
        .widgetURL(URL(string: "air6controller://refresh"))
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(snap.carrier)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Spacer()
                Text(snap.bandSummary)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.18), in: Capsule())
                    .foregroundStyle(.blue)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(snap.rsrp.map { "\($0)" } ?? "--")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(quality.color)
                Text("dBm")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(snap.rat)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text("↓ \(Air6Format.speedBytesPerSec(snap.downloadSpeedBps))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.blue)
                Text("↑ \(Air6Format.speedBytesPerSec(snap.uploadSpeedBps))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.green)
            }
        }
    }

    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(snap.isConnected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(snap.carrier)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(snap.rat)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.16), in: Capsule())
                        .foregroundStyle(.blue)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(snap.rsrp.map { "\($0)" } ?? "--")
                        .font(.system(.title, design: .rounded).weight(.bold))
                        .foregroundStyle(quality.color)
                    Text("dBm")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("· SINR \(snap.sinr.map { "\($0)" } ?? "--")")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Text("\(snap.bandSummary) · \(snap.bandwidth) · \(snap.onlineClients) 台在线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("实时速率")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("↓ \(Air6Format.speedBytesPerSec(snap.downloadSpeedBps))")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.blue)
                    Text("↑ \(Air6Format.speedBytesPerSec(snap.uploadSpeedBps))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.green)
                }

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 1) {
                    Text("今日已用 \(Air6Format.bytes(snap.todayRxBytes + snap.todayTxBytes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let temp = snap.socTempC {
                        Text(String(format: "SoC %.1f°C", temp))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: 130, alignment: .leading)
        }
    }
}

struct Air6StatusWidget: Widget {
    let kind: String = "Air6StatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Air6StatusProvider()) { entry in
            Air6StatusWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Air6 Status")
        .description("查看 SoftBank Air6 CPE 实时 5G 信号、频段与网速。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Live Activity (Dynamic Island + Lock Screen)

struct Air6TrafficLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: Air6TrafficAttributes.self) { context in
            // Lock Screen / Banner presentation
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(.blue)
                        Text(context.state.carrier)
                            .font(.subheadline.weight(.bold))
                        Text("\(context.state.rat) · \(context.state.bandSummary)")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.18), in: Capsule())
                    }
                    HStack(spacing: 10) {
                        Text("RSRP \(context.state.rsrp.map { "\($0) dBm" } ?? "--")")
                        Text("SINR \(context.state.sinr.map { "\($0) dB" } ?? "--")")
                        Text("\(context.state.onlineClients) 设备")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text("↓ \(Air6Format.speedBytesPerSec(context.state.downloadSpeedBps))")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.blue)
                    Text("↑ \(Air6Format.speedBytesPerSec(context.state.uploadSpeedBps))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.green)
                }
            }
            .padding(14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.carrier)
                            .font(.caption.weight(.bold))
                        Text("\(context.state.bandSummary) · \(context.state.rat)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("↓ \(Air6Format.speedBytesPerSec(context.state.downloadSpeedBps))")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.blue)
                        Text("↑ \(Air6Format.speedBytesPerSec(context.state.uploadSpeedBps))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text("RSRP \(context.state.rsrp.map { "\($0) dBm" } ?? "--")")
                        Spacer()
                        Text("SINR \(context.state.sinr.map { "\($0) dB" } ?? "--")")
                        Spacer()
                        Text("在线 \(context.state.onlineClients) 台")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Text(context.state.bandSummary)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.blue)
            } compactTrailing: {
                Text("↓\(Air6Format.speedBytesPerSec(context.state.downloadSpeedBps))")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.mint)
            } minimal: {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(.blue)
            }
        }
    }
}

// MARK: - Widget Bundle Entry Point

@main
struct Air6StatusWidgetBundle: WidgetBundle {
    var body: some Widget {
        Air6StatusWidget()
        Air6TrafficLiveActivity()
    }
}

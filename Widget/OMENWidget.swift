import WidgetKit
import SwiftUI
import AppKit
import CoreGraphics

private func omenWidgetSysctl(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buf = [CChar](repeating: 0, count: size + 1)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
    return String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
}

private func omenWidgetKV(_ raw: String?) -> [String: String] {
    var map: [String: String] = [:]
    for token in (raw ?? "").split(separator: " ") {
        let kv = token.split(separator: "=", maxSplits: 1)
        if kv.count == 2 {
            map[String(kv[0])] = String(kv[1])
        }
    }
    return map
}

struct OMENWidgetEntry: TimelineEntry {
    let date: Date
    let cpuTemp: String
    let fanRPM: String
    let cpuPower: String
    let gpuTag: String
    let profileTag: String
}

struct OMENWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> OMENWidgetEntry {
        OMENWidgetEntry(
            date: Date(),
            cpuTemp: "49",
            fanRPM: "2300 RPM",
            cpuPower: "18.5 W",
            gpuTag: "iGPU 240Hz",
            profileTag: "均衡"
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (OMENWidgetEntry) -> Void) {
        completion(readEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OMENWidgetEntry>) -> Void) {
        let entry = readEntry()
        let next = Calendar.current.date(byAdding: .second, value: 60, to: Date()) ?? Date().addingTimeInterval(60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func readEntry() -> OMENWidgetEntry {
        let ec = omenWidgetKV(omenWidgetSysctl("kern.ecfan"))
        let cppc = omenWidgetKV(omenWidgetSysctl("kern.cppc"))
        let bootArgs = omenWidgetSysctl("kern.bootargs") ?? ""
        let liveHz: Int = {
            guard let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()), mode.refreshRate > 0.5 else { return 0 }
            return Int(mode.refreshRate.rounded())
        }()
        let hzSuffix = liveHz > 0 ? " \(liveHz)Hz" : ""
        let gpuTag = (bootArgs.contains("-nvoff") ? "iGPU" : "dGPU") + hzSuffix

        let maxPerf = Int(cppc["max"] ?? "") ?? 0
        let profileTag: String
        if maxPerf <= 0 {
            profileTag = "--"
        } else if maxPerf <= 90 {
            profileTag = "节能"
        } else if maxPerf <= 125 {
            profileTag = "办公"
        } else if maxPerf <= 170 {
            profileTag = "均衡"
        } else {
            profileTag = "狂暴"
        }

        let rawW = Double(omenWidgetSysctl("kern.cpupower") ?? "")
        let powerText = rawW.map { String(format: "%.1f W", $0) } ?? "-- W"
        let tempText = ec["cpu"] ?? "--"
        let rpmText = "\(ec["fan1"] ?? "--") RPM"

        return OMENWidgetEntry(
            date: Date(),
            cpuTemp: tempText,
            fanRPM: rpmText,
            cpuPower: powerText,
            gpuTag: gpuTag,
            profileTag: profileTag
        )
    }
}

struct OMENWidgetView: View {
    let entry: OMENWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text("OMEN")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(entry.gpuTag)
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.blue.opacity(0.14)))
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(entry.cpuTemp)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("°C")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(entry.profileTag)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.pink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.pink.opacity(0.14)))
            }

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "wind")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(entry.fanRPM)
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                }
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(entry.cpuPower)
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(2)
        .containerBackground(for: .widget) {
            Color(nsColor: .windowBackgroundColor)
        }
    }
}

@main
struct OMENControlWidget: Widget {
    let kind = "OMENControlWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: OMENWidgetProvider()) { entry in
            OMENWidgetView(entry: entry)
                .widgetURL(URL(string: "omencontrol://dashboard"))
        }
        .configurationDisplayName("OMEN 硬件状态")
        .description("实时显示 CPU 温度、风扇转速、功耗与显卡模式，点击呼出 OMEN Control。")
        .supportedFamilies([.systemSmall])
    }
}

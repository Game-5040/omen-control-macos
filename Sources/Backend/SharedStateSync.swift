import Foundation

// MARK: - Shared File Compatibility Sync
// Keeps compatibility with existing `/Users/Shared/.cpuctl-mode`, `.fand-curve`, `.fand-hold`.
// All writes are strictly blocked in `--readonly` or `--mock` mode.

enum SharedStateSync {
    static let cpuctlModePath = "/Users/Shared/.cpuctl-mode"
    static let fandCurvePath = "/Users/Shared/.fand-curve"
    static let fandHoldPath = "/Users/Shared/.fand-hold"

    static func loadCurvePoints() -> [FanCurvePoint]? {
        guard let raw = try? String(contentsOfFile: fandCurvePath, encoding: .utf8) else { return nil }
        var pts: [FanCurvePoint] = []
        for token in raw.split(whereSeparator: { $0.isWhitespace || $0 == "," }) {
            let parts = token.split(separator: ":")
            guard parts.count == 2,
                  let t = Double(parts[0]),
                  let p = Double(parts[1]),
                  (25.0...100.0).contains(t),
                  (0.0...100.0).contains(p) else { continue }
            pts.append(FanCurvePoint(id: pts.count, tempC: t, speedPct: p))
        }
        return pts.count == 6 ? pts : nil
    }

    static func saveCurvePoints(_ points: [FanCurvePoint], readOnly: Bool) {
        guard !readOnly else { return }
        let sorted = points.sorted { $0.tempC < $1.tempC }
        let line = sorted.map { "\(Int($0.tempC.rounded())):\(Int($0.speedPct.rounded()))" }.joined(separator: " ") + "\n"
        try? line.write(toFile: fandCurvePath, atomically: true, encoding: .utf8)
    }

    static func saveModeProfile(_ profile: PerfProfile, readOnly: Bool) {
        guard !readOnly else { return }
        let mapped: String
        switch profile {
        case .eco: mapped = "eco"
        case .office: mapped = "office"
        case .balanced: mapped = "balanced"
        case .turbo: mapped = "turbo"
        }
        try? (mapped + "\n").write(toFile: cpuctlModePath, atomically: true, encoding: .utf8)
    }

    static func updateFanHold(fanMode: FanMode, readOnly: Bool) {
        guard !readOnly else { return }
        let fm = FileManager.default
        switch fanMode {
        case .curve:
            if fm.fileExists(atPath: fandHoldPath) {
                try? fm.removeItem(atPath: fandHoldPath)
            }
        case .auto, .manual:
            try? "\(fanMode.rawValue)\n".write(toFile: fandHoldPath, atomically: true, encoding: .utf8)
        }
    }
}

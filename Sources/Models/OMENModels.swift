import Foundation

enum GPUMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case igpu
    case discrete
    case hybrid

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .igpu: return "iGPU"
        case .discrete: return "dGPU"
        case .hybrid: return "Hybrid"
        }
    }

    var badgeLabel: String {
        switch self {
        case .igpu: return "iGPU · 610M"
        case .discrete: return "dGPU · 5070"
        case .hybrid: return "Hybrid · 混合"
        }
    }

    var rebootTargetText: String {
        switch self {
        case .igpu: return "核显 610M（长续航）"
        case .discrete: return "独显 RTX 5070"
        case .hybrid: return "Hybrid 混合模式（排障）"
        }
    }
}

enum PerfProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    case eco
    case office
    case balanced
    case turbo

    var id: String { rawValue }

    var label: String {
        switch self {
        case .eco: return "节能"
        case .office: return "办公"
        case .balanced: return "均衡"
        case .turbo: return "狂暴"
        }
    }

    var defaultMaxPerf: Int {
        switch self {
        case .eco: return 76       // ~2.50 GHz (9955HX nominal)
        case .office: return 100   // ~3.31 GHz (silicon-verified 3333 MHz)
        case .balanced: return 120 // ~3.97 GHz
        case .turbo: return 226    // ~5.40 GHz
        }
    }

    var defaultEPP: Int {
        switch self {
        case .eco: return 192
        case .office: return 160
        case .balanced: return 128
        case .turbo: return 32
        }
    }

    var defaultPowerLimitW: Int {
        switch self {
        case .eco: return 28       // 9955HX IOD+610M(600MHz) floor ~19W; 28W caps load without 603MHz starvation
        case .office: return 42
        case .balanced: return 48
        case .turbo: return 55
        }
    }
}

enum BatteryRefreshPolicy: Int, CaseIterable, Identifiable, Codable, Sendable {
    case keep = 0
    case hz120 = 120
    case hz60 = 60

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .keep: return "原样"
        case .hz120: return "120Hz"
        case .hz60: return "60Hz"
        }
    }
}

struct DeepPowerPlan: Equatable, Sendable {
    let cc6: Int
    let aspm: Int
    let gfxMaxMHz: Int
    let targetRefreshHz: Int?
}

enum DeepPowerPolicyResolver {
    static func resolve(
        deepPowerOptEnabled: Bool,
        igpuDynamicClockEnabled: Bool,
        gpuMode: GPUMode,
        onAC: Bool,
        perfProfile: PerfProfile,
        batteryRefreshPolicy: BatteryRefreshPolicy,
        savedACRefreshHz: Int
    ) -> DeepPowerPlan {
        let cc6 = deepPowerOptEnabled ? 1 : 0
        let aspm = deepPowerOptEnabled ? 2 : 0
        let gfxMaxMHz: Int
        if gpuMode == .discrete {
            gfxMaxMHz = 0
        } else if igpuDynamicClockEnabled && (!onAC || perfProfile == .eco) {
            gfxMaxMHz = 600
        } else {
            gfxMaxMHz = 0
        }
        let targetRefreshHz: Int?
        switch batteryRefreshPolicy {
        case .keep:
            targetRefreshHz = nil
        case .hz120, .hz60:
            if !onAC {
                targetRefreshHz = batteryRefreshPolicy.rawValue
            } else {
                targetRefreshHz = savedACRefreshHz >= 60 ? savedACRefreshHz : 240
            }
        }
        return DeepPowerPlan(cc6: cc6, aspm: aspm, gfxMaxMHz: gfxMaxMHz, targetRefreshHz: targetRefreshHz)
    }
}

enum FanMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case curve
    case manual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动"
        case .curve: return "曲线"
        case .manual: return "手动"
        }
    }
}

struct FanCurvePoint: Identifiable, Equatable, Codable, Sendable {
    let id: Int
    var tempC: Double
    var speedPct: Double
}

enum FanCurvePreset: String, CaseIterable, Identifiable, Sendable {
    case quiet
    case balanced
    case cool

    var id: String { rawValue }

    var label: String {
        switch self {
        case .quiet: return "静音"
        case .balanced: return "均衡"
        case .cool: return "激冷"
        }
    }

    var points: [FanCurvePoint] {
        switch self {
        case .quiet:
            return [
                FanCurvePoint(id: 0, tempC: 42, speedPct: 0),
                FanCurvePoint(id: 1, tempC: 54, speedPct: 24),
                FanCurvePoint(id: 2, tempC: 66, speedPct: 40),
                FanCurvePoint(id: 3, tempC: 76, speedPct: 58),
                FanCurvePoint(id: 4, tempC: 84, speedPct: 78),
                FanCurvePoint(id: 5, tempC: 92, speedPct: 100)
            ]
        case .balanced:
            return [
                FanCurvePoint(id: 0, tempC: 40, speedPct: 0),
                FanCurvePoint(id: 1, tempC: 50, speedPct: 30),
                FanCurvePoint(id: 2, tempC: 62, speedPct: 48),
                FanCurvePoint(id: 3, tempC: 72, speedPct: 68),
                FanCurvePoint(id: 4, tempC: 82, speedPct: 86),
                FanCurvePoint(id: 5, tempC: 90, speedPct: 100)
            ]
        case .cool:
            return [
                FanCurvePoint(id: 0, tempC: 38, speedPct: 25),
                FanCurvePoint(id: 1, tempC: 48, speedPct: 42),
                FanCurvePoint(id: 2, tempC: 58, speedPct: 60),
                FanCurvePoint(id: 3, tempC: 68, speedPct: 78),
                FanCurvePoint(id: 4, tempC: 78, speedPct: 92),
                FanCurvePoint(id: 5, tempC: 86, speedPct: 100)
            ]
        }
    }
}

enum SubRoute: Equatable, Sendable {
    case home
    case curveEditor
    case powerSleep
    case diagnostics
    case settings

    var title: String {
        switch self {
        case .home: return "OMEN Control"
        case .curveEditor: return "风扇曲线编辑"
        case .powerSleep: return "高级电源与睡眠"
        case .diagnostics: return "运行诊断"
        case .settings: return "外观与设置"
        }
    }
}

enum InfoSheetTopic: Identifiable, Equatable, Sendable {
    case igpuMemory
    case dgpuMemory
    case powerModel

    var id: String {
        switch self {
        case .igpuMemory: return "igpuMemory"
        case .dgpuMemory: return "dgpuMemory"
        case .powerModel: return "powerModel"
        }
    }
}

enum SystemAlertKind: String, Identifiable, Equatable, Sendable {
    case overheat
    case ocpcThrottle
    case fanLocked

    var id: String { rawValue }

    var pillLabel: String {
        switch self {
        case .overheat: return "高温保护"
        case .ocpcThrottle: return "OCPC 限频"
        case .fanLocked: return "风扇异常"
        }
    }

    var title: String {
        switch self {
        case .overheat: return "CPU 温度过高 · 已触发保护"
        case .ocpcThrottle: return "电池瞬时过流 · EC 锁频 0.58 GHz"
        case .fanLocked: return "EC 风扇读数异常或停转"
        }
    }

    var detail: String {
        switch self {
        case .overheat:
            return "连续 3 次有效采样均超过 92°C（已过滤 EC 脏读）。建议立即拉满双风扇散热，并将性能档位回落至「均衡」以防触发热节流。"
        case .ocpcThrottle:
            return "检测到 EC 0xBA = 0x05（PROCHOT# 锁存），通常由离电高功耗瞬时脉冲触发，CPU 被锁定在 0.585 GHz。请切至「节能」并连接电源，或在系统恢复后重置功耗墙。"
        case .fanLocked:
            return "当前处于手动/曲线模式，但目标转速较高时风扇实测转速偏低或为 0 RPM。建议立即将 EC 交还「自动」控制，避免持续积热。"
        }
    }

    var primaryActionLabel: String {
        switch self {
        case .overheat: return "拉满双风扇 + 降回均衡"
        case .ocpcThrottle: return "切节能档（35W / 2.52GHz）"
        case .fanLocked: return "恢复 EC 自动控制"
        }
    }

    var secondaryActionLabel: String {
        switch self {
        case .overheat: return "仅拉满风扇 (100%)"
        case .ocpcThrottle: return "打开运行诊断"
        case .fanLocked: return "强制重设 80% 散热"
        }
    }
}

enum MemoryPressureLevel: String, Sendable {
    case normal = "正常"
    case warn = "偏高"
    case critical = "紧张"
}

struct TelemetrySnapshot: Sendable {
    var cpuTempC: Double
    var cpuFreqGHz: Double
    var cpuPowerW: Double
    var ramUsedGB: Double
    var ramTotalGB: Double
    var ramPressure: MemoryPressureLevel

    // iGPU (AMD 610M)
    var igpuClockMHz: Int
    var igpuVramUsedMB: Double
    var igpuVramTotalMB: Double
    var igpuSpillThreshMB: Double
    var igpuGartUsedGB: Double
    var igpuGartTotalGB: Double
    var dgpuPoweredOff: Bool

    // dGPU (RTX 5070)
    var dgpuTempC: Double
    var dgpuClockMHz: Int
    var dgpuMemClockMHz: Int
    var dgpuPState: String
    var dgpuVramUsedGB: Double
    var dgpuVramTotalGB: Double
    var dgpuPowerW: Double

    // Power
    var onAC: Bool
    var batteryPercent: Int
    var isCharging: Bool
    var batteryInstantW: Double
    var basePowerW: Double

    // Fan
    var fan1RPM: Int
    var fan2RPM: Int
    var fanTargetPct: Int
    var fanDriverName: String
    var hasFanHeartbeat: Bool

    // Display
    var displayRefreshHz: Int = 0

    // Diagnostics
    var ec0xBAHex: String
    var bootQuietWindowRemainingS: Int
    var dirtyReadCount: Int
    var lastPollTimeText: String

    var ramFreeGB: Double { max(0, ramTotalGB - ramUsedGB) }
    var ramUsedRatio: Double { min(1, max(0, ramUsedGB / max(0.1, ramTotalGB))) }
    var displayRefreshLabel: String { displayRefreshHz > 0 ? "\(displayRefreshHz)Hz" : "--Hz" }

    var igpuVramRatio: Double { min(1, max(0, igpuVramUsedMB / max(1, igpuVramTotalMB))) }
    var igpuGartRatio: Double { min(1, max(0, igpuGartUsedGB / max(0.1, igpuGartTotalGB))) }
    var dgpuVramRatio: Double { min(1, max(0, dgpuVramUsedGB / max(0.1, dgpuVramTotalGB))) }

    /// Strictly closed-sum power model with zero negatives.
    func powerBreakdown(for gpuMode: GPUMode) -> (total: Double, cpu: Double, gpu: Double, base: Double) {
        let cpu = max(0, (cpuPowerW * 10).rounded() / 10)
        let gpuRaw = (gpuMode == .igpu && dgpuPoweredOff) ? 0.0 : max(0, dgpuPowerW)
        let gpu = (gpuRaw * 10).rounded() / 10
        if !onAC && batteryInstantW > 0.5 {
            let total = (batteryInstantW * 10).rounded() / 10
            let cpuC = min(cpu, total)
            let gpuC = min(gpu, max(0, total - cpuC))
            let base = max(0, ((total - cpuC - gpuC) * 10).rounded() / 10)
            return (total, cpuC, gpuC, base)
        } else {
            let base = max(0, (basePowerW * 10).rounded() / 10)
            let total = ((cpu + gpu + base) * 10).rounded() / 10
            return (total, cpu, gpu, base)
        }
    }
}

/// Silicon-calibrated CPPC MaxPerf <-> GHz mapping for Ryzen 9 9955HX.
/// Live APERF/MPERF verification: nominal 76 -> 2.50 GHz, 100 -> 3.33 GHz, 115 -> 3.83 GHz, 135 -> 4.47 GHz (~33.1 MHz/perf).
enum CPPCMapper {
    static let minPerf = 60
    static let maxPerf = 226
    static let minGHz = 2.00
    static let maxGHz = 5.40
    static let mhzPerPerf: Double = 33.1

    static func perfToGHz(_ perf: Int) -> Double {
        let p = max(minPerf, min(maxPerf, perf))
        if p >= 163 {
            // 163..226 maps smoothly to 5.40 GHz full boost ceiling
            return 5.40
        }
        let ghz = Double(p) * mhzPerPerf / 1000.0
        return min(5.40, max(minGHz, (ghz * 100).rounded() / 100))
    }

    static func ghzToPerf(_ ghz: Double) -> Int {
        let g = max(minGHz, min(maxGHz, ghz))
        if g >= 5.38 {
            return maxPerf
        }
        let p = Int((g * 1000.0 / mhzPerPerf).rounded())
        return max(minPerf, min(162, p))
    }
}

import Foundation

// MARK: - 4-Layer Anti-Boot-Fan-Ramp & EC Manual Lockup State Machine
// Pure deterministic state machine (100% unit-testable with synthetic timestamps and readings).

struct FanSchedulerConfig: Sendable {
    var bootQuietWindowSeconds: TimeInterval = 60.0
    var coldStartQuietSeconds: TimeInterval = 30.0
    var quietWindowMaxSeedTempC: Double = 60.0
    var quietWindowMaxOutputPct: Int = 50
    var quietBypassTempC: Double = 95.0
    var quietBypassConsecutive: Int = 3

    var minValidSamplesBeforeTakeover: Int = 2
    var validTempRange: ClosedRange<Double> = 5.0...110.0

    var overheatTempC: Double = 92.0
    var overheatConsecutive: Int = 3

    var emaAlpha: Double = 0.48
    var rampUpConfirmSeconds: TimeInterval = 3.0
    var rampDownConfirmSeconds: TimeInterval = 8.0
    var tempDeadbandC: Double = 2.0
    var pctDeadband: Int = 2
    var officialReentryThrottleSeconds: TimeInterval = 10.0

    var lockupGraceSeconds: TimeInterval = 20.0
    var lockupConsecutive: Int = 5
}

struct FanSchedulerInput: Sendable {
    var now: TimeInterval
    var systemUptime: TimeInterval
    var rawCpuTempC: Double
    var rawGpuTempC: Double
    var fan1RPM: Int
    var fan2RPM: Int
    var ecManualActive: Bool
    var ecSrp1: Int
    var mode: FanMode
    var manualTargetPct: Int
    var curvePoints: [FanCurvePoint]
    var hasFanHeartbeat: Bool
}

enum FanWriteCommand: Equatable, Sendable {
    case auto
    case percent(Int)

    var sysctlPayload: String {
        switch self {
        case .auto: return "auto"
        case .percent(let pct): return "\(pct)"
        }
    }
}

struct FanSchedulerOutput: Equatable, Sendable {
    var filteredTempC: Double
    var emaTempC: Double
    var desiredTargetPct: Int
    var writeCommand: FanWriteCommand?
    var dirtyReadRejected: Bool
    var dirtyReadCount: Int
    var quietWindowRemainingS: Int
    var overheatTriggered: Bool
    var fanLockupTriggered: Bool
}

final class FanSafetyScheduler {
    let config: FanSchedulerConfig

    private let appStartTime: TimeInterval
    private(set) var validSampleCount: Int = 0
    private(set) var lastValidTempC: Double? = nil
    private(set) var emaTempC: Double? = nil
    private(set) var dirtyReadCount: Int = 0

    private var quietBypassStreak: Int = 0
    private var quietBypassed: Bool = false
    private var overheatStreak: Int = 0

    private var lastAppliedPct: Int? = nil
    private var lastAppliedTempC: Double? = nil
    private var lastWriteTime: TimeInterval? = nil
    private var lastWriteCommand: FanWriteCommand? = nil

    private var pendingDirection: Int = 0 // +1 ramp up, -1 ramp down, 0 none
    private var pendingSince: TimeInterval? = nil

    private var lockupStreak: Int = 0
    private var lastManualExpectedPct: Int? = nil
    private var lastManualSetTime: TimeInterval? = nil

    init(config: FanSchedulerConfig = FanSchedulerConfig(), appStartTime: TimeInterval = 0) {
        self.config = config
        self.appStartTime = appStartTime
    }

    func resetControlTracking() {
        pendingDirection = 0
        pendingSince = nil
        lastAppliedPct = nil
        lastAppliedTempC = nil
        lastWriteCommand = nil
        lockupStreak = 0
        lastManualExpectedPct = nil
        lastManualSetTime = nil
    }

    /// Evaluates one telemetry tick through all 4 safety layers + lockup detector.
    func step(_ input: FanSchedulerInput) -> FanSchedulerOutput {
        // MARK: Layer 3a — EC 0x57 Dirty Read Filter (5..110 °C)
        let isValidReading = config.validTempRange.contains(input.rawCpuTempC)
        let effectiveRawTemp: Double
        var dirtyRejected = false

        if isValidReading {
            validSampleCount += 1
            lastValidTempC = input.rawCpuTempC
            effectiveRawTemp = input.rawCpuTempC
        } else {
            dirtyRejected = true
            dirtyReadCount += 1
            effectiveRawTemp = lastValidTempC ?? 48.0
        }

        // MARK: Layer 1 — Boot & Cold-Start Quiet Window (60s uptime / 30s app start)
        if isValidReading && effectiveRawTemp >= config.quietBypassTempC {
            quietBypassStreak += 1
            if quietBypassStreak >= config.quietBypassConsecutive {
                quietBypassed = true
            }
        } else if isValidReading {
            quietBypassStreak = 0
        }
        let uptimeRemaining = max(0, config.bootQuietWindowSeconds - input.systemUptime)
        let coldRemaining = max(0, config.coldStartQuietSeconds - max(0, input.now - appStartTime))
        let quietRemaining = quietBypassed ? 0 : max(uptimeRemaining, coldRemaining)
        let activeQuietWindow = quietRemaining > 0

        // MARK: Layer 4a — EMA Smoothing (seed capped <= 60°C during quiet window)
        let currentEMA: Double
        if let prev = emaTempC {
            if isValidReading {
                currentEMA = config.emaAlpha * effectiveRawTemp + (1.0 - config.emaAlpha) * prev
            } else {
                currentEMA = prev
            }
        } else {
            let seeded = activeQuietWindow ? min(effectiveRawTemp, config.quietWindowMaxSeedTempC) : effectiveRawTemp
            currentEMA = seeded
        }
        emaTempC = currentEMA

        // MARK: Layer 3b — Overheat Protection (2-3 consecutive valid samples >= 92°C)
        if isValidReading && effectiveRawTemp >= config.overheatTempC {
            overheatStreak += 1
        } else if isValidReading && effectiveRawTemp < config.overheatTempC - 2.0 {
            overheatStreak = 0
        }
        let overheatTriggered = overheatStreak >= config.overheatConsecutive

        // MARK: Evaluate Mode & Desired Target
        var desiredPct: Int = 0
        var writeCmd: FanWriteCommand? = nil

        switch input.mode {
        case .auto:
            // Layer 2: Never blindly write manual bit while in auto mode.
            // Only emit auto if we previously wrote manual or EC reports manual active.
            desiredPct = 0
            pendingDirection = 0
            pendingSince = nil
            lockupStreak = 0
            lastManualExpectedPct = nil
            if input.ecManualActive && lastWriteCommand != .auto {
                writeCmd = .auto
                recordWrite(.auto, pct: 0, tempC: currentEMA, at: input.now)
            }

        case .manual:
            let mapped = mapTargetForDriver(
                rawPct: input.manualTargetPct,
                cpuTempC: effectiveRawTemp,
                hasHeartbeat: input.hasFanHeartbeat
            )
            desiredPct = mapped.effectivePct
            let targetCmd = mapped.command
            let throttleOK = canWriteNow(now: input.now, hasHeartbeat: input.hasFanHeartbeat, emergency: overheatTriggered)
            let ecDrifted = hasECDriftedFromTarget(
                targetCmd: targetCmd,
                desiredPct: desiredPct,
                ecManualActive: input.ecManualActive,
                ecSrp1: input.ecSrp1,
                hasHeartbeat: input.hasFanHeartbeat
            )
            if (targetCmd != lastWriteCommand || ecDrifted) && (lastWriteCommand == nil || throttleOK) {
                writeCmd = targetCmd
                recordWrite(targetCmd, pct: desiredPct, tempC: currentEMA, at: input.now)
            }

        case .curve:
            // Layer 2: Delayed takeover until >= 2 valid samples collected
            var rawCurvePct = evaluateCurve(tempC: currentEMA, points: input.curvePoints)
            if overheatTriggered {
                rawCurvePct = 100
            } else if activeQuietWindow {
                rawCurvePct = min(rawCurvePct, config.quietWindowMaxOutputPct)
            }

            let mapped = mapTargetForDriver(
                rawPct: rawCurvePct,
                cpuTempC: effectiveRawTemp,
                hasHeartbeat: input.hasFanHeartbeat
            )
            desiredPct = mapped.effectivePct

            guard validSampleCount >= config.minValidSamplesBeforeTakeover else {
                // Still warming up valid readings: do not write EC yet
                break
            }

            if overheatTriggered {
                // Emergency overheat bypasses hysteresis & throttle
                let emergencyCmd: FanWriteCommand = .percent(100)
                if lastWriteCommand != emergencyCmd {
                    writeCmd = emergencyCmd
                    recordWrite(emergencyCmd, pct: 100, tempC: currentEMA, at: input.now)
                }
                break
            }

            let targetCmd = mapped.command
            // Re-takeover if HP EC cleared manual bit OR silently overwrote 0x34/0x35 (srp1)
            let ecDrifted = hasECDriftedFromTarget(
                targetCmd: targetCmd,
                desiredPct: desiredPct,
                ecManualActive: input.ecManualActive,
                ecSrp1: input.ecSrp1,
                hasHeartbeat: input.hasFanHeartbeat
            )
            if ecDrifted && lastWriteCommand != nil && canWriteNow(now: input.now, hasHeartbeat: input.hasFanHeartbeat, emergency: false) {
                writeCmd = targetCmd
                recordWrite(targetCmd, pct: desiredPct, tempC: currentEMA, at: input.now)
                pendingDirection = 0
                pendingSince = nil
            } else if let prevPct = lastAppliedPct {
                let pctDiff = desiredPct - prevPct
                let tempDiff = abs(currentEMA - (lastAppliedTempC ?? currentEMA))

                if abs(pctDiff) < config.pctDeadband && targetCmd == lastWriteCommand {
                    pendingDirection = 0
                    pendingSince = nil
                } else if pctDiff < 0 && tempDiff < config.tempDeadbandC {
                    // 2°C deadband suppresses oscillation on ramp-down
                    pendingDirection = 0
                    pendingSince = nil
                } else {
                    let dir = pctDiff >= 0 ? 1 : -1
                    if pendingDirection != dir {
                        pendingDirection = dir
                        pendingSince = input.now
                    }
                    let neededHold = dir > 0 ? config.rampUpConfirmSeconds : config.rampDownConfirmSeconds
                    let held = input.now - (pendingSince ?? input.now)
                    let throttleOK = canWriteNow(now: input.now, hasHeartbeat: input.hasFanHeartbeat, emergency: false)
                    if held >= neededHold && throttleOK && targetCmd != lastWriteCommand {
                        writeCmd = targetCmd
                        recordWrite(targetCmd, pct: desiredPct, tempC: currentEMA, at: input.now)
                        pendingDirection = 0
                        pendingSince = nil
                    }
                }
            } else {
                // First legitimate curve takeover after >= 2 valid samples
                let throttleOK = canWriteNow(now: input.now, hasHeartbeat: input.hasFanHeartbeat, emergency: false)
                if throttleOK {
                    writeCmd = targetCmd
                    recordWrite(targetCmd, pct: desiredPct, tempC: currentEMA, at: input.now)
                }
            }
        }

        // MARK: EC Manual Lockup / Real Fan Stall Detector
        // Only alert on genuine fan stall/lockup (high target >= 50%, past 20s spin-up grace, BOTH fans stuck < 800 RPM for >= 5 consecutive ticks).
        // Normal HP EC manual-bit drops or mild srp1 drifts while fans spin normally are silently self-healed above without annoying popups.
        var fanLockupTriggered = false
        if (input.mode == .manual || input.mode == .curve),
           let expectedPct = lastManualExpectedPct,
           expectedPct >= 50,
           let setAt = lastManualSetTime,
           (input.now - setAt) >= config.lockupGraceSeconds {
            let maxRPM = max(input.fan1RPM, input.fan2RPM)
            let genuinelyStalled = (maxRPM < 800)
            if genuinelyStalled {
                lockupStreak += 1
                if lockupStreak >= config.lockupConsecutive {
                    fanLockupTriggered = true
                }
            } else {
                lockupStreak = 0
            }
        } else {
            lockupStreak = 0
        }

        return FanSchedulerOutput(
            filteredTempC: effectiveRawTemp,
            emaTempC: currentEMA,
            desiredTargetPct: desiredPct,
            writeCommand: writeCmd,
            dirtyReadRejected: dirtyRejected,
            dirtyReadCount: dirtyReadCount,
            quietWindowRemainingS: Int(ceil(quietRemaining)),
            overheatTriggered: overheatTriggered,
            fanLockupTriggered: fanLockupTriggered
        )
    }

    // MARK: - Helpers

    /// Official ECFanPMIO 2.0 writes `krpm = clamp((pct * 55) / 100, 16, 50)` to EC 0x34/0x35 (srp1/srp2).
    /// HP OMEN 8F06 EC periodically overwrites 0x34/0x35 even while manual=1; detect drift >= 3 (~300 RPM).
    private func hasECDriftedFromTarget(
        targetCmd: FanWriteCommand,
        desiredPct: Int,
        ecManualActive: Bool,
        ecSrp1: Int,
        hasHeartbeat: Bool
    ) -> Bool {
        guard case .percent = targetCmd, desiredPct >= 30 else { return false }
        if !ecManualActive { return true }
        if !hasHeartbeat && ecSrp1 > 0 && ecSrp1 < 255 {
            let expectedKrpm = min(50, max(16, (desiredPct * 55) / 100))
            if abs(ecSrp1 - expectedKrpm) >= 3 {
                return true
            }
        }
        return false
    }

    private func canWriteNow(now: TimeInterval, hasHeartbeat: Bool, emergency: Bool) -> Bool {
        if emergency { return true }
        guard let last = lastWriteTime else { return true }
        // Official ECFanPMIO 2.0 re-enters 0x00->0x0e on every write; enforce >=10s throttle.
        let minInterval = hasHeartbeat ? 2.5 : config.officialReentryThrottleSeconds
        return (now - last) >= minInterval
    }

    private func recordWrite(_ cmd: FanWriteCommand, pct: Int, tempC: Double, at now: TimeInterval) {
        lastWriteCommand = cmd
        lastWriteTime = now
        lastAppliedPct = pct
        lastAppliedTempC = tempC
        switch cmd {
        case .auto:
            lastManualExpectedPct = nil
            lastManualSetTime = nil
            lockupStreak = 0
        case .percent(let p):
            lastManualExpectedPct = p
            lastManualSetTime = now
            lockupStreak = 0
        }
    }

    /// Maps logical 0..100% target onto the active kext's valid range.
    func mapTargetForDriver(rawPct: Int, cpuTempC: Double, hasHeartbeat: Bool) -> (command: FanWriteCommand, effectivePct: Int) {
        let clamped = min(100, max(0, rawPct))
        if hasHeartbeat {
            // Fork ECFanPMIO 0.2.9: 0% allowed <= 58°C, >58°C floors at 20%
            if cpuTempC > 58.0 && clamped < 20 {
                return (.percent(20), 20)
            }
            return (.percent(clamped), clamped)
        } else {
            // Official ECFanPMIO 2.0: 0% hands back to EC auto; manual 1..29% clamps to 30%
            if clamped == 0 {
                return (.auto, 0)
            }
            let eff = max(30, clamped)
            return (.percent(eff), eff)
        }
    }

    func evaluateCurve(tempC: Double, points: [FanCurvePoint]) -> Int {
        guard !points.isEmpty else { return 40 }
        let sorted = points.sorted { $0.tempC < $1.tempC }
        if tempC <= sorted.first!.tempC { return Int(sorted.first!.speedPct.rounded()) }
        if tempC >= sorted.last!.tempC { return Int(sorted.last!.speedPct.rounded()) }
        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if tempC >= a.tempC && tempC <= b.tempC {
                let span = max(0.1, b.tempC - a.tempC)
                let t = (tempC - a.tempC) / span
                return Int((a.speedPct + t * (b.speedPct - a.speedPct)).rounded())
            }
        }
        return Int(sorted.last!.speedPct.rounded())
    }
}

// MARK: - Wake Power-State Policy Decision (Unit-Testable)

enum WakePolicyResolver {
    static func targetProfileAfterWake(
        onAC: Bool,
        acProfile: PerfProfile,
        batteryAutoPolicyEnabled: Bool,
        batteryAutoProfile: PerfProfile
    ) -> PerfProfile {
        if onAC {
            return acProfile
        }
        return batteryAutoPolicyEnabled ? batteryAutoProfile : acProfile
    }
}

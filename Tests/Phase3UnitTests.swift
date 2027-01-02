import Foundation

// MARK: - Phase 3 Exhaustive Unit Test Runner
// Compiles directly against OMENModels.swift, FanSafetyScheduler.swift, HardwareTelemetry.swift

private var passedCount = 0
private var failedCount = 0

private func check(_ condition: Bool, _ label: String) {
    if condition {
        passedCount += 1
        print("  [PASS] \(label)")
    } else {
        failedCount += 1
        print("  [FAIL] \(label)")
    }
}

@main
struct Phase3UnitTests {
    static func main() {
        print("=== OMEN Control Phase 3 Unit Tests ===")
        testBootQuietWindowAndBypass()
        testDelayedTakeoverAndZeroBlindAutoWrite()
        testDirtyReadFilterAndOverheatConfirmation()
        testAsymmetricHysteresisAndOfficialThrottle()
        testDriverMappingOfficialVsFork()
        testFanLockupDetection()
        testParsersECFanAndSMUAndEC0xBA()
        testPowerClosedSumMath()
        testWakePolicyResolution()
        testDeepPowerPolicyResolution()

        print("=== Summary: \(passedCount) passed, \(failedCount) failed ===")
        if failedCount > 0 {
            exit(1)
        }
    }

    static func testBootQuietWindowAndBypass() {
        print("-- 1. Boot Quiet Window (60s) & 3x >=95°C Emergency Bypass --")
        let sched = FanSafetyScheduler(appStartTime: 100)
        let curve = FanCurvePreset.cool.points

        // Sample 1 at uptime=15s with 86°C boot pulse -> EMA seeded capped at 60°C, no write yet (need 2 valid samples)
        let r1 = sched.step(FanSchedulerInput(
            now: 100, systemUptime: 15, rawCpuTempC: 86, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 55, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(r1.emaTempC <= 60.01, "EMA seed capped <= 60°C during boot quiet window (got \(r1.emaTempC))")
        check(r1.writeCommand == nil, "Delayed takeover blocks write on 1st sample")
        check(r1.quietWindowRemainingS > 0, "Quiet window reports remaining seconds (\(r1.quietWindowRemainingS)s)")

        // Sample 2 at uptime=17s with 88°C -> takeover happens, output strictly capped <= 50%
        let r2 = sched.step(FanSchedulerInput(
            now: 102, systemUptime: 17, rawCpuTempC: 88, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 55, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(r2.desiredTargetPct <= 50, "Quiet window clamps curve output <= 50% (got \(r2.desiredTargetPct)%)")
        check(r2.writeCommand == .percent(r2.desiredTargetPct), "First legitimate write emitted on 2nd valid sample")

        // 2 samples of 96°C must NOT bypass quiet window yet; 3rd sample >= 95°C MUST bypass & ramp 100%
        let b1 = sched.step(FanSchedulerInput(
            now: 104, systemUptime: 19, rawCpuTempC: 96, rawGpuTempC: 0,
            fan1RPM: 2500, fan2RPM: 2500, ecManualActive: true, ecSrp1: 25,
            mode: .curve, manualTargetPct: 55, curvePoints: curve, hasFanHeartbeat: false
        ))
        let b2 = sched.step(FanSchedulerInput(
            now: 106, systemUptime: 21, rawCpuTempC: 96, rawGpuTempC: 0,
            fan1RPM: 2500, fan2RPM: 2500, ecManualActive: true, ecSrp1: 25,
            mode: .curve, manualTargetPct: 55, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(!b1.overheatTriggered && !b2.overheatTriggered, "1-2 samples >=95°C do not falsely trigger overheat/bypass")
        let b3 = sched.step(FanSchedulerInput(
            now: 108, systemUptime: 23, rawCpuTempC: 97, rawGpuTempC: 0,
            fan1RPM: 2500, fan2RPM: 2500, ecManualActive: true, ecSrp1: 25,
            mode: .curve, manualTargetPct: 55, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(b3.overheatTriggered, "3rd consecutive sample >=95°C triggers overheat protection")
        check(b3.quietWindowRemainingS == 0, "3rd consecutive >=95°C bypasses boot quiet window")
        check(b3.writeCommand == .percent(100), "Emergency overheat bypasses 10s throttle and writes 100%")
    }

    static func testDelayedTakeoverAndZeroBlindAutoWrite() {
        print("-- 2. Zero Blind Write in Auto Mode --")
        let sched = FanSafetyScheduler(appStartTime: 0)
        let r = sched.step(FanSchedulerInput(
            now: 200, systemUptime: 300, rawCpuTempC: 55, rawGpuTempC: 0,
            fan1RPM: 2100, fan2RPM: 2100, ecManualActive: false, ecSrp1: 0,
            mode: .auto, manualTargetPct: 0, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
        ))
        check(r.writeCommand == nil, "Auto mode with ecManualActive=false performs ZERO sysctl writes")

        let rManual = sched.step(FanSchedulerInput(
            now: 202, systemUptime: 302, rawCpuTempC: 55, rawGpuTempC: 0,
            fan1RPM: 2500, fan2RPM: 2500, ecManualActive: true, ecSrp1: 25,
            mode: .auto, manualTargetPct: 0, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
        ))
        check(rManual.writeCommand == .auto, "Auto mode emits .auto once when EC reports manual=1")
    }

    static func testDirtyReadFilterAndOverheatConfirmation() {
        print("-- 3. EC 0x57 Dirty Read Filter (5..110°C) --")
        let sched = FanSafetyScheduler(appStartTime: 0)
        let curve = FanCurvePreset.balanced.points

        let ok1 = sched.step(FanSchedulerInput(
            now: 100, systemUptime: 200, rawCpuTempC: 52, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        // Inject 0xF2 = 242°C dirty EC 0x57 read
        let dirty1 = sched.step(FanSchedulerInput(
            now: 102, systemUptime: 202, rawCpuTempC: 242, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        // Inject 0°C dirty read
        let dirty2 = sched.step(FanSchedulerInput(
            now: 104, systemUptime: 204, rawCpuTempC: 0, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(ok1.filteredTempC == 52, "Valid 52°C accepted")
        check(dirty1.dirtyReadRejected && dirty1.filteredTempC == 52 && !dirty1.overheatTriggered, "242°C dirty read rejected, retains 52°C, zero overheat")
        check(dirty2.dirtyReadRejected && dirty2.dirtyReadCount == 2 && dirty2.writeCommand == nil, "0°C dirty read rejected, dirtyCount=2, still awaits 2nd valid sample")
    }

    static func testAsymmetricHysteresisAndOfficialThrottle() {
        print("-- 4. Asymmetric Hysteresis (5s up / 10s down) + >=10s Official Re-entry Throttle --")
        let sched = FanSafetyScheduler(appStartTime: 0)
        let curve = FanCurvePreset.balanced.points

        // Warm up 2 valid samples at 50°C -> initial curve write at t=102 (30%)
        _ = sched.step(FanSchedulerInput(
            now: 100, systemUptime: 300, rawCpuTempC: 50, rawGpuTempC: 0,
            fan1RPM: 2000, fan2RPM: 2000, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        let initWrite = sched.step(FanSchedulerInput(
            now: 102, systemUptime: 302, rawCpuTempC: 50, rawGpuTempC: 0,
            fan1RPM: 2000, fan2RPM: 2000, ecManualActive: false, ecSrp1: 0,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(initWrite.writeCommand == .percent(30), "Initial curve takeover at 50°C writes 30%")

        // Sudden heat jump to 75°C at t=104 (only 2s since write, 0s hold) -> must NOT write yet
        let earlyUp = sched.step(FanSchedulerInput(
            now: 104, systemUptime: 304, rawCpuTempC: 75, rawGpuTempC: 0,
            fan1RPM: 2300, fan2RPM: 2300, ecManualActive: true, ecSrp1: 15,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(earlyUp.writeCommand == nil, "Ramp-up held back before 5s confirm + 10s official throttle")

        // Still at 75°C at t=109 (3s hold met, but only 7s since t=102 write!) -> official >=10s throttle MUST block
        let throttledUp = sched.step(FanSchedulerInput(
            now: 109, systemUptime: 309, rawCpuTempC: 75, rawGpuTempC: 0,
            fan1RPM: 2300, fan2RPM: 2300, ecManualActive: true, ecSrp1: 16,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(throttledUp.writeCommand == nil, "Official ECFanPMIO 2.0 >=10s re-entry throttle blocks write at +7s")

        // At t=113 (+11s since write, +9s sustained heat) -> write permitted!
        let confirmedUp = sched.step(FanSchedulerInput(
            now: 113, systemUptime: 313, rawCpuTempC: 75, rawGpuTempC: 0,
            fan1RPM: 2300, fan2RPM: 2300, ecManualActive: true, ecSrp1: 16,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(confirmedUp.writeCommand != nil, "Ramp-up write fires once >=3s hold AND >=10s throttle satisfied")

        // Simulate HP EC silently overwriting srp1 down to 22 while manual=1 (target ~68% expects krpm=37)
        let srpDriftRecover = sched.step(FanSchedulerInput(
            now: 125, systemUptime: 325, rawCpuTempC: 75, rawGpuTempC: 0,
            fan1RPM: 2200, fan2RPM: 2200, ecManualActive: true, ecSrp1: 22,
            mode: .curve, manualTargetPct: 50, curvePoints: curve, hasFanHeartbeat: false
        ))
        check(srpDriftRecover.writeCommand != nil, "EC srp1 silent drift (22 vs expected krpm) triggers automatic curve re-apply")
    }

    static func testDriverMappingOfficialVsFork() {
        print("-- 5. Official ECFanPMIO 2.0 vs Fork 0.2.9 Mapping --")
        let sched = FanSafetyScheduler(appStartTime: 0)
        let offZero = sched.mapTargetForDriver(rawPct: 0, cpuTempC: 50, hasHeartbeat: false)
        let offLow = sched.mapTargetForDriver(rawPct: 15, cpuTempC: 50, hasHeartbeat: false)
        check(offZero.command == .auto && offZero.effectivePct == 0, "Official 2.0 maps 0% -> auto")
        check(offLow.command == .percent(30) && offLow.effectivePct == 30, "Official 2.0 clamps 15% -> 30%")

        let forkCoolZero = sched.mapTargetForDriver(rawPct: 0, cpuTempC: 52, hasHeartbeat: true)
        let forkWarmLow = sched.mapTargetForDriver(rawPct: 10, cpuTempC: 65, hasHeartbeat: true)
        check(forkCoolZero.command == .percent(0), "Fork 0.2.9 permits 0% when CPU <= 58°C")
        check(forkWarmLow.command == .percent(20), "Fork 0.2.9 floors <20% to 20% when CPU > 58°C")
    }

    static func testFanLockupDetection() {
        print("-- 6. EC Manual Lockup / Real Stall Detection --")
        let sched = FanSafetyScheduler(appStartTime: 0)
        // Set manual 80% at t=200
        let w = sched.step(FanSchedulerInput(
            now: 200, systemUptime: 500, rawCpuTempC: 60, rawGpuTempC: 0,
            fan1RPM: 2000, fan2RPM: 2000, ecManualActive: false, ecSrp1: 0,
            mode: .manual, manualTargetPct: 80, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
        ))
        check(w.writeCommand == .percent(80), "Manual 80% write emitted")

        // Normal spinning fan (2100 RPM) even when ecManualActive briefly drops must NOT false-alert
        let normalSpin = sched.step(FanSchedulerInput(
            now: 225, systemUptime: 525, rawCpuTempC: 62, rawGpuTempC: 0,
            fan1RPM: 2100, fan2RPM: 2100, ecManualActive: false, ecSrp1: 255,
            mode: .manual, manualTargetPct: 80, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
        ))
        check(!normalSpin.fanLockupTriggered, "Healthy spinning fan (2100 RPM) never triggers false stall popup")

        // Within 20s grace window (after re-apply at t=225 -> t=235) with 0 RPM -> must NOT trigger yet
        let g = sched.step(FanSchedulerInput(
            now: 235, systemUptime: 535, rawCpuTempC: 64, rawGpuTempC: 0,
            fan1RPM: 0, fan2RPM: 0, ecManualActive: true, ecSrp1: 44,
            mode: .manual, manualTargetPct: 80, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
        ))
        check(!g.fanLockupTriggered, "No false lockup alert inside 20s grace window")

        // Past 20s grace window with BOTH fans truly stalled at 0 RPM -> 5 consecutive ticks trigger real stall alert!
        var triggered = false
        for i in 0..<5 {
            let t = 246.0 + Double(i) * 2.0
            let out = sched.step(FanSchedulerInput(
                now: t, systemUptime: 546.0 + Double(i) * 2.0, rawCpuTempC: 66, rawGpuTempC: 0,
                fan1RPM: 0, fan2RPM: 0, ecManualActive: true, ecSrp1: 44,
                mode: .manual, manualTargetPct: 80, curvePoints: FanCurvePreset.balanced.points, hasFanHeartbeat: false
            ))
            if i < 4 {
                check(!out.fanLockupTriggered, "Stall tick \(i + 1)/5 does not alert prematurely")
            } else {
                triggered = out.fanLockupTriggered
            }
        }
        check(triggered, "5 consecutive truly stalled (<800 RPM) reads past 20s grace trigger fanLockup")
    }

    static func testParsersECFanAndSMUAndEC0xBA() {
        print("-- 7. Live Format Parsers (kern.ecfan / debug.rmb_vram_prof / kern.ecdump1 0xBA) --")
        let ecfan = HardwareParsers.parseECFan("fan1=2298 fan2=2306 cpu=49 gpu=0 t2=81 ctrl=0x0e srp1=23 srp2=23 manual=1 err=0")
        check(ecfan.fan1RPM == 2298 && ecfan.fan2RPM == 2306 && ecfan.cpuTempC == 49 && ecfan.manualActive && ecfan.srp1 == 23, "kern.ecfan parser matches live format")

        let cppcOff = HardwareParsers.parseCPPC("en=0 lowest=37 low_nl=45 nominal=76 highest=201 min=0 max=0 des=0 epp=0 est_max_mhz=0")
        let cppcOn  = HardwareParsers.parseCPPC("en=1 lowest=37 low_nl=45 nominal=76 highest=226 min=37 max=115 des=0 epp=192 est_max_mhz=3295")
        check(cppcOff.available && !cppcOff.enabled && cppcOff.maxPerf == 0, "kern.cppc parser detects cold-boot en=0 max=0")
        check(cppcOn.available && cppcOn.enabled && cppcOn.maxPerf == 115 && cppcOn.epp == 192, "kern.cppc parser reads active en=1 max=115 epp=192")
        check(abs(CPPCMapper.perfToGHz(76) - 2.52) < 0.05 && abs(CPPCMapper.perfToGHz(100) - 3.31) < 0.05 && abs(CPPCMapper.perfToGHz(120) - 3.97) < 0.05 && CPPCMapper.perfToGHz(226) == 5.40, "Silicon-calibrated CPPCMapper matches 9955HX real MHz")

        let prof = "a3tune:   workingset=0MB(orig=512MB) smuclk(ready=1 smn=1 min=1800MHz cur=2200MHz resp=1 arg=0x708)"
        check(HardwareParsers.parseRembrandtSMUClockMHz(prof) == 2200, "debug.rmb_vram_prof parser extracts cur=2200MHz")

        let dumpNormal = "A0: 00 01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F\nB0: 00 00 00 00 00 00 00 00 00 00 01 00 00 00 00 00"
        let dumpOCPC   = "B0: 10 20 30 40 50 60 70 80 90 A0 05 00 00 00 00 00"
        check(HardwareParsers.parseEC0xBAFromDump1(dumpNormal) == 0x01, "EC 0xBA parser reads 0x01 normal")
        check(HardwareParsers.parseEC0xBAFromDump1(dumpOCPC) == 0x05, "EC 0xBA parser reads 0x05 OCPC PROCHOT#")
    }

    static func testPowerClosedSumMath() {
        print("-- 8. Closed-Sum Power Breakdown (AC & Battery) --")
        var snap = TelemetrySnapshot(
            cpuTempC: 50, cpuFreqGHz: 3.3, cpuPowerW: 14.66,
            ramUsedGB: 10, ramTotalGB: 16, ramPressure: .normal,
            igpuClockMHz: 1800, igpuVramUsedMB: 200, igpuVramTotalMB: 512, igpuSpillThreshMB: 200,
            igpuGartUsedGB: 1.0, igpuGartTotalGB: 6.0, dgpuPoweredOff: true,
            dgpuTempC: 0, dgpuClockMHz: 0, dgpuMemClockMHz: 0, dgpuPState: "OFF",
            dgpuVramUsedGB: 0, dgpuVramTotalGB: 12.0, dgpuPowerW: 18.0,
            onAC: false, batteryPercent: 80, isCharging: false, batteryInstantW: 21.3, basePowerW: 7.8,
            fan1RPM: 2200, fan2RPM: 2200, fanTargetPct: 30, fanDriverName: "ECFanPMIO 2.0", hasFanHeartbeat: false,
            ec0xBAHex: "0x01", bootQuietWindowRemainingS: 0, dirtyReadCount: 0, lastPollTimeText: "1.5s"
        )
        let bat = snap.powerBreakdown(for: .igpu)
        check(bat.gpu == 0.0, "iGPU dgpuPoweredOff forces GPU power = 0.0 W")
        check(abs((bat.cpu + bat.gpu + bat.base) - bat.total) < 0.05 && bat.base >= 0, "Battery power strictly closed with zero negatives")

        snap.onAC = true
        snap.dgpuPoweredOff = false
        let ac = snap.powerBreakdown(for: .discrete)
        check(ac.gpu == 18.0 && abs((ac.cpu + ac.gpu + ac.base) - ac.total) < 0.05, "AC discrete power strictly closed")
    }

    static func testWakePolicyResolution() {
        print("-- 9. Wake Power-State Policy Resolution --")
        check(
            WakePolicyResolver.targetProfileAfterWake(onAC: false, acProfile: .balanced, batteryAutoPolicyEnabled: true, batteryAutoProfile: .eco) == .eco,
            "Wake on battery with batteryAuto=ON applies eco (never blindly overwrites to AC)"
        )
        check(
            WakePolicyResolver.targetProfileAfterWake(onAC: true, acProfile: .turbo, batteryAutoPolicyEnabled: true, batteryAutoProfile: .eco) == .turbo,
            "Wake on AC applies saved AC profile"
        )
        check(
            WakePolicyResolver.targetProfileAfterWake(onAC: false, acProfile: .office, batteryAutoPolicyEnabled: false, batteryAutoProfile: .eco) == .office,
            "Wake on battery with batteryAuto=OFF keeps active profile"
        )
    }

    static func testDeepPowerPolicyResolution() {
        print("-- 10. Deep Power Optimization Policy Resolution --")
        let batEco = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: true, igpuDynamicClockEnabled: true,
            gpuMode: .igpu, onAC: false, perfProfile: .eco,
            batteryRefreshPolicy: .hz120, savedACRefreshHz: 240
        )
        check(batEco.cc6 == 1 && batEco.aspm == 2 && batEco.gfxMaxMHz == 600 && batEco.targetRefreshHz == 120,
              "Battery iGPU resolves to CC6=1, ASPM=2, 610M=600MHz, 120Hz")

        let acBal = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: true, igpuDynamicClockEnabled: true,
            gpuMode: .igpu, onAC: true, perfProfile: .balanced,
            batteryRefreshPolicy: .hz60, savedACRefreshHz: 240
        )
        check(acBal.cc6 == 1 && acBal.aspm == 2 && acBal.gfxMaxMHz == 0 && acBal.targetRefreshHz == 240,
              "AC Balanced restores 610M=2200MHz (0) and saved 240Hz while keeping CC6+ASPM")

        let acEco = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: true, igpuDynamicClockEnabled: true,
            gpuMode: .igpu, onAC: true, perfProfile: .eco,
            batteryRefreshPolicy: .keep, savedACRefreshHz: 240
        )
        check(acEco.gfxMaxMHz == 600 && acEco.targetRefreshHz == nil,
              "AC Eco caps 610M=600MHz and .keep leaves display refresh untouched")

        let dgpuBat = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: true, igpuDynamicClockEnabled: true,
            gpuMode: .discrete, onAC: false, perfProfile: .eco,
            batteryRefreshPolicy: .hz60, savedACRefreshHz: 240
        )
        check(dgpuBat.gfxMaxMHz == 0 && dgpuBat.cc6 == 1 && dgpuBat.aspm == 2 && dgpuBat.targetRefreshHz == 60,
              "Discrete GPU mode never touches 610M SoftMax while keeping CC6+ASPM+60Hz")

        let allOff = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: false, igpuDynamicClockEnabled: false,
            gpuMode: .igpu, onAC: false, perfProfile: .eco,
            batteryRefreshPolicy: .keep, savedACRefreshHz: 240
        )
        check(allOff.cc6 == 0 && allOff.aspm == 0 && allOff.gfxMaxMHz == 0 && allOff.targetRefreshHz == nil,
              "Disabling all deep power switches cleanly reverts to stock (0/0/0/nil)")
    }
}

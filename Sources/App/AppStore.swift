import SwiftUI
import Combine

enum RuntimeMode: Equatable, Sendable {
    case live
    case readOnly
    case mock

    var isMock: Bool { self == .mock }
    var isReadOnly: Bool { self == .readOnly }
    var badgeText: String {
        switch self {
        case .live: return "实时控制"
        case .readOnly: return "只读联调"
        case .mock: return "MOCK 预览"
        }
    }
}

@MainActor
final class AppStore: ObservableObject {
    // MARK: - Appearance & Preferences (Persisted)
    @Published var themeID: ThemeID {
        didSet { UserDefaults.standard.set(themeID.rawValue, forKey: "omen.themeID") }
    }
    @Published var appearanceMode: AppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: "omen.appearanceMode") }
    }
    @Published var glassLevel: GlassEffectLevel {
        didSet { UserDefaults.standard.set(glassLevel.rawValue, forKey: "omen.glassLevel") }
    }
    @Published var glassMotionEnabled: Bool {
        didSet { UserDefaults.standard.set(glassMotionEnabled, forKey: "omen.glassMotionEnabled") }
    }
    @Published var hideMenuBarIcon: Bool {
        didSet { UserDefaults.standard.set(hideMenuBarIcon, forKey: "omen.hideMenuBarIcon") }
    }

    // MARK: - Navigation & Overlays
    @Published var route: SubRoute = .home
    @Published var lastSecondaryRoute: SubRoute = .curveEditor
    @Published var pendingGPUSwitch: GPUMode? = nil
    @Published var activeInfoTopic: InfoSheetTopic? = nil
    @Published var activeAlert: SystemAlertKind? = nil
    @Published var isAlertModalPresented: Bool = false
    @Published var statusToast: String? = nil

    // MARK: - Hardware Control State
    @Published var gpuMode: GPUMode = .igpu
    @Published var perfProfile: PerfProfile = .balanced
    @Published var savedACProfile: PerfProfile {
        didSet { UserDefaults.standard.set(savedACProfile.rawValue, forKey: "omen.acProfile") }
    }
    @Published var maxPerfValue: Int = 135
    @Published var freqCeilingGHz: Double = 3.87
    @Published var eppValue: Int = 128
    @Published var powerLimitW: Int = 55

    @Published var fanMode: FanMode {
        didSet { UserDefaults.standard.set(fanMode.rawValue, forKey: "omen.fanMode") }
    }
    @Published var manualFanPct: Double {
        didSet { UserDefaults.standard.set(manualFanPct, forKey: "omen.manualFanPct") }
    }
    @Published var fanCurvePoints: [FanCurvePoint]
    @Published var fanCurveDraft: [FanCurvePoint]

    // MARK: - Power & Sleep Policies
    @Published var lidWakeEnabled: Bool = true
    @Published var batteryAutoPolicyEnabled: Bool {
        didSet { UserDefaults.standard.set(batteryAutoPolicyEnabled, forKey: "omen.batteryAutoPolicy") }
    }
    @Published var batteryAutoProfile: PerfProfile {
        didSet { UserDefaults.standard.set(batteryAutoProfile.rawValue, forKey: "omen.batteryAutoProfile") }
    }
    @Published var autoPowerOffDGPUInIGPU: Bool = true
    @Published var deepPowerOptEnabled: Bool {
        didSet {
            UserDefaults.standard.set(deepPowerOptEnabled, forKey: "omen.deepPowerOpt")
            applyDeepPowerOptimization(applyRefresh: false)
        }
    }
    @Published var igpuDynamicClockEnabled: Bool {
        didSet {
            UserDefaults.standard.set(igpuDynamicClockEnabled, forKey: "omen.igpuDynamicClock")
            applyDeepPowerOptimization(applyRefresh: false)
        }
    }
    @Published var batteryRefreshPolicy: BatteryRefreshPolicy {
        didSet {
            UserDefaults.standard.set(batteryRefreshPolicy.rawValue, forKey: "omen.batteryRefreshPolicy")
            applyDeepPowerOptimization(applyRefresh: true)
        }
    }
    private var savedACRefreshHz: Int {
        didSet { UserDefaults.standard.set(savedACRefreshHz, forKey: "omen.savedACRefreshHz") }
    }
    private var lastECPLHealTime: TimeInterval = 0
    private var lastPowerOptHealTime: TimeInterval = 0

    // MARK: - Telemetry Snapshot
    @Published var telemetry: TelemetrySnapshot

    // MARK: - Runtime & Backend
    let runtimeMode: RuntimeMode
    var isMockMode: Bool { runtimeMode.isMock }
    var isReadOnlyMode: Bool { runtimeMode.isReadOnly }

    private let hardware: HardwareTelemetry
    private let fanScheduler: FanSafetyScheduler
    private var pollTimer: Timer?
    @Published private(set) var isPanelVisible: Bool = false
    private var isSleeping: Bool = false
    private var wakeWorkItem: DispatchWorkItem?
    private var pollInFlight: Bool = false
    private var lastObservedOnAC: Bool? = nil
    private var pendingPowerSourceWork: DispatchWorkItem? = nil
    private var pendingPowerSourceTarget: Bool? = nil
    private var tickStep: Int = 0
    private var hasSyncedInitialHardware: Bool = false

    init(runtimeMode: RuntimeMode = .live) {
        self.runtimeMode = runtimeMode
        self.hardware = HardwareTelemetry(readOnly: runtimeMode != .live)
        self.fanScheduler = FanSafetyScheduler(appStartTime: Date().timeIntervalSinceReferenceDate)

        let ud = UserDefaults.standard
        self.themeID = ThemeID(rawValue: ud.string(forKey: "omen.themeID") ?? "") ?? .sakura
        self.appearanceMode = AppearanceMode(rawValue: ud.string(forKey: "omen.appearanceMode") ?? "") ?? .system
        self.glassLevel = GlassEffectLevel(rawValue: ud.string(forKey: "omen.glassLevel") ?? "") ?? .standard
        self.glassMotionEnabled = ud.object(forKey: "omen.glassMotionEnabled") as? Bool ?? true
        self.hideMenuBarIcon = ud.object(forKey: "omen.hideMenuBarIcon") as? Bool ?? false

        self.savedACProfile = PerfProfile(rawValue: ud.string(forKey: "omen.acProfile") ?? "") ?? .balanced
        self.batteryAutoPolicyEnabled = ud.object(forKey: "omen.batteryAutoPolicy") as? Bool ?? true
        self.batteryAutoProfile = PerfProfile(rawValue: ud.string(forKey: "omen.batteryAutoProfile") ?? "") ?? .eco
        self.deepPowerOptEnabled = ud.object(forKey: "omen.deepPowerOpt") as? Bool ?? true
        self.igpuDynamicClockEnabled = ud.object(forKey: "omen.igpuDynamicClock") as? Bool ?? true
        self.batteryRefreshPolicy = BatteryRefreshPolicy(rawValue: ud.object(forKey: "omen.batteryRefreshPolicy") as? Int ?? 120) ?? .hz120
        let storedACHz = ud.integer(forKey: "omen.savedACRefreshHz")
        self.savedACRefreshHz = storedACHz >= 60 ? storedACHz : 240
        self.fanMode = FanMode(rawValue: ud.string(forKey: "omen.fanMode") ?? "") ?? .auto
        self.manualFanPct = ud.object(forKey: "omen.manualFanPct") as? Double ?? 55.0

        let initialCurve = SharedStateSync.loadCurvePoints() ?? FanCurvePreset.balanced.points
        self.fanCurvePoints = initialCurve
        self.fanCurveDraft = initialCurve

        self.telemetry = (runtimeMode == .mock)
            ? AppStore.makeInitialMockTelemetry(gpuMode: .igpu, onAC: true)
            : AppStore.makeBlankLiveTelemetry()

        if runtimeMode == .mock {
            startMockSimulation()
        } else {
            startLivePolling(visible: false)
        }
    }

    // MARK: - Panel Visibility Adaptive Polling

    func setPanelVisible(_ visible: Bool) {
        guard isPanelVisible != visible else { return }
        isPanelVisible = visible
        guard runtimeMode != .mock else { return }
        startLivePolling(visible: visible)
        if visible {
            triggerOneLivePoll(full: true)
        }
    }

    private func startLivePolling(visible: Bool) {
        pollTimer?.invalidate()
        let interval: TimeInterval = visible ? 1.5 : 2.5
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerOneLivePoll(full: visible)
            }
        }
        // Trigger immediate initial sample
        if !hasSyncedInitialHardware {
            triggerOneLivePoll(full: true)
        }
    }

    func triggerOneLivePoll(full: Bool) {
        guard runtimeMode != .mock, !pollInFlight, !isSleeping else { return }
        pollInFlight = true
        hardware.pollAsync(full: full) { [weak self] raw in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pollInFlight = false
                guard !self.isSleeping else { return }
                self.applyRawPoll(raw)
            }
        }
    }

    /// Synchronous single full read for `--dump-telemetry` CLI verification.
    func performSingleReadOnlyDump() -> String {
        let raw = hardware.pollSync(full: true)
        applyRawPoll(raw)
        return diagnosticSnapshotText()
    }

    private func applyRawPoll(_ raw: RawHardwarePoll) {
        let now = raw.timestamp.timeIntervalSinceReferenceDate
        gpuMode = raw.detectedGPUMode

        // 1. Run 4-layer anti-boot-ramp & lockup scheduler
        let schedOut = fanScheduler.step(FanSchedulerInput(
            now: now,
            systemUptime: ProcessInfo.processInfo.systemUptime,
            rawCpuTempC: raw.ecfan.available ? raw.ecfan.cpuTempC : telemetry.cpuTempC,
            rawGpuTempC: raw.ecfan.gpuTempC,
            fan1RPM: raw.ecfan.fan1RPM,
            fan2RPM: raw.ecfan.fan2RPM,
            ecManualActive: raw.ecfan.manualActive,
            ecSrp1: raw.ecfan.srp1,
            mode: fanMode,
            manualTargetPct: Int(manualFanPct.rounded()),
            curvePoints: fanCurvePoints,
            hasFanHeartbeat: raw.hasFanHeartbeat
        ))

        if let cmd = schedOut.writeCommand, runtimeMode == .live {
            hardware.writeFanAsync(cmd)
        }

        // 2. Update telemetry snapshot cleanly
        telemetry.cpuTempC = schedOut.filteredTempC.rounded()
        telemetry.fan1RPM = raw.ecfan.fan1RPM
        telemetry.fan2RPM = raw.ecfan.fan2RPM
        telemetry.hasFanHeartbeat = raw.hasFanHeartbeat
        telemetry.fanDriverName = raw.hasFanHeartbeat ? "ECFanPMIO 0.2.9" : "ECFanPMIO 2.0"
        telemetry.bootQuietWindowRemainingS = schedOut.quietWindowRemainingS
        telemetry.dirtyReadCount = schedOut.dirtyReadCount
        telemetry.dgpuPoweredOff = raw.dgpuPoweredOff
        telemetry.onAC = raw.battery.onAC
        telemetry.batteryPercent = raw.battery.percent
        telemetry.isCharging = raw.battery.isCharging
        telemetry.batteryInstantW = raw.battery.dischargeWatts

        if fanMode == .auto {
            telemetry.fanTargetPct = 0
        } else {
            telemetry.fanTargetPct = schedOut.desiredTargetPct
        }

        if raw.fullPoll {
            if let mhz = raw.cpuMHz {
                telemetry.cpuFreqGHz = ((mhz / 1000.0) * 100).rounded() / 100
            }
            if let w = raw.cpuPowerW {
                telemetry.cpuPowerW = (w * 10).rounded() / 10
            }
            telemetry.ramUsedGB = (raw.ramUsedGB * 10).rounded() / 10
            telemetry.ramTotalGB = (raw.ramTotalGB * 10).rounded() / 10
            telemetry.ramPressure = raw.ramPressure

            telemetry.igpuClockMHz = raw.igpuClockMHz
            telemetry.igpuVramUsedMB = raw.igpuVramUsedMB.rounded()
            telemetry.igpuVramTotalMB = raw.igpuVramTotalMB.rounded()
            telemetry.igpuSpillThreshMB = raw.igpuSpillThreshMB
            telemetry.igpuGartUsedGB = (raw.igpuGartUsedGB * 100).rounded() / 100
            telemetry.igpuGartTotalGB = (raw.igpuGartTotalGB * 10).rounded() / 10

            telemetry.dgpuTempC = raw.dgpuTempC.rounded()
            telemetry.dgpuClockMHz = raw.dgpuClockMHz
            telemetry.dgpuMemClockMHz = raw.dgpuMemClockMHz
            telemetry.dgpuPState = raw.dgpuPState
            telemetry.dgpuVramUsedGB = (raw.dgpuVramUsedGB * 100).rounded() / 100
            telemetry.dgpuVramTotalGB = raw.dgpuVramTotalGB
            telemetry.dgpuPowerW = (gpuMode == .igpu && raw.dgpuPoweredOff) ? 0.0 : estimateDGPUPowerW(raw: raw)
            telemetry.basePowerW = (gpuMode == .igpu) ? 7.8 : 9.4
            if raw.displayRefreshHz > 0 {
                telemetry.displayRefreshHz = raw.displayRefreshHz
                if raw.battery.onAC && raw.displayRefreshHz >= 120 {
                    savedACRefreshHz = raw.displayRefreshHz
                }
            }

            lidWakeEnabled = raw.lidWakeEnabled
            autoPowerOffDGPUInIGPU = raw.dgpuPoweredOff

            if !hasSyncedInitialHardware {
                hasSyncedInitialHardware = true
                if raw.cppc.available && raw.cppc.enabled && raw.cppc.maxPerf >= 37 {
                    maxPerfValue = raw.cppc.maxPerf
                    eppValue = raw.cppc.epp
                    freqCeilingGHz = CPPCMapper.perfToGHz(raw.cppc.maxPerf)
                    perfProfile = inferPerfProfile(maxPerf: raw.cppc.maxPerf)
                    if raw.ecpl.available, raw.ecpl.ospl >= 15 && raw.ecpl.ospl <= 55 {
                        powerLimitW = raw.ecpl.ospl
                    } else {
                        powerLimitW = perfProfile.defaultPowerLimitW
                        if runtimeMode == .live {
                            hardware.writeECPowerLimitAsync(watts: powerLimitW)
                        }
                    }
                    applyDeepPowerOptimization(applyRefresh: !raw.battery.onAC)
                } else {
                    // Cold boot (CPPC en=0, max=0): immediately apply user's saved profile for live power source
                    let bootProfile = WakePolicyResolver.targetProfileAfterWake(
                        onAC: raw.battery.onAC,
                        acProfile: savedACProfile,
                        batteryAutoPolicyEnabled: batteryAutoPolicyEnabled,
                        batteryAutoProfile: batteryAutoProfile
                    )
                    if runtimeMode == .live {
                        applyPerfProfileToHardware(bootProfile, persistAsAC: false)
                        applyDeepPowerOptimization(applyRefresh: !raw.battery.onAC)
                    } else {
                        perfProfile = bootProfile
                        maxPerfValue = bootProfile.defaultMaxPerf
                        freqCeilingGHz = CPPCMapper.perfToGHz(bootProfile.defaultMaxPerf)
                        eppValue = bootProfile.defaultEPP
                        powerLimitW = bootProfile.defaultPowerLimitW
                    }
                }
            } else if runtimeMode == .live {
                if raw.cppc.available && (!raw.cppc.enabled || raw.cppc.maxPerf < 37) {
                    // Self-heal if CPPC MSR was reset to en=0 (e.g. post-sleep/BIOS reset)
                    let healMax = max(CPPCMapper.minPerf, min(CPPCMapper.maxPerf, maxPerfValue))
                    hardware.writeCPPCAsync(minPerf: 37, maxPerf: healMax, epp: eppValue)
                }
                if raw.ecpl.available && raw.ecpl.ospl == 0 && powerLimitW >= 15 && powerLimitW <= 55 && (now - lastECPLHealTime) >= 15.0 {
                    // Self-heal HP EC silent ECPL reset back to ospl=0
                    lastECPLHealTime = now
                    hardware.writeECPowerLimitAsync(watts: powerLimitW)
                }
                let plan = DeepPowerPolicyResolver.resolve(
                    deepPowerOptEnabled: deepPowerOptEnabled,
                    igpuDynamicClockEnabled: igpuDynamicClockEnabled,
                    gpuMode: gpuMode,
                    onAC: raw.battery.onAC,
                    perfProfile: perfProfile,
                    batteryRefreshPolicy: batteryRefreshPolicy,
                    savedACRefreshHz: savedACRefreshHz
                )
                let cc6Drift = (raw.rtCstate != nil && raw.rtCstate != plan.cc6)
                let aspmDrift = (raw.aspmLevel != nil && raw.aspmLevel != plan.aspm)
                let gfxDrift = (gpuMode != .discrete && raw.gfxMaxMHz != nil && raw.gfxMaxMHz != plan.gfxMaxMHz)
                if (cc6Drift || aspmDrift || gfxDrift) && (now - lastPowerOptHealTime) >= 20.0 {
                    lastPowerOptHealTime = now
                    hardware.setPowerOptAsync(cc6: plan.cc6, aspm: plan.aspm, gfxMaxMHz: plan.gfxMaxMHz)
                }
            }

            if let ba = raw.ec0xBAValue {
                telemetry.ec0xBAHex = String(format: "0x%02X (%@)", ba, ba == 0x05 ? "PROCHOT#" : "正常")
                if ba == 0x05 && activeAlert != .ocpcThrottle {
                    triggerAlert(.ocpcThrottle, presentModal: isPanelVisible)
                }
            }
            telemetry.lastPollTimeText = "1.5s · 后台全量"
        } else {
            telemetry.lastPollTimeText = "2.5s · 隐藏省电"
        }

        // 3. Alerts from safety scheduler
        if schedOut.overheatTriggered && activeAlert != .overheat {
            triggerAlert(.overheat, presentModal: true)
        } else if schedOut.fanLockupTriggered && activeAlert != .fanLocked {
            triggerAlert(.fanLocked, presentModal: true)
        }

        // 4. Live AC <-> Battery transition handling (3s debounce filters 1s PMIO EC glitches)
        if let prevAC = lastObservedOnAC {
            if prevAC != raw.battery.onAC {
                if pendingPowerSourceTarget != raw.battery.onAC {
                    pendingPowerSourceWork?.cancel()
                    pendingPowerSourceTarget = raw.battery.onAC
                    let targetAC = raw.battery.onAC
                    let work = DispatchWorkItem { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self, !self.isSleeping else { return }
                            self.pendingPowerSourceWork = nil
                            self.pendingPowerSourceTarget = nil
                            guard self.telemetry.onAC == targetAC else { return }
                            self.lastObservedOnAC = targetAC
                            self.handlePowerSourceTransition(onAC: targetAC)
                        }
                    }
                    pendingPowerSourceWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
                }
            } else if pendingPowerSourceTarget != nil {
                pendingPowerSourceWork?.cancel()
                pendingPowerSourceWork = nil
                pendingPowerSourceTarget = nil
            }
        } else {
            lastObservedOnAC = raw.battery.onAC
        }
    }

    private func inferPerfProfile(maxPerf: Int) -> PerfProfile {
        if maxPerf <= 88 { return .eco }
        if maxPerf <= 110 { return .office }
        if maxPerf <= 150 { return .balanced }
        return .turbo
    }

    private func estimateDGPUPowerW(raw: RawHardwarePoll) -> Double {
        guard !raw.dgpuPoweredOff else { return 0.0 }
        switch raw.dgpuPState {
        case "P8": return 8.5
        case "P5": return 15.0
        case "P2": return 28.0
        case "P0":
            let clkFactor = max(0.3, min(1.0, Double(raw.dgpuClockMHz) / 2400.0))
            return ((18.0 + clkFactor * 42.0) * 10).rounded() / 10
        default:
            return raw.dgpuClockMHz > 600 ? 18.0 : 9.0
        }
    }

    // MARK: - Sleep & Wake Lifecycle (Hand EC Fan Back to Auto Before Sleep + Debounced Wake Re-Check)

    func handleSystemWillSleep(source: String = "workspace") {
        guard runtimeMode != .mock else { return }
        if isSleeping { return }
        isSleeping = true
        pendingPowerSourceWork?.cancel()
        pendingPowerSourceWork = nil
        pendingPowerSourceTarget = nil
        wakeWorkItem?.cancel()
        wakeWorkItem = nil
        pollTimer?.invalidate()
        pollTimer = nil
        fanScheduler.resetControlTracking()
        if runtimeMode == .live {
            hardware.resetFanToAutoSync(maxRetries: 3, suspendFutureWrites: true, reason: "willSleep:\(source)")
        }
    }

    func handleSystemWillNotSleep() {
        guard runtimeMode != .mock, isSleeping else { return }
        isSleeping = false
        hardware.setWritesSuspended(false)
        startLivePolling(visible: isPanelVisible)
    }

    func handleSystemWake(source: String = "workspace") {
        guard runtimeMode != .mock else { return }
        wakeWorkItem?.cancel()
        // Keep polling & fan writes suspended during 1.8s stabilization window for AppleSmartBattery / NVRM / SleepHalt
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSleeping = false
                self.hardware.setWritesSuspended(false)
                self.fanScheduler.resetControlTracking()
                let ts = ISO8601DateFormatter().string(from: Date())
                print("\(ts) [PM] didWake(\(source)) resuming after 1.8s settle")
                fflush(stdout)
                self.hardware.readBatteryPowerStateAsync { [weak self] bat in
                    Task { @MainActor [weak self] in
                        guard let self, !self.isSleeping else { return }
                        self.lastObservedOnAC = bat.onAC
                        self.telemetry.onAC = bat.onAC
                        self.telemetry.batteryPercent = bat.percent
                        self.telemetry.isCharging = bat.isCharging

                        let resolved = WakePolicyResolver.targetProfileAfterWake(
                            onAC: bat.onAC,
                            acProfile: self.savedACProfile,
                            batteryAutoPolicyEnabled: self.batteryAutoPolicyEnabled,
                            batteryAutoProfile: self.batteryAutoProfile
                        )
                        if self.runtimeMode == .live {
                            self.applyPerfProfileToHardware(resolved, persistAsAC: false)
                            self.applyDeepPowerOptimization(applyRefresh: true)
                        }
                        self.startLivePolling(visible: self.isPanelVisible)
                        self.triggerOneLivePoll(full: self.isPanelVisible)
                    }
                }
            }
        }
        wakeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    // MARK: - All-Path Safe Fan Auto-Reset (Shutdown / Termination / SIGTERM / SIGINT)

    private func handlePowerSourceTransition(onAC: Bool) {
        if batteryAutoPolicyEnabled {
            let target = WakePolicyResolver.targetProfileAfterWake(
                onAC: onAC,
                acProfile: savedACProfile,
                batteryAutoPolicyEnabled: batteryAutoPolicyEnabled,
                batteryAutoProfile: batteryAutoProfile
            )
            if runtimeMode == .live {
                applyPerfProfileToHardware(target, persistAsAC: false)
                showToast(onAC ? "已接通电源 · 恢复「\(target.label)」" : "已切至电池 · 自动切「\(target.label)」")
            }
        }
        applyDeepPowerOptimization(applyRefresh: true)
    }

    func applyDeepPowerOptimization(applyRefresh: Bool) {
        guard runtimeMode == .live else { return }
        let plan = DeepPowerPolicyResolver.resolve(
            deepPowerOptEnabled: deepPowerOptEnabled,
            igpuDynamicClockEnabled: igpuDynamicClockEnabled,
            gpuMode: gpuMode,
            onAC: telemetry.onAC,
            perfProfile: perfProfile,
            batteryRefreshPolicy: batteryRefreshPolicy,
            savedACRefreshHz: savedACRefreshHz
        )
        lastPowerOptHealTime = Date().timeIntervalSinceReferenceDate
        hardware.setPowerOptAsync(cc6: plan.cc6, aspm: plan.aspm, gfxMaxMHz: plan.gfxMaxMHz)
        if applyRefresh, let hz = plan.targetRefreshHz {
            if hardware.setMainDisplayRefreshHz(hz) {
                telemetry.displayRefreshHz = hz
            }
        }
    }

    nonisolated func performSafeFanAutoResetSync(reason: String = "terminate") {
        guard runtimeMode == .live else { return }
        hardware.resetFanToAutoSync(maxRetries: 3, suspendFutureWrites: true, reason: reason)
    }

    // MARK: - Navigation Helpers

    func push(_ destination: SubRoute) {
        if destination == .curveEditor {
            fanCurveDraft = fanCurvePoints
        }
        if destination != .home {
            lastSecondaryRoute = destination
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
            pendingGPUSwitch = nil
            route = destination
        }
    }

    func popToHome() {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
            route = .home
        }
    }

    // MARK: - User Control Actions

    func selectPerfProfile(_ profile: PerfProfile) {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截性能档位写入")
            return
        }
        applyPerfProfileToHardware(profile, persistAsAC: telemetry.onAC)
    }

    private func applyPerfProfileToHardware(_ profile: PerfProfile, persistAsAC: Bool) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            perfProfile = profile
            if persistAsAC {
                savedACProfile = profile
            }
            maxPerfValue = profile.defaultMaxPerf
            freqCeilingGHz = CPPCMapper.perfToGHz(profile.defaultMaxPerf)
            eppValue = profile.defaultEPP
            powerLimitW = profile.defaultPowerLimitW
        }
        if runtimeMode == .mock {
            syncMockTelemetryToControls()
        } else if runtimeMode == .live {
            hardware.writeCPPCAsync(minPerf: 37, maxPerf: maxPerfValue, epp: eppValue)
            hardware.writeECPowerLimitAsync(watts: powerLimitW)
            SharedStateSync.saveModeProfile(profile, readOnly: false)
            applyDeepPowerOptimization(applyRefresh: false)
        }
    }

    func updateFreqCeiling(_ ghz: Double) {
        let clamped = min(CPPCMapper.maxGHz, max(CPPCMapper.minGHz, ghz))
        freqCeilingGHz = (clamped * 100).rounded() / 100
        maxPerfValue = CPPCMapper.ghzToPerf(freqCeilingGHz)
        let matched = inferPerfProfile(maxPerf: maxPerfValue)
        if perfProfile != matched {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                perfProfile = matched
            }
        }
        if runtimeMode == .mock {
            syncMockTelemetryToControls()
        }
    }

    func commitFreqCeiling() {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截 CPPC 频率写入")
            return
        }
        let matched = inferPerfProfile(maxPerf: maxPerfValue)
        perfProfile = matched
        if telemetry.onAC {
            savedACProfile = matched
        }
        if runtimeMode == .live {
            hardware.writeCPPCAsync(minPerf: 37, maxPerf: maxPerfValue, epp: eppValue)
            SharedStateSync.saveModeProfile(matched, readOnly: false)
        }
    }

    func commitPowerLimitW(_ watts: Int) {
        powerLimitW = min(55, max(15, watts))
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截 EC 功耗墙写入")
            return
        }
        if runtimeMode == .live {
            hardware.writeECPowerLimitAsync(watts: powerLimitW)
        }
    }

    func commitEPP(_ epp: Int) {
        eppValue = min(255, max(0, epp))
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截 EPP 写入")
            return
        }
        if runtimeMode == .live {
            hardware.writeCPPCAsync(minPerf: 37, maxPerf: maxPerfValue, epp: eppValue)
        }
    }

    func setLidWake(_ enabled: Bool) {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截 LidWake 写入")
            return
        }
        lidWakeEnabled = enabled
        if runtimeMode == .live {
            hardware.setLidWakeAsync(enabled) { [weak self] res in
                Task { @MainActor [weak self] in
                    if !res.ok {
                        self?.showToast("LidWake 写入失败：\(res.output)")
                    }
                }
            }
        }
    }

    func setAutoPowerOffDGPU(_ enabled: Bool) {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截 dGPU 断电写入")
            return
        }
        autoPowerOffDGPUInIGPU = enabled
        if runtimeMode == .live {
            hardware.setDGPUOffAsync(enabled) { [weak self] res in
                Task { @MainActor [weak self] in
                    if !res.ok {
                        self?.showToast("dGPU 断电写入失败：\(res.output)")
                    }
                }
            }
        }
    }

    func selectFanMode(_ mode: FanMode) {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截风扇模式写入")
            return
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            fanMode = mode
        }
        fanScheduler.resetControlTracking()
        if runtimeMode == .mock {
            syncMockTelemetryToControls()
        } else if runtimeMode == .live {
            SharedStateSync.updateFanHold(fanMode: mode, readOnly: false)
            if mode == .auto {
                hardware.writeFanAsync(.auto)
            } else if mode == .manual {
                let mapped = fanScheduler.mapTargetForDriver(
                    rawPct: Int(manualFanPct.rounded()),
                    cpuTempC: telemetry.cpuTempC,
                    hasHeartbeat: telemetry.hasFanHeartbeat
                )
                hardware.writeFanAsync(mapped.command)
            } else if mode == .curve {
                triggerOneLivePoll(full: true)
            }
        }
    }

    func setManualFanPct(_ pct: Double) {
        let clamped = min(100, max(0, pct.rounded()))
        manualFanPct = clamped
        if runtimeMode == .mock {
            syncMockTelemetryToControls()
        }
    }

    func commitManualFanPct() {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截手动风扇写入")
            return
        }
        guard runtimeMode == .live, fanMode == .manual else { return }
        let mapped = fanScheduler.mapTargetForDriver(
            rawPct: Int(manualFanPct.rounded()),
            cpuTempC: telemetry.cpuTempC,
            hasHeartbeat: telemetry.hasFanHeartbeat
        )
        hardware.writeFanAsync(mapped.command)
    }

    func requestGPUSwitch(to target: GPUMode) {
        guard target != gpuMode else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            pendingGPUSwitch = target
        }
    }

    func cancelGPUSwitch() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            pendingGPUSwitch = nil
        }
    }

    func confirmGPUSwitch() {
        guard let target = pendingGPUSwitch else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            pendingGPUSwitch = nil
        }
        switch runtimeMode {
        case .mock:
            applyMockScenario(gpuMode: target, onAC: telemetry.onAC)
            showToast("Mock 预览：已切换至 \(target.badgeLabel)")
        case .readOnly:
            showToast("只读联调模式：已拦截切卡重启至 \(target.badgeLabel)")
        case .live:
            showToast("正在切换至 \(target.badgeLabel) 并自动复位风扇后重启…")
            hardware.switchGPUAsync(to: target) { [weak self] res in
                Task { @MainActor [weak self] in
                    if !res.ok {
                        self?.showToast("切卡失败：\(res.output)")
                    }
                }
            }
        }
    }

    func applyFanCurveDraft() {
        if runtimeMode == .readOnly {
            showToast("只读联调模式：已拦截风扇曲线写入")
            popToHome()
            return
        }
        fanCurvePoints = fanCurveDraft
        fanMode = .curve
        fanScheduler.resetControlTracking()
        if runtimeMode == .mock {
            syncMockTelemetryToControls()
        } else if runtimeMode == .live {
            SharedStateSync.saveCurvePoints(fanCurvePoints, readOnly: false)
            SharedStateSync.updateFanHold(fanMode: .curve, readOnly: false)
            triggerOneLivePoll(full: true)
        }
        showToast("已应用 6 点风扇曲线（含 4 层防狂转保护）")
        popToHome()
    }

    func resetFanCurveDraft() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            fanCurveDraft = FanCurvePreset.balanced.points
        }
    }

    func applyCurvePreset(_ preset: FanCurvePreset) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            fanCurveDraft = preset.points
        }
    }

    func evaluateCurveTargetPct(for tempC: Double, points: [FanCurvePoint]) -> Int {
        fanScheduler.evaluateCurve(tempC: tempC, points: points)
    }

    // MARK: - Alerts

    func triggerAlert(_ kind: SystemAlertKind, presentModal: Bool = true) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            activeAlert = kind
            isAlertModalPresented = presentModal
        }
        if runtimeMode == .mock {
            switch kind {
            case .overheat:
                telemetry.cpuTempC = 94.0
                telemetry.fan1RPM = 4900
                telemetry.fan2RPM = 4800
                telemetry.fanTargetPct = 100
            case .ocpcThrottle:
                telemetry.onAC = false
                telemetry.cpuFreqGHz = 0.585
                telemetry.ec0xBAHex = "0x05 (PROCHOT#)"
            case .fanLocked:
                fanMode = .manual
                manualFanPct = 80
                telemetry.fanTargetPct = 80
                telemetry.fan1RPM = 0
                telemetry.fan2RPM = 0
            }
        }
    }

    func dismissAlertModalKeepPill() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            isAlertModalPresented = false
        }
    }

    func performAlertPrimaryAction() {
        guard let kind = activeAlert else { return }
        switch kind {
        case .overheat:
            if runtimeMode != .readOnly {
                fanMode = .manual
                manualFanPct = 100
                commitManualFanPct()
                selectPerfProfile(.balanced)
            }
            if runtimeMode == .mock { telemetry.cpuTempC = 76.0 }
            showToast(runtimeMode == .readOnly ? "只读模式：已拦截紧急降温写入" : "已拉满双风扇 100% 并降回均衡档")
        case .ocpcThrottle:
            if runtimeMode != .readOnly { selectPerfProfile(.eco) }
            if runtimeMode == .mock {
                telemetry.cpuFreqGHz = 2.18
                telemetry.ec0xBAHex = "0x01 (正常)"
            }
            showToast(runtimeMode == .readOnly ? "只读模式：已拦截节能档写入" : "已切换节能档（35W / 2.52 GHz）")
        case .fanLocked:
            if runtimeMode != .readOnly {
                selectFanMode(.auto)
            }
            if runtimeMode == .mock {
                telemetry.fan1RPM = 2300
                telemetry.fan2RPM = 2200
            }
            showToast(runtimeMode == .readOnly ? "只读模式：已拦截恢复自动写入" : "已强制恢复 EC 自动控制")
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
            activeAlert = nil
            isAlertModalPresented = false
        }
    }

    func performAlertSecondaryAction() {
        guard let kind = activeAlert else { return }
        switch kind {
        case .overheat:
            if runtimeMode != .readOnly {
                fanMode = .manual
                manualFanPct = 100
                commitManualFanPct()
            }
            showToast(runtimeMode == .readOnly ? "只读模式：已拦截风扇写入" : "已将风扇设为 100%")
            dismissAlertModalKeepPill()
        case .ocpcThrottle:
            dismissAlertModalKeepPill()
            push(.diagnostics)
        case .fanLocked:
            if runtimeMode != .readOnly {
                fanMode = .manual
                manualFanPct = 80
                commitManualFanPct()
            }
            if runtimeMode == .mock {
                telemetry.fan1RPM = 4100
                telemetry.fan2RPM = 4000
            }
            showToast(runtimeMode == .readOnly ? "只读模式：已拦截风扇写入" : "已重设双风扇至 80%")
            withAnimation {
                activeAlert = nil
                isAlertModalPresented = false
            }
        }
    }

    // MARK: - Diagnostics Snapshot

    func diagnosticSnapshotText() -> String {
        let p = telemetry.powerBreakdown(for: gpuMode)
        let fanModeDesc = (fanMode == .auto)
            ? "Mode=EC 自动"
            : "Mode=\(fanMode.rawValue) Target=\(telemetry.fanTargetPct)%"
        return """
        OMEN Control Telemetry Snapshot [\(runtimeMode.badgeText)]
        Mode: \(gpuMode.badgeLabel) | Power: \(telemetry.onAC ? "AC" : "Battery \(telemetry.batteryPercent)%") (\(String(format: "%.1f", p.total))W = CPU \(String(format: "%.1f", p.cpu))W + GPU \(String(format: "%.1f", p.gpu))W + Base \(String(format: "%.1f", p.base))W)
        CPU: \(Int(telemetry.cpuTempC))°C @ \(String(format: "%.2f", telemetry.cpuFreqGHz)) GHz | CPPC Max=\(maxPerfValue) EPP=\(eppValue) PL=\(powerLimitW)W | LidWake=\(lidWakeEnabled ? 1 : 0)
        RAM: \(String(format: "%.1f", telemetry.ramUsedGB))/\(String(format: "%.1f", telemetry.ramTotalGB)) GB (\(telemetry.ramPressure.rawValue))
        iGPU 610M: \(telemetry.igpuClockMHz) MHz | UMA \(Int(telemetry.igpuVramUsedMB))/\(Int(telemetry.igpuVramTotalMB)) MB (thresh \(Int(telemetry.igpuSpillThreshMB)) MB) | GART \(String(format: "%.2f", telemetry.igpuGartUsedGB))/\(String(format: "%.1f", telemetry.igpuGartTotalGB)) GB | dGPU off=\(telemetry.dgpuPoweredOff)
        dGPU 5070: \(Int(telemetry.dgpuTempC))°C @ \(telemetry.dgpuClockMHz) MHz (\(telemetry.dgpuPState)) | VRAM \(String(format: "%.2f", telemetry.dgpuVramUsedGB))/\(String(format: "%.1f", telemetry.dgpuVramTotalGB)) GB
        Fans: \(telemetry.fanDriverName) (hb=\(telemetry.hasFanHeartbeat)) | \(fanModeDesc) | F1=\(telemetry.fan1RPM) RPM F2=\(telemetry.fan2RPM) RPM
        Safety: EC 0xBA=\(telemetry.ec0xBAHex) | BootQuiet=\(telemetry.bootQuietWindowRemainingS)s | DirtyReads=\(telemetry.dirtyReadCount) | Poll=\(telemetry.lastPollTimeText)
        """
    }

    func showToast(_ message: String) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            statusToast = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self, self.statusToast == message else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.statusToast = nil
            }
        }
    }

    // MARK: - Mock Simulation & Scenario Switching (Phase 2 QA)

    func applyMockScenario(gpuMode: GPUMode, onAC: Bool) {
        self.gpuMode = gpuMode
        self.telemetry = AppStore.makeInitialMockTelemetry(gpuMode: gpuMode, onAC: onAC)
        if !onAC && batteryAutoPolicyEnabled {
            selectPerfProfile(batteryAutoProfile)
        } else {
            syncMockTelemetryToControls()
        }
    }

    func stopMockSimulation() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func startMockSimulation() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepMockTelemetry()
            }
        }
    }

    private func stepMockTelemetry() {
        guard activeAlert == nil else { return }
        tickStep += 1
        let wave = sin(Double(tickStep) * 0.65)
        let wave2 = cos(Double(tickStep) * 0.45)

        let baseTemp: Double = {
            switch perfProfile {
            case .eco: return 43.0
            case .office: return 48.0
            case .balanced: return 54.0
            case .turbo: return 68.0
            }
        }()
        telemetry.cpuTempC = (baseTemp + wave * 2.4).rounded()
        let baseCPUW: Double = {
            switch perfProfile {
            case .eco: return 8.6
            case .office: return 13.8
            case .balanced: return 19.4
            case .turbo: return 38.2
            }
        }()
        telemetry.cpuPowerW = max(5.2, ((baseCPUW + wave2 * 1.4) * 10).rounded() / 10)
        telemetry.cpuFreqGHz = min(freqCeilingGHz, max(1.85, ((freqCeilingGHz - 0.35 + wave * 0.28) * 100).rounded() / 100))

        if gpuMode == .igpu {
            telemetry.igpuVramUsedMB = min(500, max(96, (156 + wave * 18).rounded()))
            telemetry.igpuGartUsedGB = min(5.8, max(0.9, ((1.86 + wave2 * 0.14) * 100).rounded() / 100))
            telemetry.dgpuPowerW = 0.0
        } else {
            telemetry.dgpuTempC = (57 + wave * 2.0).rounded()
            telemetry.dgpuClockMHz = 2130 + Int(wave2 * 45)
            telemetry.dgpuPowerW = max(8.0, ((26.4 + wave * 3.1) * 10).rounded() / 10)
            telemetry.dgpuVramUsedGB = min(11.6, max(1.8, ((3.42 + wave2 * 0.12) * 100).rounded() / 100))
        }

        if !telemetry.onAC {
            telemetry.batteryInstantW = ((telemetry.cpuPowerW + telemetry.dgpuPowerW + 6.4) * 10).rounded() / 10
        }

        syncMockTelemetryToControls()
    }

    private func syncMockTelemetryToControls() {
        let target: Int
        switch fanMode {
        case .auto:
            target = max(0, min(100, Int(((telemetry.cpuTempC - 38) * 1.6).rounded())))
        case .curve:
            target = evaluateCurveTargetPct(for: telemetry.cpuTempC, points: fanCurvePoints)
        case .manual:
            let pct = Int(manualFanPct.rounded())
            target = (!telemetry.hasFanHeartbeat && pct == 0) ? 0 : ((!telemetry.hasFanHeartbeat && pct > 0 && pct < 30) ? 30 : pct)
        }
        telemetry.fanTargetPct = target
        if target == 0 {
            telemetry.fan1RPM = 0
            telemetry.fan2RPM = 0
        } else {
            let rpm = 1450 + Int(Double(target) * 35.5)
            telemetry.fan1RPM = (rpm / 100) * 100
            telemetry.fan2RPM = max(0, ((rpm - 100) / 100) * 100)
        }
    }

    static func makeBlankLiveTelemetry() -> TelemetrySnapshot {
        TelemetrySnapshot(
            cpuTempC: 0,
            cpuFreqGHz: 0,
            cpuPowerW: 0,
            ramUsedGB: 0,
            ramTotalGB: 16.0,
            ramPressure: .normal,
            igpuClockMHz: 0,
            igpuVramUsedMB: 0,
            igpuVramTotalMB: 512,
            igpuSpillThreshMB: 200,
            igpuGartUsedGB: 0,
            igpuGartTotalGB: 6.0,
            dgpuPoweredOff: true,
            dgpuTempC: 0,
            dgpuClockMHz: 0,
            dgpuMemClockMHz: 0,
            dgpuPState: "OFF",
            dgpuVramUsedGB: 0,
            dgpuVramTotalGB: 12.0,
            dgpuPowerW: 0,
            onAC: true,
            batteryPercent: 100,
            isCharging: false,
            batteryInstantW: 0,
            basePowerW: 7.8,
            fan1RPM: 0,
            fan2RPM: 0,
            fanTargetPct: 0,
            fanDriverName: "ECFanPMIO",
            hasFanHeartbeat: false,
            displayRefreshHz: 0,
            ec0xBAHex: "按需未触发",
            bootQuietWindowRemainingS: 0,
            dirtyReadCount: 0,
            lastPollTimeText: "初始化中…"
        )
    }

    static func makeInitialMockTelemetry(gpuMode: GPUMode, onAC: Bool) -> TelemetrySnapshot {
        let isIGPU = (gpuMode == .igpu)
        return TelemetrySnapshot(
            cpuTempC: isIGPU ? 49 : 58,
            cpuFreqGHz: isIGPU ? 3.30 : 4.15,
            cpuPowerW: isIGPU ? 14.6 : 24.2,
            ramUsedGB: 10.8,
            ramTotalGB: 16.0,
            ramPressure: .normal,
            igpuClockMHz: 1800,
            igpuVramUsedMB: 158,
            igpuVramTotalMB: 512,
            igpuSpillThreshMB: 200,
            igpuGartUsedGB: 1.84,
            igpuGartTotalGB: 6.0,
            dgpuPoweredOff: isIGPU,
            dgpuTempC: isIGPU ? 0 : 56,
            dgpuClockMHz: isIGPU ? 0 : 2145,
            dgpuMemClockMHz: isIGPU ? 0 : 9000,
            dgpuPState: isIGPU ? "OFF" : "P0",
            dgpuVramUsedGB: isIGPU ? 0 : 3.42,
            dgpuVramTotalGB: 12.0,
            dgpuPowerW: isIGPU ? 0.0 : 26.8,
            onAC: onAC,
            batteryPercent: 86,
            isCharging: onAC,
            batteryInstantW: onAC ? 0.0 : 21.4,
            basePowerW: isIGPU ? 7.8 : 9.4,
            fan1RPM: isIGPU ? 2400 : 3100,
            fan2RPM: isIGPU ? 2300 : 3000,
            fanTargetPct: isIGPU ? 32 : 50,
            fanDriverName: "ECFanPMIO 2.0",
            hasFanHeartbeat: false,
            displayRefreshHz: 240,
            ec0xBAHex: "0x01 (正常)",
            bootQuietWindowRemainingS: 0,
            dirtyReadCount: 0,
            lastPollTimeText: "1.5s · 后台串行队列"
        )
    }
}

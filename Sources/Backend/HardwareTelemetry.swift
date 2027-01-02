import Foundation
import CoreGraphics
import IOKit
import IOKit.ps

// MARK: - Live Hardware Telemetry & Serialized Hardware Queue
// Zero main-thread blocking. Skips kernel IODelay sysctls when panel is hidden.
// Never opens NVRM in iGPU mode. Never polls kern.ecdump1 periodically.

struct RawECFanReading: Sendable {
    var available: Bool = false
    var fan1RPM: Int = 0
    var fan2RPM: Int = 0
    var cpuTempC: Double = 0
    var gpuTempC: Double = 0
    var srp1: Int = 0
    var srp2: Int = 0
    var ctrlHex: String = "0x00"
    var manualActive: Bool = false
    var err: Int = 0
}

struct RawCPPCReading: Sendable {
    var available: Bool = false
    var enabled: Bool = false
    var minPerf: Int = 37
    var maxPerf: Int = 135
    var epp: Int = 128
    var estMaxMHz: Int = 3868
}

struct RawECPLReading: Sendable {
    var available: Bool = false
    var ospl: Int = 0
    var ospt: Int = 0
}

struct RawBatteryReading: Sendable {
    var onAC: Bool = true
    var percent: Int = 100
    var isCharging: Bool = false
    var voltageV: Double = 0
    var currentA: Double = 0

    var dischargeWatts: Double {
        guard !onAC && currentA < -0.02 else { return 0 }
        return abs(voltageV * currentA)
    }
}

struct RawHardwarePoll: Sendable {
    var timestamp: Date = Date()
    var fullPoll: Bool = true
    var detectedGPUMode: GPUMode = .igpu
    var dgpuPoweredOff: Bool = true

    var ecfan = RawECFanReading()
    var cppc = RawCPPCReading()
    var ecpl = RawECPLReading()
    var hasFanHeartbeat: Bool = false
    var lidWakeEnabled: Bool = true
    var rtCstate: Int? = nil
    var aspmLevel: Int? = nil
    var gfxMaxMHz: Int? = nil

    var cpuMHz: Double? = nil
    var cpuPowerW: Double? = nil

    var ramUsedGB: Double = 0
    var ramTotalGB: Double = 16.0
    var ramPressure: MemoryPressureLevel = .normal

    var igpuClockMHz: Int = 0
    var igpuVramUsedMB: Double = 0
    var igpuVramTotalMB: Double = 512
    var igpuSpillThreshMB: Double = 200
    var igpuGartUsedGB: Double = 0
    var igpuGartTotalGB: Double = 6.0

    var dgpuTempC: Double = 0
    var dgpuClockMHz: Int = 0
    var dgpuMemClockMHz: Int = 0
    var dgpuPState: String = "OFF"
    var dgpuVramUsedGB: Double = 0
    var dgpuVramTotalGB: Double = 12.0

    var displayRefreshHz: Int = 0

    var battery = RawBatteryReading()
    var ec0xBAValue: UInt8? = nil
}

// MARK: - Pure Parsers (Unit-Testable)

enum HardwareParsers {
    static func parseECFan(_ raw: String) -> RawECFanReading {
        var r = RawECFanReading(available: true)
        for token in raw.split(separator: " ") {
            let kv = token.split(separator: "=")
            guard kv.count == 2 else { continue }
            let k = String(kv[0])
            let v = String(kv[1])
            switch k {
            case "fan1": r.fan1RPM = Int(v) ?? 0
            case "fan2": r.fan2RPM = Int(v) ?? 0
            case "cpu": r.cpuTempC = Double(v) ?? 0
            case "gpu": r.gpuTempC = Double(v) ?? 0
            case "srp1": r.srp1 = Int(v) ?? 0
            case "srp2": r.srp2 = Int(v) ?? 0
            case "ctrl": r.ctrlHex = v
            case "manual": r.manualActive = (v == "1")
            case "err": r.err = Int(v) ?? 0
            default: break
            }
        }
        return r
    }

    static func parseCPPC(_ raw: String) -> RawCPPCReading {
        guard !raw.hasPrefix("unsupported") else { return RawCPPCReading(available: false) }
        var r = RawCPPCReading(available: true)
        for token in raw.split(separator: " ") {
            let kv = token.split(separator: "=")
            guard kv.count == 2, let n = Int(kv[1]) else { continue }
            switch String(kv[0]) {
            case "en": r.enabled = (n == 1)
            case "min": r.minPerf = n
            case "max": r.maxPerf = n
            case "epp": r.epp = n
            case "est_max_mhz": r.estMaxMHz = n
            default: break
            }
        }
        return r
    }

    static func parseECPL(_ raw: String) -> RawECPLReading {
        var r = RawECPLReading(available: true)
        for token in raw.split(separator: " ") {
            let kv = token.split(separator: "=")
            guard kv.count == 2, let n = Int(kv[1]) else { continue }
            switch String(kv[0]) {
            case "ospl": r.ospl = n
            case "ospt": r.ospt = n
            default: break
            }
        }
        return r
    }

    /// Parses live SMU clock from `debug.rmb_vram_prof` (e.g. `smuclk(ready=1 smn=1 min=1800MHz cur=2200MHz ...)`).
    static func parseRembrandtSMUClockMHz(_ prof: String) -> Int? {
        for key in ["cur=", "min="] {
            if let range = prof.range(of: "smuclk(") {
                let tail = prof[range.upperBound...]
                if let kRange = tail.range(of: key) {
                    let after = tail[kRange.upperBound...]
                    let digits = after.prefix { $0.isNumber }
                    if let mhz = Int(digits), mhz > 0 {
                        return mhz
                    }
                }
            }
        }
        return nil
    }

    /// Parses byte `0xBA` (row `B0:`, column index 10) from `kern.ecdump1`.
    static func parseEC0xBAFromDump1(_ dump: String) -> UInt8? {
        for rawLine in dump.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let upper = line.uppercased()
            guard upper.hasPrefix("B0:") || upper.hasPrefix("0XB0:") else { continue }
            guard let colonIdx = upper.firstIndex(of: ":") else { continue }
            let hexTokens = upper[upper.index(after: colonIdx)...]
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            guard hexTokens.count > 10 else { continue }
            return UInt8(hexTokens[10], radix: 16)
        }
        return nil
    }
}

// MARK: - Background Serial Hardware Bridge

final class HardwareTelemetry: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.omen.control.hardware", qos: .utility)
    private let nvrm = NVRMTelemetry()

    let readOnly: Bool
    let helper: HelperBridge

    private let pageSize: Double = {
        var sz: vm_size_t = 0
        host_page_size(mach_host_self(), &sz)
        return Double(sz)
    }()

    // Cached static/semi-static detection
    private var bootArgsCache: String?
    private var hasFanHeartbeatCache: Bool?
    private var lastValidCpuMHz: Double = 0
    private var zeroFreqStreak: Int = 0
    private var lowFreqBatteryStreak: Int = 0
    private var lastEC0xBACheckTime: TimeInterval = 0
    private var lastBatteryPollTime: TimeInterval = 0
    private var cachedBattery = RawBatteryReading()
    private var writesSuspended: Bool = false

    init(readOnly: Bool) {
        self.readOnly = readOnly
        self.helper = HelperBridge(readOnly: readOnly)
    }

    deinit {
        nvrm.close()
    }

    // MARK: - Sysctl Primitives (Safe on Background Queue)

    func readSysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func readSysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 && size == MemoryLayout<Int32>.size {
            return Int(value)
        }
        if let str = readSysctlString(name), let n = Int(str) {
            return n
        }
        return nil
    }

    @discardableResult
    func writeSysctlString(_ name: String, _ value: String) -> Bool {
        guard !readOnly else {
            return false
        }
        return value.withCString { ptr in
            sysctlbyname(name, nil, nil, UnsafeMutableRawPointer(mutating: ptr), strlen(ptr)) == 0
        }
    }

    // MARK: - Async Sampling

    func pollAsync(full: Bool, completion: @escaping @Sendable (RawHardwarePoll) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.pollSync(full: full)
            completion(result)
        }
    }

    func readBatteryPowerStateAsync(completion: @escaping @Sendable (RawBatteryReading) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let b = self.readBatteryDetailed()
            self.cachedBattery = b
            self.lastBatteryPollTime = Date().timeIntervalSinceReferenceDate
            completion(b)
        }
    }

    func pollSync(full: Bool) -> RawHardwarePoll {
        var out = RawHardwarePoll()
        out.timestamp = Date()
        out.fullPoll = full

        // 0. Static/cached capability checks
        if bootArgsCache == nil {
            bootArgsCache = readSysctlString("kern.bootargs") ?? ""
        }
        if hasFanHeartbeatCache == nil {
            hasFanHeartbeatCache = (readSysctlString("kern.fanhb") != nil || readSysctlInt("kern.fanhb") != nil)
        }
        out.hasFanHeartbeat = hasFanHeartbeatCache ?? false

        let hasNvOff = bootArgsCache?.contains("-nvoff") == true
        let dgpuOffSysctl = (readSysctlInt("kern.s0halt_dgpu_off") ?? 0) == 1
        out.lidWakeEnabled = (readSysctlInt("kern.s0halt_lidwake") ?? 1) != 0

        // 1. Lightweight EC sensor read (always performed, zero IODelay)
        if let raw = readSysctlString("kern.ecfan") {
            out.ecfan = HardwareParsers.parseECFan(raw)
        }

        // 2. Battery read: always on full poll; low-frequency (10s) when hidden
        let now = Date().timeIntervalSinceReferenceDate
        if full || (now - lastBatteryPollTime) >= 10.0 {
            cachedBattery = readBatteryDetailed()
            lastBatteryPollTime = now
        }
        out.battery = cachedBattery

        // 3. Detect GPU mode & dGPU power state cleanly
        let accelInfo = full ? readIOAccelerators() : cachedAccelSummary(hasNvOff: hasNvOff)
        if hasNvOff {
            out.detectedGPUMode = .igpu
            out.dgpuPoweredOff = dgpuOffSysctl || (out.ecfan.gpuTempC <= 0)
        } else if accelInfo.hasAMD && accelInfo.hasNVIDIA {
            out.detectedGPUMode = .hybrid
            out.dgpuPoweredOff = false
        } else if accelInfo.hasNVIDIA {
            out.detectedGPUMode = .discrete
            out.dgpuPoweredOff = false
        } else {
            out.detectedGPUMode = .igpu
            out.dgpuPoweredOff = dgpuOffSysctl || (out.ecfan.gpuTempC <= 0)
        }

        // If hidden: STOP here — skip 50ms kern.cpufreq, 100ms kern.cpupower, IOAccelerator, NVRM, etc.
        if !full {
            return out
        }

        // 4. CPPC & ECPL
        if let cppcRaw = readSysctlString("kern.cppc") {
            out.cppc = HardwareParsers.parseCPPC(cppcRaw)
        }
        if let ecplRaw = readSysctlString("kern.ecpl") {
            out.ecpl = HardwareParsers.parseECPL(ecplRaw)
        }
        out.rtCstate = readSysctlInt("kern.s0halt_rt_cstate")
        out.aspmLevel = readSysctlInt("kern.s0halt_aspm_en")
        out.gfxMaxMHz = readSysctlInt("kern.s0halt_gfx_max_mhz")

        // 5. Memory + Pressure
        let mem = readMemory()
        out.ramUsedGB = mem.usedGB
        out.ramTotalGB = mem.totalGB
        out.ramPressure = mem.pressure

        // 6. Slow MSR sysctls (50ms + 100ms kernel IODelay — safe on background serial queue!)
        // Take 2 samples when first read is 0 or exceeds calibrated CPPC ceiling by >450 MHz (unpinned IODelay core migration glitch)
        let expectedCeilingMHz: Double = {
            if out.cppc.available && out.cppc.enabled && out.cppc.maxPerf >= 37 {
                return CPPCMapper.perfToGHz(out.cppc.maxPerf) * 1000.0
            }
            return 5550.0
        }()

        func readCleanCPUMHz() -> Double? {
            guard let s = readSysctlString("kern.cpufreq"), let mhz = Double(s), mhz > 100, mhz < 6200 else { return nil }
            return mhz
        }

        var sampledMHz = readCleanCPUMHz()
        if sampledMHz == nil || (sampledMHz! > expectedCeilingMHz + 450.0) {
            if let retry = readCleanCPUMHz() {
                if let first = sampledMHz {
                    sampledMHz = min(first, retry)
                } else {
                    sampledMHz = retry
                }
            }
        }
        if let mhz = sampledMHz, mhz <= expectedCeilingMHz + 500.0 {
            out.cpuMHz = mhz
            lastValidCpuMHz = mhz
            zeroFreqStreak = 0
        } else if let mhz = sampledMHz, lastValidCpuMHz <= 0 {
            out.cpuMHz = mhz
            lastValidCpuMHz = mhz
            zeroFreqStreak = 0
        } else {
            zeroFreqStreak += 1
            out.cpuMHz = (zeroFreqStreak <= 3 && lastValidCpuMHz > 0) ? lastValidCpuMHz : sampledMHz
        }

        if let wStr = readSysctlString("kern.cpupower"), let watts = Double(wStr), watts >= 0 {
            out.cpuPowerW = watts
        }

        // 7. On-Demand EC 0xBA OCPC Check (STRICTLY zero periodic polling!)
        if !out.battery.onAC, let mhz = out.cpuMHz, mhz <= 700 {
            lowFreqBatteryStreak += 1
            if lowFreqBatteryStreak >= 2 && (now - lastEC0xBACheckTime) >= 15.0 {
                lastEC0xBACheckTime = now
                if let dump = readSysctlString("kern.ecdump1") {
                    out.ec0xBAValue = HardwareParsers.parseEC0xBAFromDump1(dump)
                }
            }
        } else {
            lowFreqBatteryStreak = 0
        }

        // 8. Display refresh rate & GPU Telemetry — strictly separated iGPU vs dGPU!
        out.displayRefreshHz = readMainDisplayRefreshHz()

        if out.detectedGPUMode == .igpu || out.dgpuPoweredOff {
            // NEVER open NVRM UserClient in iGPU / -nvoff / dGPU-off mode!
            nvrm.close()

            out.igpuVramUsedMB = accelInfo.amdVramUsedMB
            out.igpuVramTotalMB = accelInfo.amdVramTotalMB > 0 ? accelInfo.amdVramTotalMB : 512.0
            out.igpuGartUsedGB = accelInfo.amdGartUsedGB
            out.igpuGartTotalGB = accelInfo.amdGartTotalGB > 0 ? accelInfo.amdGartTotalGB : 6.0

            if let thresh = readSysctlInt("debug.rmb_gtt_thresh_mb"), thresh > 0 {
                out.igpuSpillThreshMB = Double(thresh)
            }
            if let prof = readSysctlString("debug.rmb_vram_prof"),
               let smuMHz = HardwareParsers.parseRembrandtSMUClockMHz(prof) {
                out.igpuClockMHz = smuMHz
            }
            out.dgpuPState = "OFF"
            out.dgpuTempC = 0
            out.dgpuClockMHz = 0
            out.dgpuVramUsedGB = 0
        } else {
            // Active dGPU (discrete / hybrid)
            let ecGpuT = out.ecfan.gpuTempC
            out.dgpuTempC = ecGpuT > 0 ? ecGpuT : Double(readGPUTempFallback())
            out.dgpuVramUsedGB = accelInfo.nvVramUsedGB
            out.dgpuVramTotalGB = 12.0

            let nv = nvrm.sample()
            if nv.available {
                out.dgpuPState = nv.pstateLabel
                out.dgpuClockMHz = nv.coreMHz
                out.dgpuMemClockMHz = nv.memMHz
            } else {
                out.dgpuPState = "--"
            }
        }

        return out
    }

    private func readMainDisplayRefreshHz() -> Int {
        guard let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return 0 }
        let hz = mode.refreshRate
        return hz > 0.5 ? Int(hz.rounded()) : 0
    }

    @discardableResult
    func setMainDisplayRefreshHz(_ targetHz: Int) -> Bool {
        guard !readOnly, targetHz >= 50 else { return false }
        let did = CGMainDisplayID()
        guard let cur = CGDisplayCopyDisplayMode(did) else { return false }
        let curHz = cur.refreshRate
        if abs(curHz - Double(targetHz)) < 1.5 {
            return true
        }
        guard let modes = CGDisplayCopyAllDisplayModes(did, nil) as? [CGDisplayMode] else { return false }
        for mode in modes {
            if mode.width == cur.width &&
               mode.height == cur.height &&
               mode.pixelWidth == cur.pixelWidth &&
               mode.pixelHeight == cur.pixelHeight &&
               abs(mode.refreshRate - Double(targetHz)) < 1.5 {
                return CGDisplaySetDisplayMode(did, mode, nil) == .success
            }
        }
        return false
    }

    // MARK: - Serialized Hardware Writes (Strictly Gated by !readOnly)

    func writeCPPCAsync(minPerf: Int, maxPerf: Int, epp: Int, completion: (@Sendable (Bool) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let clampedMin = min(max(minPerf, 37), 226)
            let clampedMax = min(max(maxPerf, clampedMin), 236)
            let clampedEPP = min(max(epp, 0), 255)
            let ok = self.writeSysctlString("kern.cppc_set", "\(clampedMin):\(clampedMax):\(clampedEPP)")
            completion?(ok)
        }
    }

    func writeECPowerLimitAsync(watts: Int, completion: (@Sendable (Bool) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let w = min(max(watts, 15), 55)
            let ok = self.writeSysctlString("kern.ecpl_set", "\(w)")
            completion?(ok)
        }
    }

    func writeFanAsync(_ cmd: FanWriteCommand, completion: (@Sendable (Bool) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            guard !self.writesSuspended else {
                completion?(false)
                return
            }
            let ok = self.writeSysctlString("kern.ecfan_set", cmd.sysctlPayload)
            completion?(ok)
        }
    }

    func setWritesSuspended(_ suspended: Bool) {
        queue.sync {
            self.writesSuspended = suspended
        }
    }

    func setLidWakeAsync(_ enabled: Bool, completion: (@Sendable (HelperResult) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let res = self.helper.setLidWake(enabled)
            completion?(res)
        }
    }

    func setDGPUOffAsync(_ enabled: Bool, completion: (@Sendable (HelperResult) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let res = self.helper.setDGPUOff(enabled)
            completion?(res)
        }
    }

    func setPowerOptAsync(cc6: Int, aspm: Int, gfxMaxMHz: Int, completion: (@Sendable (HelperResult) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let res = self.helper.setPowerOpt(cc6: cc6, aspm: aspm, gfxMaxMHz: gfxMaxMHz)
            completion?(res)
        }
    }

    func switchGPUAsync(to mode: GPUMode, completion: (@Sendable (HelperResult) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let res = self.helper.switchGPU(to: mode)
            completion?(res)
        }
    }

    /// Synchronous all-path safety reset (sleep / shutdown / app termination / SIGTERM / SIGINT).
    /// Serializes on the hardware queue so no already-queued writeFanAsync can overwrite auto after return.
    /// Verifies BOTH manual=0 AND ctrl=0x00 with up to 3 retries.
    @discardableResult
    func resetFanToAutoSync(maxRetries: Int = 3, suspendFutureWrites: Bool = false, reason: String = "exit") -> Bool {
        guard !readOnly else { return true }
        return queue.sync {
            if suspendFutureWrites {
                self.writesSuspended = true
            }
            var verified = false
            var lastRaw = ""
            for attempt in 1...max(1, maxRetries) {
                _ = self.writeSysctlString("kern.ecfan_set", "auto")
                Thread.sleep(forTimeInterval: 0.12)
                if let raw = self.readSysctlString("kern.ecfan") {
                    lastRaw = raw
                    let parsed = HardwareParsers.parseECFan(raw)
                    if !parsed.manualActive && parsed.ctrlHex.lowercased() == "0x00" {
                        verified = true
                        self.logLifecycle("[PM] resetFanToAuto(\(reason)) verified on attempt \(attempt): \(raw)")
                        break
                    }
                }
            }
            if !verified {
                self.logLifecycle("[PM] WARN resetFanToAuto(\(reason)) unverified after \(maxRetries) attempts: \(lastRaw)")
            }
            return verified
        }
    }

    private func logLifecycle(_ msg: String) {
        let ts = ISO8601DateFormatter().string(from: Date())
        print("\(ts) \(msg)")
        fflush(stdout)
    }

    // MARK: - Private IORegistry / Mach Readers

    private struct AccelInfo {
        var hasAMD = false
        var hasNVIDIA = false
        var amdVramUsedMB: Double = 0
        var amdVramTotalMB: Double = 512
        var amdGartUsedGB: Double = 0
        var amdGartTotalGB: Double = 6.0
        var nvVramUsedGB: Double = 0
    }

    private func cachedAccelSummary(hasNvOff: Bool) -> AccelInfo {
        var a = AccelInfo()
        a.hasAMD = hasNvOff
        a.hasNVIDIA = !hasNvOff
        return a
    }

    private func readIOAccelerators() -> AccelInfo {
        var info = AccelInfo()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else {
            return info
        }
        defer { IOObjectRelease(iter) }

        var entry = IOIteratorNext(iter)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iter)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(entry, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }

            let ioClass = (dict["IOClass"] as? String) ?? ""
            let isAMD = ioClass.localizedCaseInsensitiveContains("AMD") || ioClass.localizedCaseInsensitiveContains("Radeon")
            let isNV = ioClass.localizedCaseInsensitiveContains("NV") || ioClass.localizedCaseInsensitiveContains("GeForce")

            let ps = dict["PerformanceStatistics"] as? [String: Any]
            let acc = dict["PerformanceStatisticsAccum"] as? [String: Any]

            if isAMD {
                info.hasAMD = true
                let stats = ps ?? acc ?? [:]
                if let usedBytes = (stats["inUseVidMemoryBytes"] as? NSNumber)?.doubleValue {
                    info.amdVramUsedMB = max(info.amdVramUsedMB, usedBytes / 1_048_576.0)
                    if let freeBytes = (stats["vramFreeBytes"] as? NSNumber)?.doubleValue, usedBytes + freeBytes > 0 {
                        info.amdVramTotalMB = ((usedBytes + freeBytes) / 1_048_576.0).rounded()
                    }
                }
                if let gartUsed = (stats["gartUsedBytes"] as? NSNumber)?.doubleValue ?? (stats["inUseSysMemoryBytes"] as? NSNumber)?.doubleValue {
                    info.amdGartUsedGB = max(info.amdGartUsedGB, gartUsed / 1_073_741_824.0)
                }
                if let gartSize = (stats["gartSizeBytes"] as? NSNumber)?.doubleValue, gartSize > 0 {
                    info.amdGartTotalGB = gartSize / 1_073_741_824.0
                }
            } else if isNV {
                info.hasNVIDIA = true
                if let usedBytes = (acc?["inUseVidMemoryBytes"] as? NSNumber)?.doubleValue ?? (ps?["inUseVidMemoryBytes"] as? NSNumber)?.doubleValue {
                    info.nvVramUsedGB = max(info.nvVramUsedGB, usedBytes / 1_073_741_824.0)
                }
            }
        }
        return info
    }

    private func readGPUTempFallback() -> Int {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("GPUTemp"))
        guard svc != 0 else { return 0 }
        defer { IOObjectRelease(svc) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any],
              let centi = dict["Temperature"] as? NSNumber else { return 0 }
        let deg = Int((centi.doubleValue / 100.0).rounded())
        return (deg > 0 && deg < 130) ? deg : 0
    }

    private func readMemory() -> (usedGB: Double, totalGB: Double, pressure: MemoryPressureLevel) {
        let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, total, .normal) }
        let usedPages = Double(stats.active_count + stats.wire_count + stats.compressor_page_count)
        let usedGB = usedPages * pageSize / 1_073_741_824.0

        var pressureVal: Int32 = 1
        var pSize = MemoryLayout<Int32>.size
        let pLevel: MemoryPressureLevel
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureVal, &pSize, nil, 0) == 0 {
            switch pressureVal {
            case 4: pLevel = .critical
            case 2: pLevel = .warn
            default: pLevel = .normal
            }
        } else {
            let ratio = usedGB / max(1, total)
            pLevel = ratio >= 0.88 ? .critical : (ratio >= 0.78 ? .warn : .normal)
        }
        return (usedGB, total, pLevel)
    }

    private func readBatteryDetailed() -> RawBatteryReading {
        var r = RawBatteryReading()
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                if let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                   let cap = d[kIOPSCurrentCapacityKey] as? Int,
                   let maxc = d[kIOPSMaxCapacityKey] as? Int, maxc > 0 {
                    r.percent = min(100, max(0, cap * 100 / maxc))
                }
            }
        }
        if let t = IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() as? String {
            r.onAC = (t == "AC Power")
        }

        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                if let mv = dict["Voltage"] as? Int, mv > 0 {
                    r.voltageV = Double(mv) / 1000.0
                }
                if let rawAmp = dict["InstantAmperage"] as? NSNumber {
                    r.currentA = Double(rawAmp.int64Value) / 1000.0
                } else if let rawAmp = dict["Amperage"] as? NSNumber {
                    r.currentA = Double(rawAmp.int64Value) / 1000.0
                }
                if let chg = dict["IsCharging"] as? Bool {
                    r.isCharging = chg
                }
                if let ext = dict["ExternalConnected"] as? Bool {
                    r.onAC = ext
                }
            }
        }
        return r
    }
}

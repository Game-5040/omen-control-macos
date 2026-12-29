import Foundation
import IOKit

// MARK: - Rootless NVIDIA Blackwell Telemetry via NullMoth NVRM UserClient
// IMPORTANT: Must NEVER be opened in iGPU (-nvoff / dGPU powered off) mode to prevent Mach port churn.

struct NVRMGpuSample: Equatable, Sendable {
    var available: Bool = false
    var pstate: Int = -1         // 0=P0, 2=P2, 8=P8, -1=unknown
    var coreMHz: Int = 0         // GPC clock MHz
    var memMHz: Int = 0          // MCLK MHz
    var xbarMHz: Int = 0         // XBAR clock MHz
    var sysMHz: Int = 0          // SYS clock MHz

    var pstateLabel: String {
        pstate >= 0 ? "P\(pstate)" : "--"
    }
}

final class NVRMTelemetry {
    private var conn: io_connect_t = 0
    private var hClient: UInt32 = 0
    private let hDevice: UInt32 = 0x00800001
    private let hSubDevice: UInt32 = 0x20800001
    private var clkBuf = [UInt8](repeating: 0, count: 6024)
    private var opened = false

    private struct NVOS64 {
        var hRoot: UInt32 = 0
        var hObjectParent: UInt32 = 0
        var hObjectNew: UInt32 = 0
        var hClass: UInt32 = 0
        var pAllocParms: UInt64 = 0
        var paramsSize: UInt32 = 0
        var status: UInt32 = 0
    }

    private struct NVOS54 {
        var hClient: UInt32 = 0
        var hObject: UInt32 = 0
        var cmd: UInt32 = 0
        var flags: UInt32 = 0
        var params: UInt64 = 0
        var paramsSize: UInt32 = 0
        var status: UInt32 = 0
    }

    private struct NVOS00 {
        var hRoot: UInt32 = 0
        var hObjectParent: UInt32 = 0
        var hObjectOld: UInt32 = 0
        var status: UInt32 = 0
    }

    private struct NV0080Alloc {
        var deviceId: UInt32 = 0
        var hClientShare: UInt32 = 0
        var hTargetClient: UInt32 = 0
        var hTargetDevice: UInt32 = 0
        var flags: UInt32 = 0
        var pad: UInt32 = 0
        var vaSpaceSize: UInt64 = 0
        var vaStartInternal: UInt64 = 0
        var vaLimitInternal: UInt64 = 0
        var vaMode: UInt32 = 0
        var pad2: UInt32 = 0
    }

    private struct NV2080Alloc {
        var subDeviceId: UInt32 = 0
    }

    deinit {
        close()
    }

    private func nvEsc(_ esc: UInt32, _ ptr: UnsafeMutableRawPointer, _ len: Int) -> Bool {
        guard conn != 0 else { return false }
        var inScalar: UInt64 = UInt64(esc)
        var outLen: Int = len
        let kr = IOConnectCallMethod(conn, 1, &inScalar, 1, ptr, len, nil, nil, ptr, &outLen)
        return kr == KERN_SUCCESS
    }

    private func rmCtrl(hObject: UInt32, cmd: UInt32, params: UnsafeMutableRawPointer, size: UInt32) -> UInt32 {
        var p = NVOS54(
            hClient: hClient,
            hObject: hObject,
            cmd: cmd,
            flags: 0,
            params: UInt64(UInt(bitPattern: params)),
            paramsSize: size,
            status: 0
        )
        let ok = withUnsafeMutableBytes(of: &p) { raw in
            nvEsc(0x2A, raw.baseAddress!, raw.count)
        }
        return ok ? p.status : 0xFFFF_FFFF
    }

    private func ensureOpen() -> Bool {
        if opened && conn != 0 && hClient != 0 { return true }
        close()

        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("NVRM"))
        guard svc != 0 else { return false }
        var c: io_connect_t = 0
        let kr = IOServiceOpen(svc, mach_task_self_, 0, &c)
        IOObjectRelease(svc)
        guard kr == KERN_SUCCESS, c != 0 else { return false }
        conn = c

        var aRoot = NVOS64(hClass: 0x41)
        let rootOK = withUnsafeMutableBytes(of: &aRoot) { raw in
            nvEsc(0x2B, raw.baseAddress!, raw.count)
        }
        guard rootOK, aRoot.status == 0, aRoot.hObjectNew != 0 else {
            close()
            return false
        }
        hClient = aRoot.hObjectNew

        var devP = NV0080Alloc()
        let devOK = withUnsafeMutableBytes(of: &devP) { dpRaw -> Bool in
            var aDev = NVOS64(
                hRoot: hClient,
                hObjectParent: hClient,
                hObjectNew: hDevice,
                hClass: 0x80,
                pAllocParms: UInt64(UInt(bitPattern: dpRaw.baseAddress!)),
                paramsSize: UInt32(dpRaw.count),
                status: 0
            )
            let ok = withUnsafeMutableBytes(of: &aDev) { raw in
                nvEsc(0x2B, raw.baseAddress!, raw.count)
            }
            return ok && aDev.status == 0
        }
        guard devOK else {
            close()
            return false
        }

        var subP = NV2080Alloc()
        let subOK = withUnsafeMutableBytes(of: &subP) { spRaw -> Bool in
            var aSub = NVOS64(
                hRoot: hClient,
                hObjectParent: hDevice,
                hObjectNew: hSubDevice,
                hClass: 0x2080,
                pAllocParms: UInt64(UInt(bitPattern: spRaw.baseAddress!)),
                paramsSize: UInt32(spRaw.count),
                status: 0
            )
            let ok = withUnsafeMutableBytes(of: &aSub) { raw in
                nvEsc(0x2B, raw.baseAddress!, raw.count)
            }
            return ok && aSub.status == 0
        }
        guard subOK else {
            close()
            return false
        }

        opened = true
        return true
    }

    func close() {
        if conn != 0 && hClient != 0 {
            var fr = NVOS00(hRoot: hClient, hObjectParent: hClient, hObjectOld: hClient, status: 0)
            _ = withUnsafeMutableBytes(of: &fr) { raw in
                nvEsc(0x29, raw.baseAddress!, raw.count)
            }
        }
        if conn != 0 {
            IOServiceClose(conn)
            conn = 0
        }
        hClient = 0
        opened = false
    }

    func sample() -> NVRMGpuSample {
        var out = NVRMGpuSample()
        guard ensureOpen() else { return out }

        var psMask: UInt32 = 0
        let psSt = withUnsafeMutableBytes(of: &psMask) { raw in
            rmCtrl(hObject: hSubDevice, cmd: 0x20802068, params: raw.baseAddress!, size: 4)
        }
        if psSt == 0 && psMask != 0 {
            out.available = true
            out.pstate = psMask.trailingZeroBitCount
        }

        clkBuf.withUnsafeMutableBytes { raw in
            memset(raw.baseAddress!, 0, raw.count)
            let st = rmCtrl(hObject: hSubDevice, cmd: 0x20801037, params: raw.baseAddress!, size: UInt32(raw.count))
            if st == 0 {
                let u32 = raw.bindMemory(to: UInt32.self)
                let count = Int(u32[0])
                let latest = Int(u32[2])
                if count > 0 {
                    let idx = (latest >= 0 && latest < 250) ? latest : 0
                    let base = 6 + idx * 6
                    if base + 5 < u32.count {
                        let gpc = Int(u32[base + 2]) / 1000
                        let mclk = Int(u32[base + 3]) / 1000
                        let xbar = Int(u32[base + 4]) / 1000
                        let sys = Int(u32[base + 5]) / 1000
                        if gpc > 0 || mclk > 0 {
                            out.available = true
                            out.coreMHz = gpc
                            out.memMHz = mclk
                            out.xbarMHz = xbar
                            out.sysMHz = sys
                        }
                    }
                }
            }
        }

        if !out.available {
            close()
        }
        return out
    }
}

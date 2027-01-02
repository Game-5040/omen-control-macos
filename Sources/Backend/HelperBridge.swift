import Foundation

// MARK: - Whitelisted Privileged Helper Bridge
// Invokes `/usr/bin/sudo -n /usr/local/libexec/omen-control-helper <cmd> [args...]`
// Strictly blocked when `readOnly == true` or `mockMode == true`.

struct HelperResult: Sendable {
    let ok: Bool
    let exitCode: Int32
    let output: String
}

final class HelperBridge: @unchecked Sendable {
    static let helperPath = "/usr/local/libexec/omen-control-helper"
    let readOnly: Bool

    init(readOnly: Bool) {
        self.readOnly = readOnly
    }

    var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: Self.helperPath)
    }

    func run(_ args: [String]) -> HelperResult {
        guard !readOnly else {
            return HelperResult(ok: false, exitCode: -1, output: "[READONLY] blocked helper call: \(args.joined(separator: " "))")
        }
        guard isInstalled else {
            return HelperResult(ok: false, exitCode: 127, output: "特权 Helper 未安装（\(Self.helperPath)），请在 Phase 4 运行 install.sh 安装")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        proc.arguments = ["-n", Self.helperPath] + args

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return HelperResult(ok: proc.terminationStatus == 0, exitCode: proc.terminationStatus, output: text)
        } catch {
            return HelperResult(ok: false, exitCode: -2, output: error.localizedDescription)
        }
    }

    func setLidWake(_ enabled: Bool) -> HelperResult {
        run(["set-lidwake", enabled ? "1" : "0"])
    }

    func setDGPUOff(_ enabled: Bool) -> HelperResult {
        run(["set-dgpu-off", enabled ? "1" : "0"])
    }

    func setPowerOpt(cc6: Int, aspm: Int, gfxMaxMHz: Int) -> HelperResult {
        run(["set-power-opt", "\(cc6)", "\(aspm)", "\(gfxMaxMHz)"])
    }

    func switchGPU(to mode: GPUMode) -> HelperResult {
        run(["switch-gpu", mode.rawValue])
    }
}

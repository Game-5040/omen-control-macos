import SwiftUI
import AppKit

struct DiagnosticsView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool

    var body: some View {
        VStack(spacing: 10) {
                // Telemetry & Driver Status Table
                BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.primary)
                            Text("实时内核接口与硬件状态")
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Spacer()
                            Text(store.runtimeMode.badgeText)
                                .font(.system(size: 9.2, weight: .bold))
                                .foregroundStyle(store.runtimeMode == .live ? palette.coolInk : palette.warn)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(store.runtimeMode == .live ? palette.coolSoft : palette.warnSoft))
                        }

                        Divider().overlay(palette.border.opacity(0.6))

                        diagRow("风扇驱动", "\(store.telemetry.fanDriverName) · 心跳 \(store.telemetry.hasFanHeartbeat ? "有" : "无")")
                        diagRow("当前显卡模式", store.gpuMode.badgeLabel)
                        diagRow("610M SMU 时钟", "\(store.telemetry.igpuClockMHz) MHz · UMA 溢出线 \(Int(store.telemetry.igpuSpillThreshMB)) MB")
                        diagRow("RTX 5070 供电", store.telemetry.dgpuPoweredOff ? "已物理断电 (01:00.0=0xffff)" : "供电激活 (\(store.telemetry.dgpuPState) · \(Int(store.telemetry.dgpuTempC))°C)")
                        diagRow("CPPC / EC 功耗墙", "Max \(store.maxPerfValue) · EPP \(store.eppValue) · PL \(store.powerLimitW)W")
                        diagRow("EC 0xBA (按需检测)", store.telemetry.ec0xBAHex)
                        diagRow("开机静音保护窗", store.telemetry.bootQuietWindowRemainingS > 0 ? "剩余 \(store.telemetry.bootQuietWindowRemainingS)s (封顶 ≤50%)" : "已结束（正常温控）")
                        diagRow("EC 0x57 脏读过滤", "已拦截 \(store.telemetry.dirtyReadCount) 次异常值")
                        diagRow("轮询调度", store.telemetry.lastPollTimeText)
                    }
                }

                // Copy Snapshot Button
                Button {
                    let text = store.diagnosticSnapshotText()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    store.showToast("已复制诊断快照到剪贴板")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("复制诊断快照")
                            .font(.system(size: 11.8, weight: .semibold))
                    }
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        Capsule()
                            .fill(palette.pillBg)
                            .overlay(Capsule().strokeBorder(palette.border.opacity(0.9), lineWidth: 1))
                    )
                    .omenGlassSurface(
                        enabled: useNativeGlass,
                        tint: palette.primary.opacity(0.12),
                        clear: true,
                        interactive: true,
                        fallbackFill: .clear,
                        fallbackBorder: .clear,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                // Phase 2 Interactive QA Switcher (Mock Mode Only)
                if store.isMockMode {
                    BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("联调场景快速切换（Mock 模式）")
                                .font(.system(size: 10.8, weight: .semibold))
                                .foregroundStyle(palette.muted)

                            HStack(spacing: 6) {
                                qaChip("核显 · AC") { store.applyMockScenario(gpuMode: .igpu, onAC: true) }
                                qaChip("核显 · 电池") { store.applyMockScenario(gpuMode: .igpu, onAC: false) }
                                qaChip("独显 · 240Hz") { store.applyMockScenario(gpuMode: .discrete, onAC: true) }
                            }

                            HStack(spacing: 6) {
                                qaChip("高温告警", tint: palette.alert) { store.triggerAlert(.overheat, presentModal: true) }
                                qaChip("OCPC 限频", tint: palette.warn) { store.triggerAlert(.ocpcThrottle, presentModal: true) }
                                qaChip("风扇锁死", tint: palette.hot) { store.triggerAlert(.fanLocked, presentModal: true) }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(12)
        }

    private func diagRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.muted)
                .frame(width: 108, alignment: .leading)
            Text(value)
                .font(.system(size: 10.2, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.text)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
    }

    private func qaChip(_ title: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        let color = tint ?? palette.primary
        return Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Capsule().fill(color.opacity(0.14)))
                .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}

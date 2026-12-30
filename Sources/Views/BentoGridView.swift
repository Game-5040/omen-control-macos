import SwiftUI

struct BentoGridView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let animateSheen: Bool
    let reduceMotion: Bool

    var body: some View {
        VStack(spacing: 8) {
            // Top Row: CPU+RAM | Dynamic Single GPU Slot (equal fixed height)
            HStack(spacing: 8) {
                cpuRamCard
                    .frame(maxWidth: .infinity, minHeight: 126, maxHeight: 126)
                gpuCard
                    .frame(maxWidth: .infinity, minHeight: 126, maxHeight: 126)
            }

            // Bottom Row: Whole-System Power | Dual Fans (equal fixed height)
            HStack(spacing: 8) {
                powerCard
                    .frame(maxWidth: .infinity, minHeight: 118, maxHeight: 118)
                dualFanCard
                    .frame(maxWidth: .infinity, minHeight: 118, maxHeight: 118)
            }
        }
    }

    // MARK: - Top Left: CPU & RAM

    private var cpuRamCard: some View {
        let t = store.telemetry
        let tempColor: Color = t.cpuTempC >= 85 ? palette.alert : (t.cpuTempC >= 70 ? palette.hot : palette.primary)
        let ramHigh = t.ramUsedRatio >= 0.85

        return BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 6) {
                // Header
                HStack(spacing: 5) {
                    CPUChipIcon(color: palette.primary, size: 12)
                    Text("CPU · 9955HX")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                }

                // Temp + Freq pill
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(Int(t.cpuTempC))°C")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tempColor)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Text(String(format: "%.2f GHz", t.cpuFreqGHz))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(palette.primarySoft))
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                // RAM label + bar
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("内存")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.muted)
                        Spacer(minLength: 2)
                        Text(String(format: "%.1f/%.0f GB · %d%%", t.ramUsedGB, t.ramTotalGB, Int((t.ramUsedRatio * 100).rounded())))
                            .font(.system(size: 9.8, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(ramHigh ? palette.warn : palette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                    }

                    LiquidGlassProgressBar(
                        progress: t.ramUsedRatio,
                        startColor: ramHigh ? palette.warn : palette.cool,
                        endColor: ramHigh ? palette.hot : palette.primary,
                        trackColor: palette.track,
                        borderColor: palette.border,
                        height: 7,
                        animateSheen: animateSheen,
                        isDark: palette.isDark
                    )
                }

                // Footer
                HStack(spacing: 4) {
                    Text(String(format: "可用 %.1f GB", t.ramFreeGB))
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                    Spacer(minLength: 2)
                    Text("压力 \(t.ramPressure.rawValue)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(t.ramPressure == .normal ? palette.coolInk : palette.warn)
                }
            }
        }
    }

    // MARK: - Top Right: Dynamic Single GPU Slot

    private var gpuCard: some View {
        BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            if store.gpuMode == .igpu {
                igpuContent
            } else {
                dgpuContent
            }
        }
    }

    private var igpuContent: some View {
        let t = store.telemetry
        let gartHighPressure = t.igpuGartRatio >= 0.70
        let combinedHighPressure = t.igpuVramRatio >= 0.90 && gartHighPressure
        let tick = t.igpuSpillThreshMB / max(1, t.igpuVramTotalMB)

        return VStack(alignment: .leading, spacing: 5) {
            // Header
            HStack(spacing: 4) {
                GPUGeometricIcon(isDiscrete: false, color: palette.cool, size: 11)
                Text("核显 610M")
                    .font(.system(size: 10.2, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("5070 断电")
                    .font(.system(size: 8.8, weight: .semibold))
                    .foregroundStyle(palette.coolInk)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(palette.coolSoft))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }

            // Clock + Refresh + Info button
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(t.igpuClockMHz))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.coolInk)
                Text("MHz")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.muted)
                Text("· \(t.displayRefreshLabel)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.coolInk.opacity(0.85))
                Spacer(minLength: 2)
                infoIconButton(topic: .igpuMemory)
            }

            // Bar 1: Dedicated UMA 512 MB with 200 MB spill threshold tick
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 2) {
                    Text("专用显存")
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.muted)
                    Spacer(minLength: 2)
                    Text("\(String(Int(t.igpuVramUsedMB))) / \(String(Int(t.igpuVramTotalMB))) MB")
                        .font(.system(size: 9.2, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(combinedHighPressure ? palette.warn : palette.text)
                        .lineLimit(1)
                }
                LiquidGlassProgressBar(
                    progress: t.igpuVramRatio,
                    startColor: combinedHighPressure ? palette.warn : palette.cool,
                    endColor: combinedHighPressure ? palette.hot : palette.primary,
                    trackColor: palette.track,
                    borderColor: palette.border,
                    height: 6.5,
                    tickRatio: tick,
                    tickColor: palette.muted,
                    animateSheen: animateSheen,
                    isDark: palette.isDark
                )
            }

            // Bar 2: Shared GART 6.0 GB
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 2) {
                    Text("共享显存")
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.muted)
                    Spacer(minLength: 2)
                    Text(String(format: "%.2f / %.1f GB", t.igpuGartUsedGB, t.igpuGartTotalGB))
                        .font(.system(size: 9.2, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(gartHighPressure ? palette.warn : palette.text)
                        .lineLimit(1)
                }
                LiquidGlassProgressBar(
                    progress: t.igpuGartRatio,
                    startColor: gartHighPressure ? palette.primary : palette.cool.opacity(0.82),
                    endColor: gartHighPressure ? palette.hot : palette.cool,
                    trackColor: palette.track,
                    borderColor: palette.border,
                    height: 6.5,
                    animateSheen: animateSheen,
                    isDark: palette.isDark
                )
            }
        }
    }

    private var dgpuContent: some View {
        let t = store.telemetry
        let vramHigh = t.dgpuVramRatio >= 0.85

        return VStack(alignment: .leading, spacing: 6) {
            // Header
            HStack(spacing: 4) {
                GPUGeometricIcon(isDiscrete: true, color: palette.hot, size: 11.5)
                Text(store.gpuMode == .hybrid ? "混合 · 5070" : "独显 · 5070")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(t.dgpuPState) · \(t.displayRefreshLabel)")
                    .font(.system(size: 8.8, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.hotInk)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(palette.hotSoft))
                    .lineLimit(1)
            }

            // Temp + Clock + Info button
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(String(Int(t.dgpuTempC)))°C")
                    .font(.system(size: 19.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.hot)
                    .fixedSize(horizontal: true, vertical: false)
                Text("\(String(t.dgpuClockMHz)) MHz")
                    .font(.system(size: 9.2, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.hotInk)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(palette.hotSoft))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                infoIconButton(topic: .dgpuMemory)
            }

            Spacer(minLength: 2)

            // Single 12 GB VRAM bar
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                    Text("专用显存")
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(palette.muted)
                    Spacer(minLength: 2)
                    Text(String(format: "%.2f / %.1f GB", t.dgpuVramUsedGB, t.dgpuVramTotalGB))
                        .font(.system(size: 9.8, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(vramHigh ? palette.warn : palette.text)
                        .lineLimit(1)
                }
                LiquidGlassProgressBar(
                    progress: t.dgpuVramRatio,
                    startColor: palette.primary,
                    endColor: palette.hot,
                    trackColor: palette.track,
                    borderColor: palette.border,
                    height: 7.5,
                    animateSheen: animateSheen,
                    isDark: palette.isDark
                )
            }

            // Footer
            HStack(spacing: 4) {
                Text("16 GB Static BAR1 · GDDR7")
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Bottom Left: Whole-System Power

    private var powerCard: some View {
        let p = store.telemetry.powerBreakdown(for: store.gpuMode)
        let isIGPUOff = (store.gpuMode == .igpu && store.telemetry.dgpuPoweredOff)
        let segments: [PowerSegmentItem] = [
            PowerSegmentItem(id: "cpu", watts: p.cpu, colorA: palette.primary, colorB: palette.primary.opacity(0.82)),
            PowerSegmentItem(id: "gpu", watts: p.gpu, colorA: palette.hot, colorB: palette.hot.opacity(0.84)),
            PowerSegmentItem(id: "base", watts: p.base, colorA: palette.cool, colorB: palette.cool.opacity(0.82))
        ]

        return BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.primary)
                    Text("整机功耗")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.muted)
                    infoIconButton(topic: .powerModel)
                    Spacer(minLength: 2)
                    Text(String(format: "%.1f W", p.total))
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                }

                LiquidGlassSegmentedPowerBar(
                    segments: segments,
                    trackColor: palette.track,
                    borderColor: palette.border,
                    isDark: palette.isDark,
                    height: 8.5
                )

                VStack(spacing: 3.5) {
                    powerLegendRow(
                        dot: palette.primary,
                        label: isIGPUOff ? "CPU/APU" : "CPU",
                        value: String(format: "%.1f W", p.cpu)
                    )
                    powerLegendRow(
                        dot: isIGPUOff ? palette.muted.opacity(0.45) : palette.hot,
                        label: "GPU",
                        value: isIGPUOff ? "0.0 W · 断电" : String(format: "%.1f W", p.gpu),
                        mutedValue: isIGPUOff
                    )
                    powerLegendRow(
                        dot: palette.cool,
                        label: "基线",
                        value: String(format: "%.1f W", p.base)
                    )
                }
            }
        }
    }

    private func powerLegendRow(dot: Color, label: String, value: String, mutedValue: Bool = false) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dot)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 9.8, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(mutedValue ? palette.muted : palette.text)
                .lineLimit(1)
        }
    }

    // MARK: - Bottom Right: Dual Fan Speed

    private var dualFanCard: some View {
        let t = store.telemetry
        let maxRPM: Double = 5200.0
        let f1Ratio = min(1, max(0, Double(t.fan1RPM) / maxRPM))
        let f2Ratio = min(1, max(0, Double(t.fan2RPM) / maxRPM))

        return BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 6) {
                // Header
                HStack(spacing: 4) {
                    SpinningFanIcon(rpm: max(t.fan1RPM, t.fan2RPM), tint: palette.cool, reduceMotion: reduceMotion, size: 12)
                    Text("双风扇转速")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.muted)
                    Spacer(minLength: 2)
                    Text(store.fanMode == .auto ? "EC 自动" : store.fanMode.label)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(store.fanMode == .manual ? palette.hotInk : palette.coolInk)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(store.fanMode == .manual ? palette.hotSoft : palette.coolSoft)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }

                // F1 CPU & F2 GPU rows
                VStack(spacing: 6) {
                    fanMetricRow(label: "F1 CPU", rpm: t.fan1RPM, ratio: f1Ratio, tint: palette.cool)
                    fanMetricRow(label: "F2 GPU", rpm: t.fan2RPM, ratio: f2Ratio, tint: store.gpuMode == .igpu ? palette.cool : palette.hot)
                }

                Spacer(minLength: 1)

                // Footer
                HStack(spacing: 3) {
                    Text(store.fanMode == .auto ? "EC 自动" : "目标 \(t.fanTargetPct)%")
                        .font(.system(size: 9.2, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(store.fanMode == .auto ? palette.coolInk : palette.text)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·")
                        .font(.system(size: 9.2))
                        .foregroundStyle(palette.muted)
                    Text(t.fanDriverName)
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
    }

    private func fanMetricRow(label: String, rpm: Int, ratio: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                SpinningFanIcon(rpm: rpm, tint: tint, reduceMotion: reduceMotion, size: 12)
                Text(label)
                    .font(.system(size: 9.6, weight: .medium))
                    .foregroundStyle(palette.muted)
                Spacer(minLength: 2)
                Text("\(String(rpm)) RPM")
                    .font(.system(size: 10.2, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
            }
            LiquidGlassProgressBar(
                progress: ratio,
                startColor: palette.cool,
                endColor: ratio > 0.78 ? palette.hot : palette.primary,
                trackColor: palette.track,
                borderColor: palette.border,
                height: 5.5,
                animateSheen: false,
                isDark: palette.isDark
            )
        }
    }

    // MARK: - Info Button

    private func infoIconButton(topic: InfoSheetTopic) -> some View {
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                store.activeInfoTopic = topic
            }
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.muted)
                .frame(width: 16, height: 16)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("查看说明")
    }
}

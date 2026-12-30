import SwiftUI

struct PerformanceCardView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool
    let animateSheen: Bool

    var body: some View {
        BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 7) {
                // Header
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primary)
                    Text("性能模式")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Spacer()
                    Text("Max \(store.maxPerfValue) · EPP \(store.eppValue)")
                        .font(.system(size: 9.8, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(palette.primarySoft))
                }

                // 4-way Liquid Glass Segmented Switch
                LiquidGlassSegmentedControl(
                    options: PerfProfile.allCases.map { profile in
                        LiquidGlassSegmentOption(
                            value: profile,
                            title: profile.label,
                            tint: profile == .eco ? palette.cool : (profile == .turbo ? palette.hot : palette.primary)
                        )
                    },
                    selection: Binding(
                        get: { store.perfProfile },
                        set: { store.selectPerfProfile($0) }
                    ),
                    palette: palette,
                    useNativeGlass: useNativeGlass,
                    height: 29,
                    fontSize: 11
                )

                // Frequency Ceiling Slider
                VStack(spacing: 2) {
                    HStack {
                        Text("最高加速频率上限")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.muted)
                        Spacer()
                        Text(String(format: "%.2f GHz", store.freqCeilingGHz))
                            .font(.system(size: 10.8, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(store.freqCeilingGHz >= 4.6 ? palette.hotInk : palette.primaryInk)
                    }

                    LiquidGlassSlider(
                        value: Binding(
                            get: { store.freqCeilingGHz },
                            set: { store.updateFreqCeiling($0) }
                        ),
                        range: CPPCMapper.minGHz...CPPCMapper.maxGHz,
                        step: 0.05,
                        startColor: palette.cool,
                        endColor: store.freqCeilingGHz >= 4.6 ? palette.hot : palette.primary,
                        palette: palette,
                        useNativeGlass: useNativeGlass,
                        animateSheen: animateSheen,
                        valueLabel: { String(format: "%.2f GHz", $0) },
                        onEditingEnded: { _ in store.commitFreqCeiling() }
                    )
                }
            }
        }
    }
}

struct CoolingFanCardView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool
    let animateSheen: Bool
    let reduceMotion: Bool

    private let presets: [Double] = [0, 30, 55, 80, 100]

    private var fanHeaderStatusText: String {
        switch store.fanMode {
        case .auto: return "EC 自动"
        case .curve: return "目标 \(store.telemetry.fanTargetPct)%"
        case .manual:
            let pct = Int(store.manualFanPct.rounded())
            return (pct == 0 && !store.telemetry.hasFanHeartbeat) ? "EC 自动" : "目标 \(store.telemetry.fanTargetPct)%"
        }
    }

    private var fanHeaderStatusInk: Color {
        switch store.fanMode {
        case .auto: return palette.coolInk
        case .curve: return palette.primaryInk
        case .manual: return palette.hotInk
        }
    }

    private var fanHeaderStatusBg: Color {
        switch store.fanMode {
        case .auto: return palette.coolSoft
        case .curve: return palette.primarySoft
        case .manual: return palette.hotSoft
        }
    }

    var body: some View {
        BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 8) {
                // Header + 3-way Fan Mode Segmented Control
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        SpinningFanIcon(
                            rpm: max(store.telemetry.fan1RPM, store.telemetry.fan2RPM),
                            tint: palette.cool,
                            reduceMotion: reduceMotion,
                            size: 12.5
                        )
                        Text("散热风扇")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(fanHeaderStatusText)
                            .font(.system(size: 9.2, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(fanHeaderStatusInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(fanHeaderStatusBg))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Spacer(minLength: 4)

                    LiquidGlassSegmentedControl(
                        options: FanMode.allCases.map { mode in
                            LiquidGlassSegmentOption(
                                value: mode,
                                title: mode.label,
                                tint: mode == .manual ? palette.hot : (mode == .curve ? palette.primary : palette.cool)
                            )
                        },
                        selection: Binding(
                            get: { store.fanMode },
                            set: { store.selectFanMode($0) }
                        ),
                        palette: palette,
                        useNativeGlass: useNativeGlass,
                        height: 27,
                        fontSize: 10.8
                    )
                    .frame(width: 162)
                }

                // STRICT FIXED-HEIGHT STAGE (88 pt): Zero height jump across Auto / Curve / Manual
                ZStack {
                    switch store.fanMode {
                    case .auto:
                        autoStage
                    case .curve:
                        curveMiniStage
                    case .manual:
                        manualStage
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88)
            }
        }
    }

    // MARK: - Stage 1: Auto

    private var autoStage: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(palette.coolSoft)
                    .frame(width: 36, height: 36)
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.coolInk)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("EC 固件自动温控运行中")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Spacer()
                    Text("\(Int(store.telemetry.cpuTempC))°C")
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.coolInk)
                }
                Text("不写入手动控制位，避免 0x00→0x0e 重进脉冲；关机与退出时自动确认归还 EC。")
                    .font(.system(size: 9.8, weight: .regular))
                    .foregroundStyle(palette.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(palette.cardSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.border.opacity(0.75), lineWidth: 0.85)
                )
        )
    }

    // MARK: - Stage 2: 1:1 Mini Fan Curve Canvas

    private var curveMiniStage: some View {
        Button {
            store.push(.curveEditor)
        } label: {
            ZStack(alignment: .topLeading) {
                MiniFanCurveCanvas(
                    points: store.fanCurvePoints,
                    currentTempC: store.telemetry.cpuTempC,
                    palette: palette,
                    reduceMotion: reduceMotion
                )

                HStack(spacing: 3) {
                    Text("编辑曲线")
                        .font(.system(size: 9.8, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(palette.pillBg))
                .overlay(Capsule().strokeBorder(palette.border.opacity(0.8), lineWidth: 0.75))
                .padding(.leading, 36)
                .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(palette.cardSubtle)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(palette.border.opacity(0.8), lineWidth: 0.85)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Stage 3: Manual Slider + 5 Presets + Driver Hint

    private var manualStage: some View {
        let pctInt = Int(store.manualFanPct.rounded())
        let driverHint: String = store.telemetry.hasFanHeartbeat
            ? "心跳驱动：>58°C 自动下限 20%，支持 0–100% 平滑调速"
            : "原版驱动：0% 交由 EC 自动，手动有效范围 30–100%"

        return VStack(spacing: 5) {
            HStack(spacing: 8) {
                LiquidGlassSlider(
                    value: Binding(
                        get: { store.manualFanPct },
                        set: { store.setManualFanPct($0) }
                    ),
                    range: 0...100,
                    step: 5,
                    startColor: palette.cool,
                    endColor: pctInt >= 80 ? palette.hot : palette.primary,
                    palette: palette,
                    useNativeGlass: useNativeGlass,
                    animateSheen: animateSheen,
                    valueLabel: { "\(Int($0.rounded()))%" },
                    onEditingEnded: { _ in store.commitManualFanPct() }
                )

                Text(pctInt == 0 && !store.telemetry.hasFanHeartbeat ? "自动" : "\(pctInt)%")
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(pctInt >= 80 ? palette.hotInk : palette.primaryInk)
                    .frame(width: 38, alignment: .trailing)
            }

            // 5 preset chips
            HStack(spacing: 5) {
                ForEach(presets, id: \.self) { val in
                    let selected = Int(store.manualFanPct.rounded()) == Int(val)
                    Button {
                        store.setManualFanPct(val)
                        store.commitManualFanPct()
                    } label: {
                        Text("\(Int(val))%")
                            .font(.system(size: 10, weight: selected ? .bold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(selected ? (val >= 80 ? palette.hotInk : palette.primaryInk) : palette.muted)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(
                                Capsule().fill(
                                    selected
                                        ? (val >= 80 ? palette.hotSoft : palette.primarySoft)
                                        : palette.track.opacity(0.85)
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    selected ? (val >= 80 ? palette.hot.opacity(0.55) : palette.primary.opacity(0.55)) : palette.border.opacity(0.6),
                                    lineWidth: 0.8
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Single-line driver capability hint
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .font(.system(size: 9))
                    .foregroundStyle(palette.muted)
                Text(driverHint)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(palette.cardSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.border.opacity(0.75), lineWidth: 0.85)
                )
        )
    }
}

// MARK: - 1:1 Mini Fan Curve Canvas

struct MiniFanCurveCanvas: View {
    let points: [FanCurvePoint]
    let currentTempC: Double
    let palette: ThemePalette
    let reduceMotion: Bool

    @State private var pulse = false

    private let minT: Double = 35
    private let maxT: Double = 95

    private func exactCurvePct(at tempC: Double, sorted: [FanCurvePoint]) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if tempC <= sorted.first!.tempC { return sorted.first!.speedPct }
        if tempC >= sorted.last!.tempC { return sorted.last!.speedPct }
        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if tempC >= a.tempC && tempC <= b.tempC {
                let span = max(0.001, b.tempC - a.tempC)
                return a.speedPct + ((tempC - a.tempC) / span) * (b.speedPct - a.speedPct)
            }
        }
        return sorted.last!.speedPct
    }

    var body: some View {
        GeometryReader { geo in
            let padL: CGFloat = 31
            let padR: CGFloat = 10
            let padT: CGFloat = 12
            let padB: CGFloat = 16
            let plotW = max(1, geo.size.width - padL - padR)
            let plotH = max(1, geo.size.height - padT - padB)

            let sorted = points.sorted { $0.tempC < $1.tempC }
            let mapped: [CGPoint] = sorted.map { pt in
                let nx = min(1, max(0, (pt.tempC - minT) / (maxT - minT)))
                let ny = min(1, max(0, pt.speedPct / 100.0))
                return CGPoint(x: padL + plotW * nx, y: padT + plotH * (1 - ny))
            }

            let clampedTemp = min(maxT, max(minT, currentTempC))
            let onCurvePct = exactCurvePct(at: clampedTemp, sorted: sorted)
            let curX = padL + plotW * ((clampedTemp - minT) / (maxT - minT))
            let curY = padT + plotH * (1 - min(1, max(0, onCurvePct / 100.0)))

            ZStack {
                // Pure SwiftUI Path layers (avoids SwiftUI.Canvas Metal gradient corruption on NVMTLDriver)
                Path { p in
                    for yStep in [0.0, 0.5, 1.0] {
                        let y = padT + plotH * (1 - yStep)
                        p.move(to: CGPoint(x: padL, y: y))
                        p.addLine(to: CGPoint(x: padL + plotW, y: y))
                    }
                }
                .stroke(palette.border.opacity(0.45), style: StrokeStyle(lineWidth: 0.7, dash: [2, 3]))

                if mapped.count >= 2 {
                    Path { area in
                        area.move(to: mapped[0])
                        for p in mapped.dropFirst() {
                            area.addLine(to: p)
                        }
                        area.addLine(to: CGPoint(x: mapped.last!.x, y: padT + plotH))
                        area.addLine(to: CGPoint(x: mapped.first!.x, y: padT + plotH))
                        area.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.primary.opacity(palette.isDark ? 0.26 : 0.20),
                                palette.cool.opacity(palette.isDark ? 0.10 : 0.08),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { curve in
                        curve.move(to: mapped[0])
                        for p in mapped.dropFirst() {
                            curve.addLine(to: p)
                        }
                    }
                    .stroke(
                        LinearGradient(
                            colors: [palette.cool, palette.primary, palette.hot],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                    )

                    ForEach(Array(mapped.enumerated()), id: \.offset) { _, pt in
                        Circle()
                            .fill(palette.card)
                            .frame(width: 5.2, height: 5.2)
                            .overlay(Circle().strokeBorder(palette.primary, lineWidth: 1.4))
                            .position(pt)
                    }
                }

                // Axis ticks
                VStack(alignment: .trailing) {
                    Text("100%").lineLimit(1)
                    Spacer()
                    Text("50%").lineLimit(1)
                    Spacer()
                    Text("0%").lineLimit(1)
                }
                .font(.system(size: 7.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.muted.opacity(0.85))
                .frame(width: 27, alignment: .trailing)
                .padding(.top, 8)
                .padding(.bottom, 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                HStack {
                    Text("35°C")
                    Spacer()
                    Text("65°C")
                    Spacer()
                    Text("95°C")
                }
                .font(.system(size: 7.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.muted.opacity(0.85))
                .padding(.leading, padL - 4)
                .padding(.trailing, padR - 2)
                .padding(.bottom, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                // Live pulsing operating point
                ZStack {
                    if !reduceMotion {
                        Circle()
                            .fill(palette.primary.opacity(pulse ? 0.08 : 0.34))
                            .frame(width: pulse ? 18 : 9, height: pulse ? 18 : 9)
                    }
                    Circle()
                        .fill(palette.primary)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.4))
                }
                .position(x: curX, y: curY)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                var resetTx = Transaction()
                resetTx.disablesAnimations = true
                withTransaction(resetTx) {
                    pulse = false
                }
            } else {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}

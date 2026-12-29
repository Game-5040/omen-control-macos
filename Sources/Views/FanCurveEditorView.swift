import SwiftUI

struct FanCurveEditorView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool

    @State private var activePointIndex: Int? = nil

    private let minT: Double = 35
    private let maxT: Double = 95

    var body: some View {
        VStack(spacing: 10) {
            // Presets row
            HStack(spacing: 6) {
                Text("快捷预设")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.muted)
                Spacer()
                ForEach(FanCurvePreset.allCases) { preset in
                    Button {
                        store.applyCurvePreset(preset)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(palette.primaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule()
                                    .fill(palette.pillBg)
                                    .overlay(Capsule().strokeBorder(palette.border.opacity(0.85), lineWidth: 0.9))
                            )
                            .omenGlassSurface(
                                enabled: useNativeGlass,
                                tint: palette.primary.opacity(0.10),
                                clear: true,
                                interactive: true,
                                fallbackFill: .clear,
                                fallbackBorder: .clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Interactive 6-point Draggable Canvas
            BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("6 点温控曲线（拖拽节点微调）")
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(palette.text)
                        Spacer()
                        Text("当前 \(Int(store.telemetry.cpuTempC))°C → \(store.evaluateCurveTargetPct(for: store.telemetry.cpuTempC, points: store.fanCurveDraft))%")
                            .font(.system(size: 10.2, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.primaryInk)
                    }

                    interactiveCanvas
                        .frame(height: 215)
                }
            }

            // 6 Points Summary Chips
            BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("节点坐标列表")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.muted)

                    VStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 6) {
                                ForEach(0..<3, id: \.self) { col in
                                    let idx = row * 3 + col
                                    if idx < store.fanCurveDraft.count {
                                        let pt = store.fanCurveDraft[idx]
                                        let isActive = activePointIndex == idx
                                        HStack(spacing: 4) {
                                            Text("P\(idx + 1)")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(isActive ? palette.primaryInk : palette.muted)
                                            Spacer(minLength: 2)
                                            Text("\(Int(pt.tempC))°·\(Int(pt.speedPct))%")
                                                .font(.system(size: 10, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(palette.text)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isActive ? palette.primarySoft : palette.cardSubtle)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(isActive ? palette.primary.opacity(0.6) : palette.border.opacity(0.6), lineWidth: 0.85)
                                                )
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 4-Layer Anti-Ramp Protection Summary
            BentoCard(palette: palette, padding: 10, cornerRadius: 14) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.cool)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("内置 4 层防开机狂转保护")
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(palette.text)
                        Text("开机 60s 静音窗封顶 ≤50% · 过滤 EC 0x57 越界脏读 · EMA 平滑 + 升档 5s / 降档 10s 迟滞 · ≥10s 重进节流。")
                            .font(.system(size: 9.6, weight: .regular))
                            .foregroundStyle(palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Spacer(minLength: 0)

            // Bottom Action Row
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        store.resetFanCurveDraft()
                    } label: {
                        Text("重置默认")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(
                                Capsule()
                                    .fill(palette.pillBg)
                                    .overlay(Capsule().strokeBorder(palette.border.opacity(0.9), lineWidth: 1))
                            )
                            .omenGlassSurface(
                                enabled: useNativeGlass,
                                tint: nil,
                                clear: true,
                                interactive: true,
                                fallbackFill: .clear,
                                fallbackBorder: .clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.applyFanCurveDraft()
                    } label: {
                        Text("保存并应用曲线")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [palette.primary, palette.hot.opacity(0.9)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
    }

    private var interactiveCanvas: some View {
        GeometryReader { geo in
            let padL: CGFloat = 30
            let padR: CGFloat = 12
            let padT: CGFloat = 16
            let padB: CGFloat = 20
            let plotW = max(1, geo.size.width - padL - padR)
            let plotH = max(1, geo.size.height - padT - padB)

            let points = store.fanCurveDraft
            let sortedPts = points.sorted { $0.tempC < $1.tempC }
            let screenPts: [CGPoint] = points.map { pt in
                let nx = min(1, max(0, (pt.tempC - minT) / (maxT - minT)))
                let ny = min(1, max(0, pt.speedPct / 100.0))
                return CGPoint(x: padL + plotW * nx, y: padT + plotH * (1 - ny))
            }

            let curTemp = min(maxT, max(minT, store.telemetry.cpuTempC))
            let curPct: Double = {
                guard !sortedPts.isEmpty else { return 0 }
                if curTemp <= sortedPts.first!.tempC { return sortedPts.first!.speedPct }
                if curTemp >= sortedPts.last!.tempC { return sortedPts.last!.speedPct }
                for i in 0..<(sortedPts.count - 1) {
                    let a = sortedPts[i]
                    let b = sortedPts[i + 1]
                    if curTemp >= a.tempC && curTemp <= b.tempC {
                        let span = max(0.001, b.tempC - a.tempC)
                        return a.speedPct + ((curTemp - a.tempC) / span) * (b.speedPct - a.speedPct)
                    }
                }
                return sortedPts.last!.speedPct
            }()
            let curX = padL + plotW * ((curTemp - minT) / (maxT - minT))
            let curY = padT + plotH * (1 - min(1, max(0, curPct / 100.0)))

            ZStack {
                // Pure SwiftUI Path layers (100% compatible with both AMD 610M and NullMoth RTX 5070 NVMTLDriver)
                Path { p in
                    for pct in stride(from: 0.0, through: 100.0, by: 25.0) {
                        let y = padT + plotH * (1 - pct / 100.0)
                        p.move(to: CGPoint(x: padL, y: y))
                        p.addLine(to: CGPoint(x: padL + plotW, y: y))
                    }
                }
                .stroke(palette.border.opacity(0.45), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))

                Path { p in
                    for temp in stride(from: 40.0, through: 90.0, by: 10.0) {
                        let x = padL + plotW * ((temp - minT) / (maxT - minT))
                        p.move(to: CGPoint(x: x, y: padT))
                        p.addLine(to: CGPoint(x: x, y: padT + plotH))
                    }
                }
                .stroke(palette.border.opacity(0.35), style: StrokeStyle(lineWidth: 0.7, dash: [2, 3]))

                if screenPts.count >= 2 {
                    Path { area in
                        area.move(to: screenPts[0])
                        for pt in screenPts.dropFirst() {
                            area.addLine(to: pt)
                        }
                        area.addLine(to: CGPoint(x: screenPts.last!.x, y: padT + plotH))
                        area.addLine(to: CGPoint(x: screenPts.first!.x, y: padT + plotH))
                        area.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.primary.opacity(palette.isDark ? 0.26 : 0.22),
                                palette.cool.opacity(palette.isDark ? 0.10 : 0.08),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { curve in
                        curve.move(to: screenPts[0])
                        for pt in screenPts.dropFirst() {
                            curve.addLine(to: pt)
                        }
                    }
                    .stroke(
                        LinearGradient(
                            colors: [palette.cool, palette.primary, palette.hot],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                    )
                }

                // Current live operating dot
                Circle()
                    .fill(palette.cool)
                    .frame(width: 7.5, height: 7.5)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.4))
                    .position(x: curX, y: curY)

                // Y-axis labels
                VStack {
                    Text("100%")
                    Spacer()
                    Text("75%")
                    Spacer()
                    Text("50%")
                    Spacer()
                    Text("25%")
                    Spacer()
                    Text("0%")
                }
                .font(.system(size: 8.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.muted)
                .frame(width: 26, alignment: .trailing)
                .padding(.top, padT - 4)
                .padding(.bottom, padB - 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                // X-axis labels
                HStack {
                    Text("35°C")
                    Spacer()
                    Text("55°C")
                    Spacer()
                    Text("75°C")
                    Spacer()
                    Text("95°C")
                }
                .font(.system(size: 8.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.muted)
                .padding(.leading, padL)
                .padding(.trailing, padR)
                .padding(.bottom, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                // Draggable handles
                ForEach(Array(points.enumerated()), id: \.element.id) { idx, pt in
                    let pos = screenPts[idx]
                    let isSelected = activePointIndex == idx
                    let handleSize: CGFloat = isSelected ? 18 : 13

                    Circle()
                        .fill(isSelected ? palette.primary : palette.card)
                        .frame(width: handleSize, height: handleSize)
                        .overlay(
                            Circle()
                                .strokeBorder(isSelected ? Color.white : palette.primary, lineWidth: isSelected ? 2 : 2)
                        )
                        .shadow(color: palette.primary.opacity(isSelected ? 0.45 : 0.2), radius: isSelected ? 6 : 2)
                        .position(pos)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { drag in
                                    activePointIndex = idx
                                    let rawTemp = minT + ((drag.location.x - padL) / plotW) * (maxT - minT)
                                    let rawPct = (1.0 - (drag.location.y - padT) / plotH) * 100.0

                                    let prevTemp = idx > 0 ? store.fanCurveDraft[idx - 1].tempC + 3 : minT
                                    let nextTemp = idx < points.count - 1 ? store.fanCurveDraft[idx + 1].tempC - 3 : maxT
                                    let prevPct = idx > 0 ? store.fanCurveDraft[idx - 1].speedPct : 0
                                    let nextPct = idx < points.count - 1 ? store.fanCurveDraft[idx + 1].speedPct : 100

                                    let clampedT = min(nextTemp, max(prevTemp, rawTemp.rounded()))
                                    let clampedP = min(nextPct, max(prevPct, (rawPct / 2).rounded() * 2))

                                    store.fanCurveDraft[idx].tempC = clampedT
                                    store.fanCurveDraft[idx].speedPct = clampedP
                                }
                                .onEnded { _ in
                                    activePointIndex = nil
                                }
                        )

                    if isSelected {
                        Text("\(Int(pt.tempC))°C · \(Int(pt.speedPct))%")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.text)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .omenGlassSurface(
                                enabled: useNativeGlass,
                                tint: palette.primary.opacity(0.18),
                                clear: false,
                                interactive: false,
                                fallbackFill: palette.card,
                                fallbackBorder: palette.border,
                                in: Capsule()
                            )
                            .position(
                                x: min(max(padL + 36, pos.x), geo.size.width - 42),
                                y: max(14, pos.y - 22)
                            )
                    }
                }
            }
        }
    }
}

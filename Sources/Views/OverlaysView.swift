import SwiftUI

struct InfoOverlayView: View {
    let topic: InfoSheetTopic
    let palette: ThemePalette
    let useNativeGlass: Bool
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(palette.isDark ? 0.45 : 0.22)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: iconName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accentColor)
                    Text(titleText)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.text)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.muted)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(palette.track))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 7) {
                    ForEach(bulletLines, id: \.self) { line in
                        HStack(alignment: .top, spacing: 6) {
                            Circle()
                                .fill(accentColor)
                                .frame(width: 4.5, height: 4.5)
                                .padding(.top, 5)
                            Text(line)
                                .font(.system(size: 10.8, weight: .regular))
                                .foregroundStyle(palette.text.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Button("知道了", action: onClose)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(Capsule().fill(palette.primarySoft))
                    .buttonStyle(.plain)
            }
            .padding(14)
            .frame(width: 320)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(palette.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(accentColor.opacity(0.6), lineWidth: 1.1)
                    )
            )
            .omenGlassSurface(
                enabled: useNativeGlass,
                tint: accentColor.opacity(0.10),
                clear: true,
                interactive: true,
                fallbackFill: .clear,
                fallbackBorder: .clear,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.18), radius: 18, y: 8)
        }
    }

    private var iconName: String {
        switch topic {
        case .igpuMemory: return "display"
        case .dgpuMemory: return "square.stack.3d.up"
        case .powerModel: return "bolt.fill"
        }
    }

    private var accentColor: Color {
        switch topic {
        case .igpuMemory: return palette.cool
        case .dgpuMemory: return palette.hot
        case .powerModel: return palette.primary
        }
    }

    private var titleText: String {
        switch topic {
        case .igpuMemory: return "AMD 610M 显存与溢出线说明"
        case .dgpuMemory: return "RTX 5070 独显显存架构"
        case .powerModel: return "整机功耗闭环统计模型"
        }
    }

    private var bulletLines: [String] {
        switch topic {
        case .igpuMemory:
            return [
                "专用显存（UMA）固定 512 MB，桌面常态接近满池属正常现象。",
                "进度条上的 200 MB（39%）刻度线标示溢出阈值（rmbgttspill=1 rmbgttthresh=200）：超出后无缝向 6.0 GB GART 共享池溢出；仅当共享池同步达到高占用（≥70%）时才触发高压力暖色提示。",
                "实时频率取自 debug.rmb_vram_prof 的真实 SMU 时钟，RTX 5070 此时已通过 kern.s0halt_dgpu_off=1 物理断电。"
            ]
        case .dgpuMemory:
            return [
                "RTX 5070 Laptop 配备 12.0 GB GDDR7 专用显存，通过 NullMoth NVRM 驱动与 16 GB Static BAR1 映射。",
                "核心温度取自 EC / GPUTemp SMC（TG0D/TG0P），P-State 与 GPC 时钟通过无 root NVRM UserClient RPC 读取。"
            ]
        case .powerModel:
            return [
                "离电模式：整机总功耗取自电池真实放电功率（Voltage × |InstantAmperage|），基线 = 总功耗 − CPU − GPU，严格闭合且不出现负值。",
                "插电模式：整机总功耗 = CPU/APU 实测功耗（kern.cpupower）+ GPU 功耗（核显态 5070 断电记 0.0 W）+ 屏幕/主板基线估算。"
            ]
        }
    }
}

struct AlertModalOverlayView: View {
    let alert: SystemAlertKind
    let palette: ThemePalette
    let useNativeGlass: Bool
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onDismissKeepPill: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(palette.isDark ? 0.52 : 0.28)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismissKeepPill)

            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(palette.alertSoft)
                            .frame(width: 34, height: 34)
                        Image(systemName: alert == .ocpcThrottle ? "bolt.trianglebadge.exclamationmark.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.alert)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(alert.pillLabel)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.alert)
                        Text(alert.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.text)
                    }
                    Spacer()
                }

                Text(alert.detail)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(palette.text.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 7) {
                    Button(action: onPrimary) {
                        Text(alert.primaryActionLabel)
                            .font(.system(size: 11.8, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(Capsule().fill(palette.alert))
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 8) {
                        Button(action: onSecondary) {
                            Text(alert.secondaryActionLabel)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.text)
                                .frame(maxWidth: .infinity)
                                .frame(height: 31)
                                .background(Capsule().fill(palette.track))
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)

                        Button(action: onDismissKeepPill) {
                            Text("稍后处理")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.muted)
                                .frame(width: 78, height: 31)
                                .background(Capsule().fill(palette.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(15)
            .frame(width: 332)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(palette.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(palette.alert.opacity(0.7), lineWidth: 1.2)
                    )
            )
            .omenGlassSurface(
                enabled: useNativeGlass,
                tint: palette.alert.opacity(0.10),
                clear: true,
                interactive: true,
                fallbackFill: .clear,
                fallbackBorder: .clear,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .shadow(color: palette.alert.opacity(palette.isDark ? 0.35 : 0.22), radius: 20, y: 8)
        }
    }
}

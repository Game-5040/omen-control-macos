import SwiftUI

struct PowerSleepView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool
    let animateSheen: Bool

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                // EC Power Limit Card
                BentoCard(palette: palette, padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "bolt.shield")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.primary)
                            Text("EC 功耗墙上限 (SPL / sPPT)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Spacer()
                            Text("\(store.powerLimitW) W")
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(store.powerLimitW >= 50 ? palette.hotInk : palette.primaryInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(store.powerLimitW >= 50 ? palette.hotSoft : palette.primarySoft))
                        }

                        LiquidGlassSlider(
                            value: Binding(
                                get: { Double(store.powerLimitW) },
                                set: { store.powerLimitW = Int($0.rounded()) }
                            ),
                            range: 15...55,
                            step: 1,
                            startColor: palette.cool,
                            endColor: store.powerLimitW >= 50 ? palette.hot : palette.primary,
                            palette: palette,
                            useNativeGlass: useNativeGlass,
                            animateSheen: animateSheen,
                            valueLabel: { "\(Int($0.rounded())) W" },
                            onEditingEnded: { store.commitPowerLimitW(Int($0.rounded())) }
                        )

                        HStack {
                            Text("15W 极静")
                            Spacer()
                            Text("35W 日常")
                            Spacer()
                            Text("55W 满血")
                        }
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                    }
                }

                // EPP Card
                BentoCard(palette: palette, padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.cool)
                            Text("能效偏好 (CPPC EPP)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Spacer()
                            Text("\(store.eppValue) · \(eppTag)")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.coolInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.coolSoft))
                        }

                        LiquidGlassSlider(
                            value: Binding(
                                get: { Double(store.eppValue) },
                                set: { store.eppValue = Int($0.rounded()) }
                            ),
                            range: 0...255,
                            step: 4,
                            startColor: palette.hot,
                            endColor: palette.cool,
                            palette: palette,
                            useNativeGlass: useNativeGlass,
                            animateSheen: animateSheen,
                            valueLabel: { "EPP \(Int($0.rounded()))" },
                            onEditingEnded: { store.commitEPP(Int($0.rounded())) }
                        )

                        HStack {
                            Text("0 性能优先")
                            Spacer()
                            Text("128 均衡")
                            Spacer()
                            Text("255 省电优先")
                        }
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.muted)
                    }
                }

                // Battery Auto-Policy Card
                BentoCard(palette: palette, padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 9) {
                        toggleRow(
                            icon: "battery.75percent",
                            iconColor: palette.warn,
                            title: "离电自动策略（防 OCPC 过流）",
                            subtitle: "拔掉电源或唤醒重判为电池时自动切换低功耗档位",
                            isOn: $store.batteryAutoPolicyEnabled
                        )

                        if store.batteryAutoPolicyEnabled {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("离电目标档位")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.muted)

                                LiquidGlassSegmentedControl(
                                    options: [PerfProfile.eco, .office, .balanced].map { p in
                                        LiquidGlassSegmentOption(
                                            value: p,
                                            title: p.label,
                                            tint: p == .eco ? palette.cool : palette.primary
                                        )
                                    },
                                    selection: $store.batteryAutoProfile,
                                    palette: palette,
                                    useNativeGlass: useNativeGlass,
                                    height: 28,
                                    fontSize: 10.8
                                )
                            }
                        }
                    }
                }

                // Deep Power Optimization Card (CC6 + PCIe ASPM L1 + 610M Dynamic Clock + Battery Refresh)
                BentoCard(palette: palette, padding: 12, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        toggleRow(
                            icon: "leaf.fill",
                            iconColor: palette.cool,
                            title: "深度省电引擎 (CC6 + ASPM L1)",
                            subtitle: "运行期核内 CC6 (0x414) + 17/17 PCIe L1 链路门控",
                            isOn: $store.deepPowerOptEnabled
                        )

                        Divider().overlay(palette.border.opacity(0.6))

                        toggleRow(
                            icon: "cpu",
                            iconColor: palette.primary,
                            title: "610M 离电/节能动态降频 (600 MHz)",
                            subtitle: "离电或节能档封顶 600 MHz（省 ~9W），插电高档自动恢复 2200 MHz",
                            isOn: $store.igpuDynamicClockEnabled
                        )

                        Divider().overlay(palette.border.opacity(0.6))

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("离电自动降刷（插电自动恢复原刷）")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.muted)
                                Spacer()
                                Text("当前 \(store.telemetry.displayRefreshLabel)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.primaryInk)
                            }

                            LiquidGlassSegmentedControl(
                                options: BatteryRefreshPolicy.allCases.map { p in
                                    LiquidGlassSegmentOption(
                                        value: p,
                                        title: p.label,
                                        tint: p == .hz60 ? palette.cool : palette.primary
                                    )
                                },
                                selection: $store.batteryRefreshPolicy,
                                palette: palette,
                                useNativeGlass: useNativeGlass,
                                height: 28,
                                fontSize: 10.8
                            )
                        }
                    }
                }

                // Sleep & dGPU Power-Off Controls (SleepHalt sysctls)
                BentoCard(palette: palette, padding: 12, cornerRadius: 14) {
                    VStack(spacing: 11) {
                        toggleRow(
                            icon: "laptopcomputer",
                            iconColor: palette.primary,
                            title: "开盖自动唤醒 (LidWake)",
                            subtitle: "写入 kern.s0halt_lidwake · 关闭后仅按电源键唤醒",
                            isOn: Binding(
                                get: { store.lidWakeEnabled },
                                set: { store.setLidWake($0) }
                            )
                        )

                        Divider().overlay(palette.border.opacity(0.6))

                        toggleRow(
                            icon: "power.circle",
                            iconColor: palette.cool,
                            title: "核显态自动物理断电 RTX 5070",
                            subtitle: "保持 kern.s0halt_dgpu_off=1（01:00.0 VID=0xffff）",
                            isOn: Binding(
                                get: { store.autoPowerOffDGPUInIGPU },
                                set: { store.setAutoPowerOffDGPU($0) }
                            )
                        )
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(12)
        }
    }

    private var eppTag: String {
        if store.eppValue <= 64 { return "性能" }
        if store.eppValue <= 160 { return "均衡" }
        return "省电"
    }

    private func toggleRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.2, weight: .semibold))
                    .foregroundStyle(palette.text)
                Text(subtitle)
                    .font(.system(size: 9.4, weight: .regular))
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            LiquidGlassToggle(
                isOn: isOn,
                tint: palette.primary,
                palette: palette,
                useNativeGlass: useNativeGlass
            )
        }
    }
}

import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: AppStore
    let palette: ThemePalette
    let useNativeGlass: Bool

    var body: some View {
        VStack(spacing: 9) {
                // 3x2 Dual-Color Theme Swatch Grid
                BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "paintpalette")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.primary)
                            Text("双模式配色主题（6 套）")
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Spacer()
                            Text(store.themeID.displayName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.primaryInk)
                        }

                        VStack(spacing: 7) {
                            let allThemes = ThemeID.allCases
                            ForEach(0..<2, id: \.self) { row in
                                HStack(spacing: 7) {
                                    ForEach(0..<3, id: \.self) { col in
                                        let idx = row * 3 + col
                                        let theme = allThemes[idx]
                                        let selected = store.themeID == theme
                                        Button {
                                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                                store.themeID = theme
                                            }
                                        } label: {
                                            VStack(spacing: 5) {
                                                HStack(spacing: -4) {
                                                    Circle()
                                                        .fill(theme.swatchPrimary)
                                                        .frame(width: 16, height: 16)
                                                        .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2))
                                                    Circle()
                                                        .fill(theme.swatchCool)
                                                        .frame(width: 16, height: 16)
                                                        .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2))
                                                }
                                                Text(theme.displayName)
                                                    .font(.system(size: 10, weight: selected ? .bold : .medium))
                                                    .foregroundStyle(selected ? palette.primaryInk : palette.text)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.85)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .fill(selected ? palette.primarySoft : palette.cardSubtle)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                            .strokeBorder(selected ? palette.primary : palette.border.opacity(0.75), lineWidth: selected ? 1.5 : 0.9)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                // Appearance Mode (System / Light / Dark)
                BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("外观模式")
                            .font(.system(size: 11.2, weight: .semibold))
                            .foregroundStyle(palette.text)

                        LiquidGlassSegmentedControl(
                            options: AppearanceMode.allCases.map { mode in
                                LiquidGlassSegmentOption(value: mode, title: mode.label, tint: palette.primary)
                            },
                            selection: $store.appearanceMode,
                            palette: palette,
                            useNativeGlass: useNativeGlass,
                            height: 29,
                            fontSize: 11
                        )
                    }
                }

                // Liquid Glass & Performance Options
                BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("液态玻璃效果（macOS 26）")
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .foregroundStyle(palette.text)
                                Text("自动跟随系统「降低透明度」；精简模式更省 610M 算力")
                                    .font(.system(size: 9.2))
                                    .foregroundStyle(palette.muted)
                            }
                            Spacer()
                            LiquidGlassSegmentedControl(
                                options: GlassEffectLevel.allCases.map { lvl in
                                    LiquidGlassSegmentOption(value: lvl, title: lvl.label, tint: palette.cool)
                                },
                                selection: $store.glassLevel,
                                palette: palette,
                                useNativeGlass: useNativeGlass,
                                height: 26,
                                fontSize: 10.5
                            )
                            .frame(width: 112)
                        }

                        Divider().overlay(palette.border.opacity(0.6))

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("玻璃高光动效")
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .foregroundStyle(palette.text)
                                Text("进度条缓慢流光漂移（尊重系统减弱动态效果）")
                                    .font(.system(size: 9.2))
                                    .foregroundStyle(palette.muted)
                            }
                            Spacer()
                            LiquidGlassToggle(
                                isOn: $store.glassMotionEnabled,
                                tint: palette.primary,
                                palette: palette,
                                useNativeGlass: useNativeGlass
                            )
                        }

                        Divider().overlay(palette.border.opacity(0.6))

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("隐藏菜单栏图标")
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .foregroundStyle(palette.text)
                                Text("仍可通过桌面小组件或 omencontrol:// 唤起主面板")
                                    .font(.system(size: 9.2))
                                    .foregroundStyle(palette.muted)
                            }
                            Spacer()
                            LiquidGlassToggle(
                                isOn: $store.hideMenuBarIcon,
                                tint: palette.primary,
                                palette: palette,
                                useNativeGlass: useNativeGlass
                            )
                        }
                    }
                }

                // Advanced Troubleshooting: Hybrid Mode Entry
                BentoCard(palette: palette, padding: 11, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.warn)
                            Text("高级排障 · Hybrid 混合显卡模式")
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Spacer()
                        }

                        Text("日常仅建议使用主页「iGPU 120Hz」与「dGPU 240Hz」两档。仅在排查显卡输出、驱动异常或需要同时点亮双卡调试时切换至 Hybrid。")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            store.popToHome()
                            store.requestGPUSwitch(to: .hybrid)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(store.gpuMode == .hybrid ? "当前已处于 Hybrid 模式" : "切换至 Hybrid 模式（需冷重启）")
                                    .font(.system(size: 10.8, weight: .semibold))
                            }
                            .foregroundStyle(palette.warn)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(Capsule().fill(palette.warnSoft))
                            .overlay(Capsule().strokeBorder(palette.warn.opacity(0.45), lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.gpuMode == .hybrid)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(12)
        }
}

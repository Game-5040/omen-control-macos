import SwiftUI

struct MainControlView: View {
    @ObservedObject var store: AppStore
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var gpuConfirmNS

    static let panelWidth: CGFloat = 380
    static let panelHeight: CGFloat = 684

    private var effectiveScheme: ColorScheme {
        store.appearanceMode.preferredColorScheme ?? systemScheme
    }

    private var palette: ThemePalette {
        store.themeID.palette(for: effectiveScheme)
    }

    private var useNativeGlass: Bool {
        store.glassLevel == .standard && !reduceTransparency
    }

    private var effectiveReduceMotion: Bool {
        reduceMotion || (!store.isPanelVisible && !store.isMockMode)
    }

    private var animateSheen: Bool {
        store.glassMotionEnabled && !effectiveReduceMotion
    }

    var body: some View {
        ZStack {
            // Base Theme Surface + Two Diagonal Subtle Ambient Glows (610M Friendly)
            panelBackdrop

            ZStack {
                homeContent
                    .offset(x: store.route == .home ? 0 : (reduceMotion ? 0 : -96))
                    .opacity(store.route == .home ? 1 : 0)
                    .allowsHitTesting(store.route == .home)

                if store.route != .home {
                    secondaryShell(for: store.lastSecondaryRoute)
                        .compositingGroup()
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .trailing),
                                    removal: .move(edge: .trailing)
                                )
                        )
                        .zIndex(5)
                }
            }
            .frame(width: Self.panelWidth, height: Self.panelHeight)
            .clipped()
            .animation(.spring(response: 0.34, dampingFraction: 0.88), value: store.route)

            // Floating Info Sheet Overlay
            if let topic = store.activeInfoTopic {
                InfoOverlayView(
                    topic: topic,
                    palette: palette,
                    useNativeGlass: useNativeGlass,
                    onClose: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                            store.activeInfoTopic = nil
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(20)
            }

            // Native Modal Alert Sheet Overlay
            if store.isAlertModalPresented, let alert = store.activeAlert {
                AlertModalOverlayView(
                    alert: alert,
                    palette: palette,
                    useNativeGlass: useNativeGlass,
                    onPrimary: { store.performAlertPrimaryAction() },
                    onSecondary: { store.performAlertSecondaryAction() },
                    onDismissKeepPill: { store.dismissAlertModalKeepPill() }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(30)
            }

            // Non-layout-shifting Bottom Status Toast
            if let toast = store.statusToast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .omenGlassSurface(
                            enabled: useNativeGlass,
                            tint: palette.primary.opacity(0.18),
                            clear: false,
                            interactive: false,
                            fallbackFill: palette.card,
                            fallbackBorder: palette.border,
                            in: Capsule()
                        )
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 8, y: 3)
                        .padding(.bottom, 16)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(40)
            }
        }
        .frame(width: Self.panelWidth, height: Self.panelHeight)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.border.opacity(palette.isDark ? 0.72 : 0.88), lineWidth: 1)
        )
        .environment(\.colorScheme, effectiveScheme)
        .preferredColorScheme(store.appearanceMode.preferredColorScheme)
    }

    // MARK: - Backdrop

    private var panelBackdrop: some View {
        ZStack {
            Rectangle()
                .fill(useNativeGlass ? palette.bgTranslucent : palette.bg)

            RadialGradient(
                colors: [palette.glowA, .clear],
                center: .topLeading,
                startRadius: 12,
                endRadius: 250
            )

            RadialGradient(
                colors: [palette.glowB, .clear],
                center: .bottomTrailing,
                startRadius: 12,
                endRadius: 260
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Home Content (Strict Fixed 380 × 684 pt, Zero Height Jump)

    private var homeContent: some View {
        VStack(spacing: 9) {
            topHeaderBar

            // GPU Switch + Floating Non-Layout-Shifting Reboot Confirm Bar
            ZStack(alignment: .top) {
                VStack(spacing: 9) {
                    dualGPUSwitchBar

                    BentoGridView(
                        store: store,
                        palette: palette,
                        animateSheen: animateSheen,
                        reduceMotion: effectiveReduceMotion
                    )
                }

                if let target = store.pendingGPUSwitch {
                    gpuRebootConfirmBanner(target: target)
                        .padding(.top, 38)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(10)
                }
            }

            PerformanceCardView(
                store: store,
                palette: palette,
                useNativeGlass: useNativeGlass,
                animateSheen: animateSheen
            )

            CoolingFanCardView(
                store: store,
                palette: palette,
                useNativeGlass: useNativeGlass,
                animateSheen: animateSheen,
                reduceMotion: effectiveReduceMotion
            )

            Spacer(minLength: 0)

            bottomPowerSleepBar
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 11)
        .frame(width: Self.panelWidth, height: Self.panelHeight)
    }

    // MARK: - Top Header Bar

    private var topHeaderBar: some View {
        let p = store.telemetry.powerBreakdown(for: store.gpuMode)
        let powerPillText = store.telemetry.onAC
            ? "AC \(store.powerLimitW)W"
            : String(format: "电池 %d%% · %.0fW", store.telemetry.batteryPercent, p.total)

        return HStack(spacing: 6) {
            // Minimalist geometric laptop badge (zero flowers/emoji)
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.primarySoft)
                    .frame(width: 26, height: 26)
                OMENLaptopIcon(color: palette.primaryInk, size: 15)
            }

            Text("OMEN Control")
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(palette.text)
                .lineLimit(1)

            // Power pill
            HStack(spacing: 3) {
                Image(systemName: store.telemetry.onAC ? "powerplug.fill" : "battery.75percent")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(powerPillText)
                    .font(.system(size: 9.8, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(store.telemetry.onAC ? palette.coolInk : palette.warn)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(store.telemetry.onAC ? palette.coolSoft : palette.warnSoft)
            )

            // Active alert pill (only visible when an alert is active)
            if let alert = store.activeAlert {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        store.isAlertModalPresented = true
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 8.5))
                        Text(alert.pillLabel)
                            .font(.system(size: 9.4, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(palette.alert))
                }
                .buttonStyle(.plain)
                .help("查看告警详情")
            }

            Spacer(minLength: 2)

            // Toolbar glass icon buttons
            GlassEffectContainer(spacing: 5) {
                HStack(spacing: 5) {
                    headerIconButton(systemName: "waveform.path.ecg", help: "运行诊断") {
                        store.push(.diagnostics)
                    }
                    headerIconButton(systemName: "gearshape", help: "外观与设置") {
                        store.push(.settings)
                    }
                }
            }
        }
        .frame(height: 28)
    }

    private func headerIconButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.text)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(palette.pillBg)
                        .overlay(Circle().strokeBorder(palette.border.opacity(0.85), lineWidth: 0.9))
                )
                .omenGlassSurface(
                    enabled: useNativeGlass,
                    tint: palette.primary.opacity(0.08),
                    clear: true,
                    interactive: true,
                    fallbackFill: .clear,
                    fallbackBorder: .clear,
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Dual GPU Mode Switch

    private var dualGPUSwitchBar: some View {
        let displaySelection: GPUMode = (store.gpuMode == .discrete) ? .discrete : .igpu
        let liveHz = store.telemetry.displayRefreshHz > 0 ? store.telemetry.displayRefreshLabel : nil
        let igpuBadge = (displaySelection == .igpu) ? (liveHz ?? "610M") : "610M"
        let dgpuBadge = (displaySelection == .discrete) ? (liveHz ?? "5070") : "5070"
        return HStack(spacing: 6) {
            LiquidGlassSegmentedControl(
                options: [
                    LiquidGlassSegmentOption(value: GPUMode.igpu, title: "iGPU", badge: igpuBadge, tint: palette.cool),
                    LiquidGlassSegmentOption(value: GPUMode.discrete, title: "dGPU", badge: dgpuBadge, tint: palette.hot)
                ],
                selection: .constant(displaySelection),
                palette: palette,
                useNativeGlass: useNativeGlass,
                height: 32,
                fontSize: 11.5,
                onSelect: { target in
                    if target != store.gpuMode {
                        store.requestGPUSwitch(to: target)
                    } else {
                        store.cancelGPUSwitch()
                    }
                }
            )

            if store.gpuMode == .hybrid {
                Text("Hybrid")
                    .font(.system(size: 9.8, weight: .bold))
                    .foregroundStyle(palette.warn)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(palette.warnSoft))
                    .overlay(Capsule().strokeBorder(palette.warn.opacity(0.45), lineWidth: 0.8))
            }
        }
    }

    private func gpuRebootConfirmBanner(target: GPUMode) -> some View {
        let accent = (target == .discrete) ? palette.hot : palette.cool
        let shortTarget: String = {
            switch target {
            case .igpu: return "核显 610M"
            case .discrete: return "独显 RTX 5070"
            case .hybrid: return "Hybrid 混合模式"
            }
        }()

        return GlassEffectContainer(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("需冷重启切换至 \(shortTarget)")
                        .font(.system(size: 10.8, weight: .bold))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    Text("免进 F10 · 写入 NVRAM 后自动重启")
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Button("取消") {
                    store.cancelGPUSwitch()
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.muted)
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)

                Button("立即重启") {
                    store.confirmGPUSwitch()
                }
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(accent))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(palette.bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(palette.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(accent.opacity(0.7), lineWidth: 1.1)
                    )
            )
            .omenGlassSurface(
                enabled: useNativeGlass,
                tint: accent.opacity(0.14),
                clear: true,
                interactive: true,
                fallbackFill: .clear,
                fallbackBorder: .clear,
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .glassEffectID("gpuConfirm", in: gpuConfirmNS)
            .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.16), radius: 12, y: 4)
        }
    }

    // MARK: - Bottom Power & Sleep Drill Bar

    private var bottomPowerSleepBar: some View {
        Button {
            store.push(.powerSleep)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "moon.stars")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.primary)
                Text("功耗墙 \(store.powerLimitW)W · EPP \(store.eppValue) · 开盖唤醒 \(store.lidWakeEnabled ? "开" : "关")")
                    .font(.system(size: 10.8, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Secondary Navigation Push Shell

    private func secondaryShell(for activeRoute: SubRoute) -> some View {
        ZStack {
            panelBackdrop

            VStack(spacing: 0) {
                // Subpage Header
                ZStack {
                    HStack {
                        Button {
                            store.popToHome()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .bold))
                                Text("返回")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(palette.primaryInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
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
                        Spacer()
                    }

                    Text(activeRoute.title)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.text)
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 10)

                Divider()
                    .overlay(palette.border.opacity(0.65))

                Group {
                    switch activeRoute {
                    case .home:
                        EmptyView()
                    case .curveEditor:
                        FanCurveEditorView(store: store, palette: palette, useNativeGlass: useNativeGlass)
                    case .powerSleep:
                        PowerSleepView(store: store, palette: palette, useNativeGlass: useNativeGlass, animateSheen: animateSheen)
                    case .diagnostics:
                        DiagnosticsView(store: store, palette: palette, useNativeGlass: useNativeGlass)
                    case .settings:
                        SettingsView(store: store, palette: palette, useNativeGlass: useNativeGlass)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.panelWidth, height: Self.panelHeight)
    }
}

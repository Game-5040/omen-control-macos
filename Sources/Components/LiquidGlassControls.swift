import SwiftUI

// MARK: - Native macOS 26 Liquid Glass Surface Helper

extension View {
    /// Applies native macOS 26 `.glassEffect(...)` when standard glass mode is active,
    /// cleanly falling back to a crisp lightweight translucent surface in reduced mode or Reduce Transparency.
    @ViewBuilder
    func omenGlassSurface<S: InsettableShape>(
        enabled: Bool,
        tint: Color? = nil,
        clear: Bool = false,
        interactive: Bool = false,
        fallbackFill: Color,
        fallbackBorder: Color,
        in shape: S
    ) -> some View {
        if enabled {
            let base: Glass = clear ? .clear : .regular
            let tinted: Glass = tint != nil ? base.tint(tint) : base
            let finalGlass: Glass = interactive ? tinted.interactive() : tinted
            self.glassEffect(finalGlass, in: shape)
        } else {
            self
                .background(shape.fill(fallbackFill))
                .overlay(shape.strokeBorder(fallbackBorder, lineWidth: 1))
        }
    }
}

// MARK: - LiquidGlassProgressBar

struct LiquidGlassProgressBar: View {
    let progress: Double
    let startColor: Color
    let endColor: Color
    let trackColor: Color
    let borderColor: Color
    var height: CGFloat = 8
    var tickRatio: Double? = nil
    var tickColor: Color = .secondary
    var animateSheen: Bool = true
    var isDark: Bool = false

    @State private var sheenPhase: CGFloat = -0.35

    private var clamped: Double { min(1, max(0, progress)) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let fillW = clamped > 0.005 ? max(h, w * clamped) : 0

            ZStack(alignment: .leading) {
                // Track capsule with subtle glass inner shadow
                Capsule()
                    .fill(trackColor)
                    .overlay(
                        Capsule()
                            .strokeBorder(borderColor.opacity(isDark ? 0.65 : 0.75), lineWidth: 0.75)
                    )

                // Fluid fill capsule
                if fillW > 0 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [startColor, endColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: min(w, fillW))
                        .overlay {
                            // Top meniscus specular highlight
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isDark ? 0.45 : 0.68),
                                            Color.white.opacity(0.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                                .padding(.horizontal, 1.5)
                                .padding(.top, 0.8)
                                .padding(.bottom, h * 0.42)
                        }
                        .overlay(alignment: .bottom) {
                            // Bottom caustic reflection
                            Capsule()
                                .fill(Color.white.opacity(isDark ? 0.16 : 0.28))
                                .frame(height: max(1.2, h * 0.18))
                                .padding(.horizontal, 3)
                                .padding(.bottom, 0.7)
                        }
                        .overlay {
                            if animateSheen {
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(isDark ? 0.22 : 0.36), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: max(22, w * 0.24))
                                .offset(x: sheenPhase * w)
                                .clipShape(Capsule())
                            }
                        }
                        .overlay(alignment: .trailing) {
                            // Leading bright bead
                            if fillW > h * 1.1 {
                                Circle()
                                    .fill(Color.white.opacity(isDark ? 0.72 : 0.90))
                                    .frame(width: max(2.5, h * 0.38), height: max(2.5, h * 0.38))
                                    .blur(radius: 0.4)
                                    .padding(.trailing, max(1.5, h * 0.24))
                            }
                        }
                        .shadow(color: endColor.opacity(isDark ? 0.30 : 0.22), radius: 3, x: 0, y: 1)
                }

                // Optional threshold tick (e.g. 200 MB / 512 MB = 39.06%)
                if let tick = tickRatio, tick > 0.02, tick < 0.98 {
                    Rectangle()
                        .fill(tickColor.opacity(0.85))
                        .frame(width: 1.5, height: h + 3)
                        .position(x: w * tick, y: h / 2)
                }
            }
        }
        .frame(height: height)
        .onAppear {
            guard animateSheen else { return }
            withAnimation(.linear(duration: 3.6).repeatForever(autoreverses: false)) {
                sheenPhase = 1.25
            }
        }
        .onChange(of: animateSheen) { _, newValue in
            var resetTx = Transaction()
            resetTx.disablesAnimations = true
            withTransaction(resetTx) {
                sheenPhase = -0.35
            }
            if newValue {
                withAnimation(.linear(duration: 3.6).repeatForever(autoreverses: false)) {
                    sheenPhase = 1.25
                }
            }
        }
    }
}

// MARK: - LiquidGlassSegmentedPowerBar

struct PowerSegmentItem: Identifiable {
    let id: String
    let watts: Double
    let colorA: Color
    let colorB: Color
}

struct LiquidGlassSegmentedPowerBar: View {
    let segments: [PowerSegmentItem]
    let trackColor: Color
    let borderColor: Color
    let isDark: Bool
    var height: CGFloat = 9

    var body: some View {
        let visible = segments.filter { $0.watts > 0.05 }
        let total = max(0.1, visible.reduce(0) { $0 + $1.watts })

        GeometryReader { geo in
            let gap: CGFloat = 2
            let totalGap = CGFloat(max(0, visible.count - 1)) * gap
            let usableW = max(0, geo.size.width - totalGap)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .overlay(Capsule().strokeBorder(borderColor.opacity(0.6), lineWidth: 0.75))

                HStack(spacing: gap) {
                    ForEach(visible) { seg in
                        let segW = max(6, usableW * (seg.watts / total))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [seg.colorA, seg.colorB],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: segW)
                            .overlay(
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(isDark ? 0.42 : 0.62), .clear],
                                            startPoint: .top,
                                            endPoint: .center
                                        )
                                    )
                                    .padding(.horizontal, 1)
                                    .padding(.top, 0.8)
                                    .padding(.bottom, height * 0.42)
                            )
                    }
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - LiquidGlassSegmentedControl

struct LiquidGlassSegmentOption<T: Hashable>: Identifiable {
    let value: T
    let title: String
    var badge: String? = nil
    var tint: Color? = nil

    var id: T { value }
}

struct LiquidGlassSegmentedControl<T: Hashable & Sendable>: View {
    let options: [LiquidGlassSegmentOption<T>]
    @Binding var selection: T
    let palette: ThemePalette
    let useNativeGlass: Bool
    var height: CGFloat = 30
    var fontSize: CGFloat = 11.5
    var onSelect: ((T) -> Void)? = nil

    @Namespace private var glassNS

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 3) {
                ForEach(options) { opt in
                    let isSelected = selection == opt.value
                    let activeTint = opt.tint ?? palette.primary

                    Button {
                        if let onSelect {
                            onSelect(opt.value)
                        } else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                selection = opt.value
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(opt.title)
                                .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            if let badge = opt.badge {
                                Text(badge)
                                    .font(.system(size: fontSize - 2, weight: .semibold))
                                    .monospacedDigit()
                                    .opacity(isSelected ? 0.95 : 0.72)
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(isSelected ? activeForeground(for: activeTint) : palette.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: height - 6)
                        .contentShape(Capsule())
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(
                                        palette.isDark
                                            ? activeTint.opacity(0.28)
                                            : Color.white.opacity(0.92)
                                    )
                                    .overlay(
                                        Capsule()
                                            .fill(activeTint.opacity(palette.isDark ? 0.10 : 0.14))
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(activeTint.opacity(palette.isDark ? 0.55 : 0.45), lineWidth: 1)
                                    )
                                    .shadow(color: activeTint.opacity(palette.isDark ? 0.25 : 0.16), radius: 4, y: 1)
                            }
                        }
                        .omenGlassSurface(
                            enabled: useNativeGlass && isSelected,
                            tint: activeTint.opacity(palette.isDark ? 0.24 : 0.14),
                            clear: true,
                            interactive: true,
                            fallbackFill: .clear,
                            fallbackBorder: .clear,
                            in: Capsule()
                        )
                        .glassEffectID(isSelected ? "segThumb" : nil, in: glassNS)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .frame(height: height)
            .background(
                Capsule()
                    .fill(palette.track.opacity(palette.isDark ? 0.85 : 0.90))
                    .overlay(Capsule().strokeBorder(palette.border.opacity(0.8), lineWidth: 0.85))
            )
        }
    }

    private func activeForeground(for tint: Color) -> Color {
        if tint == palette.cool { return palette.coolInk }
        if tint == palette.hot { return palette.hotInk }
        return palette.primaryInk
    }
}

// MARK: - LiquidGlassSlider

struct LiquidGlassSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let startColor: Color
    let endColor: Color
    let palette: ThemePalette
    let useNativeGlass: Bool
    let animateSheen: Bool
    let valueLabel: (Double) -> String
    var onEditingEnded: ((Double) -> Void)? = nil

    @State private var isDragging = false
    @State private var isHovering = false
    @Namespace private var thumbNS

    private var normalized: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    private var activeScale: Bool { isDragging || isHovering }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let thumbW: CGFloat = activeScale ? 30 : 22
            let thumbH: CGFloat = activeScale ? 20 : 15
            let usableW = max(1, w - 24)
            let centerX = 12 + usableW * normalized

            GlassEffectContainer(spacing: 6) {
                ZStack(alignment: .leading) {
                    // Fluid track + fill
                    LiquidGlassProgressBar(
                        progress: normalized,
                        startColor: startColor,
                        endColor: endColor,
                        trackColor: palette.track,
                        borderColor: palette.border,
                        height: 8,
                        animateSheen: animateSheen,
                        isDark: palette.isDark
                    )
                    .padding(.horizontal, 4)

                    // Liquid Glass droplet thumb
                    Capsule()
                        .fill(
                            activeScale
                                ? Color.white.opacity(palette.isDark ? 0.14 : 0.24)
                                : (palette.isDark ? Color(hex: 0xF5EDF1).opacity(0.90) : Color.white.opacity(0.96))
                        )
                        .frame(width: thumbW, height: thumbH)
                        .omenGlassSurface(
                            enabled: useNativeGlass,
                            tint: activeScale ? nil : endColor.opacity(0.10),
                            clear: activeScale,
                            interactive: true,
                            fallbackFill: activeScale ? Color.white.opacity(0.45) : Color.white,
                            fallbackBorder: endColor.opacity(activeScale ? 0.72 : 0.45),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(palette.isDark ? 0.65 : 0.92),
                                            endColor.opacity(activeScale ? 0.55 : 0.25)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: activeScale ? 1.25 : 0.9
                                )
                        )
                        .shadow(color: endColor.opacity(activeScale ? 0.32 : 0.18), radius: activeScale ? 6 : 3, y: 1.5)
                        .glassEffectID("sliderThumb", in: thumbNS)
                        .position(x: centerX, y: geo.size.height / 2)
                        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: activeScale)

                    // Floating frosted value bubble on drag/hover
                    if isDragging {
                        Text(valueLabel(value))
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .omenGlassSurface(
                                enabled: useNativeGlass,
                                tint: endColor.opacity(0.16),
                                clear: false,
                                interactive: false,
                                fallbackFill: palette.card,
                                fallbackBorder: palette.border,
                                in: Capsule()
                            )
                            .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.12), radius: 5, y: 2)
                            .position(x: min(max(34, centerX), w - 34), y: -8)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { isDragging = true }
                        let rawRatio = (drag.location.x - 12) / usableW
                        let clamped = min(1, max(0, rawRatio))
                        let rawVal = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        let stepped = step > 0 ? (rawVal / step).rounded() * step : rawVal
                        value = min(range.upperBound, max(range.lowerBound, stepped))
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingEnded?(value)
                    }
            )
        }
        .frame(height: 24)
    }
}

// MARK: - Lightweight Bento Card Container (Strict 610M rule: NO glassEffect on static cards)

struct BentoCard<Content: View>: View {
    let palette: ThemePalette
    var padding: CGFloat = 10
    var cornerRadius: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    )
            )
    }
}

// MARK: - LiquidGlassToggle (Pure SwiftUI + macOS 26 Liquid Glass Thumb)

struct LiquidGlassToggle: View {
    @Binding var isOn: Bool
    let tint: Color
    let palette: ThemePalette
    let useNativeGlass: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? tint : palette.track)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isOn ? tint.opacity(0.6) : palette.border,
                                lineWidth: 0.9
                            )
                    )
                    .frame(width: 34, height: 20)

                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .omenGlassSurface(
                        enabled: useNativeGlass,
                        tint: nil,
                        clear: true,
                        interactive: true,
                        fallbackFill: .clear,
                        fallbackBorder: .clear,
                        in: Circle()
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
                    .padding(2.5)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI
import AppKit

enum ThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case sakura
    case mint
    case lavender
    case peach
    case matcha
    case aurora

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sakura: return "樱花冰蓝"
        case .mint: return "海盐薄荷"
        case .lavender: return "薰衣草暮云"
        case .peach: return "蜜桃苏打"
        case .matcha: return "抹茶奶盖"
        case .aurora: return "极光钛银"
        }
    }

    var subtitle: String {
        switch self {
        case .sakura: return "默认 · 粉蓝"
        case .mint: return "清透 · 晴空"
        case .lavender: return "柔雾 · 暮云"
        case .peach: return "元气 · 苏打"
        case .matcha: return "奶油 · 湖青"
        case .aurora: return "钛银 · 极光"
        }
    }

    func palette(for scheme: ColorScheme) -> ThemePalette {
        scheme == .dark ? darkPalette : lightPalette
    }

    var swatchPrimary: Color { lightPalette.primary }
    var swatchCool: Color { lightPalette.cool }

    private var lightPalette: ThemePalette {
        switch self {
        case .sakura:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xFFF6F8),
                bgTranslucent: Color(hex: 0xFFF6F8).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xFFF0F4).opacity(0.85),
                border: Color(hex: 0xF3CDD8),
                track: Color(hex: 0xF9E4EB),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0xF26B94),
                primarySoft: Color(hex: 0xF26B94).opacity(0.14),
                primaryInk: Color(hex: 0xB8325D),
                cool: Color(hex: 0x439CE0),
                coolSoft: Color(hex: 0x439CE0).opacity(0.14),
                coolInk: Color(hex: 0x1D6FAF),
                hot: Color(hex: 0xF27044),
                hotSoft: Color(hex: 0xF27044).opacity(0.15),
                hotInk: Color(hex: 0xBD4218),
                text: Color(hex: 0x35202A),
                muted: Color(hex: 0x856270),
                glowA: Color(hex: 0xF26B94).opacity(0.16),
                glowB: Color(hex: 0x439CE0).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        case .mint:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xF3FAF8),
                bgTranslucent: Color(hex: 0xF3FAF8).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xE8F6F2).opacity(0.85),
                border: Color(hex: 0xC6E5DD),
                track: Color(hex: 0xDFEFEA),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0x1FB59A),
                primarySoft: Color(hex: 0x1FB59A).opacity(0.14),
                primaryInk: Color(hex: 0x0F7A66),
                cool: Color(hex: 0x3B9EE8),
                coolSoft: Color(hex: 0x3B9EE8).opacity(0.14),
                coolInk: Color(hex: 0x1A6FB0),
                hot: Color(hex: 0xF08558),
                hotSoft: Color(hex: 0xF08558).opacity(0.15),
                hotInk: Color(hex: 0xB85126),
                text: Color(hex: 0x19332F),
                muted: Color(hex: 0x567872),
                glowA: Color(hex: 0x1FB59A).opacity(0.15),
                glowB: Color(hex: 0x3B9EE8).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        case .lavender:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xF7F4FC),
                bgTranslucent: Color(hex: 0xF7F4FC).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xEFEAF9).opacity(0.85),
                border: Color(hex: 0xDAD0F0),
                track: Color(hex: 0xE8E1F7),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0x8B6CE8),
                primarySoft: Color(hex: 0x8B6CE8).opacity(0.14),
                primaryInk: Color(hex: 0x5B3EB5),
                cool: Color(hex: 0xE87AA4),
                coolSoft: Color(hex: 0xE87AA4).opacity(0.14),
                coolInk: Color(hex: 0xB0416D),
                hot: Color(hex: 0xF07A60),
                hotSoft: Color(hex: 0xF07A60).opacity(0.15),
                hotInk: Color(hex: 0xBA482F),
                text: Color(hex: 0x2B223B),
                muted: Color(hex: 0x70628A),
                glowA: Color(hex: 0x8B6CE8).opacity(0.15),
                glowB: Color(hex: 0xE87AA4).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        case .peach:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xFFF7F2),
                bgTranslucent: Color(hex: 0xFFF7F2).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xFBECE4).opacity(0.85),
                border: Color(hex: 0xF2D3C4),
                track: Color(hex: 0xF8E4D9),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0xF27B57),
                primarySoft: Color(hex: 0xF27B57).opacity(0.14),
                primaryInk: Color(hex: 0xB94927),
                cool: Color(hex: 0x4AA3E8),
                coolSoft: Color(hex: 0x4AA3E8).opacity(0.14),
                coolInk: Color(hex: 0x1F6FAD),
                hot: Color(hex: 0xE85B7B),
                hotSoft: Color(hex: 0xE85B7B).opacity(0.15),
                hotInk: Color(hex: 0xB02D4B),
                text: Color(hex: 0x3A2620),
                muted: Color(hex: 0x87675C),
                glowA: Color(hex: 0xF27B57).opacity(0.16),
                glowB: Color(hex: 0x4AA3E8).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        case .matcha:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xF5F9F4),
                bgTranslucent: Color(hex: 0xF5F9F4).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xEBF3E9).opacity(0.85),
                border: Color(hex: 0xCEE0CC),
                track: Color(hex: 0xE2ECE0),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0x5CA36E),
                primarySoft: Color(hex: 0x5CA36E).opacity(0.14),
                primaryInk: Color(hex: 0x356F44),
                cool: Color(hex: 0x3DA2B8),
                coolSoft: Color(hex: 0x3DA2B8).opacity(0.14),
                coolInk: Color(hex: 0x1E7082),
                hot: Color(hex: 0xE07E54),
                hotSoft: Color(hex: 0xE07E54).opacity(0.15),
                hotInk: Color(hex: 0xAB4E27),
                text: Color(hex: 0x223125),
                muted: Color(hex: 0x5F7563),
                glowA: Color(hex: 0x5CA36E).opacity(0.15),
                glowB: Color(hex: 0x3DA2B8).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        case .aurora:
            return ThemePalette(
                isDark: false,
                bg: Color(hex: 0xF3F6FA),
                bgTranslucent: Color(hex: 0xF3F6FA).opacity(0.84),
                card: Color(hex: 0xFFFFFF).opacity(0.92),
                cardSubtle: Color(hex: 0xE8EEF6).opacity(0.85),
                border: Color(hex: 0xCED8E6),
                track: Color(hex: 0xE1E8F2),
                pillBg: Color(hex: 0xFFFFFF).opacity(0.86),
                primary: Color(hex: 0x6B7FA6),
                primarySoft: Color(hex: 0x6B7FA6).opacity(0.15),
                primaryInk: Color(hex: 0x42567A),
                cool: Color(hex: 0x29B6B0),
                coolSoft: Color(hex: 0x29B6B0).opacity(0.14),
                coolInk: Color(hex: 0x137C77),
                hot: Color(hex: 0xE57A44),
                hotSoft: Color(hex: 0xE57A44).opacity(0.15),
                hotInk: Color(hex: 0xB34E1C),
                text: Color(hex: 0x1E2530),
                muted: Color(hex: 0x5F6C80),
                glowA: Color(hex: 0x6B7FA6).opacity(0.15),
                glowB: Color(hex: 0x29B6B0).opacity(0.14),
                alert: Color(hex: 0xE11D48),
                alertSoft: Color(hex: 0xE11D48).opacity(0.14),
                warn: Color(hex: 0xD97706),
                warnSoft: Color(hex: 0xD97706).opacity(0.14)
            )
        }
    }

    private var darkPalette: ThemePalette {
        switch self {
        case .sakura:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x1B1418),
                bgTranslucent: Color(hex: 0x1B1418).opacity(0.82),
                card: Color(hex: 0x261D22).opacity(0.92),
                cardSubtle: Color(hex: 0x30242B).opacity(0.88),
                border: Color(hex: 0x45323C),
                track: Color(hex: 0x34262E),
                pillBg: Color(hex: 0x2E2329).opacity(0.90),
                primary: Color(hex: 0xFF8FB1),
                primarySoft: Color(hex: 0xFF8FB1).opacity(0.18),
                primaryInk: Color(hex: 0xFFB5CC),
                cool: Color(hex: 0x7CC4FF),
                coolSoft: Color(hex: 0x7CC4FF).opacity(0.18),
                coolInk: Color(hex: 0xA8D9FF),
                hot: Color(hex: 0xFF9870),
                hotSoft: Color(hex: 0xFF9870).opacity(0.18),
                hotInk: Color(hex: 0xFFB89C),
                text: Color(hex: 0xFDF2F6),
                muted: Color(hex: 0xB898A6),
                glowA: Color(hex: 0xFF8FB1).opacity(0.14),
                glowB: Color(hex: 0x7CC4FF).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        case .mint:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x111918),
                bgTranslucent: Color(hex: 0x111918).opacity(0.82),
                card: Color(hex: 0x182422).opacity(0.92),
                cardSubtle: Color(hex: 0x202F2D).opacity(0.88),
                border: Color(hex: 0x2D423F),
                track: Color(hex: 0x223330),
                pillBg: Color(hex: 0x1E2D2B).opacity(0.90),
                primary: Color(hex: 0x5EEAD4),
                primarySoft: Color(hex: 0x5EEAD4).opacity(0.18),
                primaryInk: Color(hex: 0x99F6E4),
                cool: Color(hex: 0x7DD3FC),
                coolSoft: Color(hex: 0x7DD3FC).opacity(0.18),
                coolInk: Color(hex: 0xBAE6FD),
                hot: Color(hex: 0xFFA77E),
                hotSoft: Color(hex: 0xFFA77E).opacity(0.18),
                hotInk: Color(hex: 0xFFC5A8),
                text: Color(hex: 0xECF8F6),
                muted: Color(hex: 0x8FB2AD),
                glowA: Color(hex: 0x5EEAD4).opacity(0.13),
                glowB: Color(hex: 0x7DD3FC).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        case .lavender:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x171320),
                bgTranslucent: Color(hex: 0x171320).opacity(0.82),
                card: Color(hex: 0x221C2E).opacity(0.92),
                cardSubtle: Color(hex: 0x2B243A).opacity(0.88),
                border: Color(hex: 0x3D3352),
                track: Color(hex: 0x2E2640),
                pillBg: Color(hex: 0x2A2238).opacity(0.90),
                primary: Color(hex: 0xB89EFF),
                primarySoft: Color(hex: 0xB89EFF).opacity(0.18),
                primaryInk: Color(hex: 0xD4C4FF),
                cool: Color(hex: 0xFFA3C7),
                coolSoft: Color(hex: 0xFFA3C7).opacity(0.18),
                coolInk: Color(hex: 0xFFC4DB),
                hot: Color(hex: 0xFF9C84),
                hotSoft: Color(hex: 0xFF9C84).opacity(0.18),
                hotInk: Color(hex: 0xFFBDAE),
                text: Color(hex: 0xF4F0FC),
                muted: Color(hex: 0xA698BF),
                glowA: Color(hex: 0xB89EFF).opacity(0.14),
                glowB: Color(hex: 0xFFA3C7).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        case .peach:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x1C1512),
                bgTranslucent: Color(hex: 0x1C1512).opacity(0.82),
                card: Color(hex: 0x271E1A).opacity(0.92),
                cardSubtle: Color(hex: 0x322621).opacity(0.88),
                border: Color(hex: 0x47362E),
                track: Color(hex: 0x352923),
                pillBg: Color(hex: 0x30241F).opacity(0.90),
                primary: Color(hex: 0xFFA07A),
                primarySoft: Color(hex: 0xFFA07A).opacity(0.18),
                primaryInk: Color(hex: 0xFFC1A8),
                cool: Color(hex: 0x7EC8FF),
                coolSoft: Color(hex: 0x7EC8FF).opacity(0.18),
                coolInk: Color(hex: 0xAEDDFF),
                hot: Color(hex: 0xFF829F),
                hotSoft: Color(hex: 0xFF829F).opacity(0.18),
                hotInk: Color(hex: 0xFFAEC1),
                text: Color(hex: 0xFFF2EE),
                muted: Color(hex: 0xBFA096),
                glowA: Color(hex: 0xFFA07A).opacity(0.14),
                glowB: Color(hex: 0x7EC8FF).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        case .matcha:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x131914),
                bgTranslucent: Color(hex: 0x131914).opacity(0.82),
                card: Color(hex: 0x1C251E).opacity(0.92),
                cardSubtle: Color(hex: 0x243027).opacity(0.88),
                border: Color(hex: 0x334537),
                track: Color(hex: 0x263329),
                pillBg: Color(hex: 0x222E25).opacity(0.90),
                primary: Color(hex: 0x86D69B),
                primarySoft: Color(hex: 0x86D69B).opacity(0.18),
                primaryInk: Color(hex: 0xB1E7BF),
                cool: Color(hex: 0x74D1E3),
                coolSoft: Color(hex: 0x74D1E3).opacity(0.18),
                coolInk: Color(hex: 0xA6E4F0),
                hot: Color(hex: 0xFFA47B),
                hotSoft: Color(hex: 0xFFA47B).opacity(0.18),
                hotInk: Color(hex: 0xFFC3A8),
                text: Color(hex: 0xEFF7F0),
                muted: Color(hex: 0x93AC98),
                glowA: Color(hex: 0x86D69B).opacity(0.13),
                glowB: Color(hex: 0x74D1E3).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        case .aurora:
            return ThemePalette(
                isDark: true,
                bg: Color(hex: 0x13161B),
                bgTranslucent: Color(hex: 0x13161B).opacity(0.82),
                card: Color(hex: 0x1C2129).opacity(0.92),
                cardSubtle: Color(hex: 0x242B36).opacity(0.88),
                border: Color(hex: 0x333D4C),
                track: Color(hex: 0x262E3A),
                pillBg: Color(hex: 0x222833).opacity(0.90),
                primary: Color(hex: 0x9DB4DE),
                primarySoft: Color(hex: 0x9DB4DE).opacity(0.18),
                primaryInk: Color(hex: 0xC2D3F0),
                cool: Color(hex: 0x5CE6DF),
                coolSoft: Color(hex: 0x5CE6DF).opacity(0.18),
                coolInk: Color(hex: 0x99F3EE),
                hot: Color(hex: 0xFF9D6B),
                hotSoft: Color(hex: 0xFF9D6B).opacity(0.18),
                hotInk: Color(hex: 0xFFBF9E),
                text: Color(hex: 0xF0F3F8),
                muted: Color(hex: 0x93A0B4),
                glowA: Color(hex: 0x9DB4DE).opacity(0.13),
                glowB: Color(hex: 0x5CE6DF).opacity(0.12),
                alert: Color(hex: 0xFB7185),
                alertSoft: Color(hex: 0xFB7185).opacity(0.20),
                warn: Color(hex: 0xFBBF24),
                warnSoft: Color(hex: 0xFBBF24).opacity(0.18)
            )
        }
    }
}

struct ThemePalette: Sendable {
    let isDark: Bool
    let bg: Color
    let bgTranslucent: Color
    let card: Color
    let cardSubtle: Color
    let border: Color
    let track: Color
    let pillBg: Color
    let primary: Color
    let primarySoft: Color
    let primaryInk: Color
    let cool: Color
    let coolSoft: Color
    let coolInk: Color
    let hot: Color
    let hotSoft: Color
    let hotInk: Color
    let text: Color
    let muted: Color
    let glowA: Color
    let glowB: Color
    let alert: Color
    let alertSoft: Color
    let warn: Color
    let warnSoft: Color
}

enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum GlassEffectLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case reduced

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .reduced: return "精简"
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

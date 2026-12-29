import SwiftUI
import AppKit

/// Status bar template icon: "直角切口 · 裂菱核心" (18x18 pt, pure 90° diagonal channel cuts, isTemplate = true).
func makeOMENStatusBarIcon(size: CGFloat = 18) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let s = rect.width / 18.0
        let h: CGFloat = 5.7 * s      // 菱形半边长
        let r: CGFloat = 1.9 * s      // 仅保留外围四角圆角
        let g: CGFloat = 0.85 * s     // 中间切口半宽（总缝宽 1.7pt）
        let ringR: CGFloat = 3.05 * s // 中心负空间圆环半径
        let dotR: CGFloat = 1.65 * s  // 中心实心核心半径
        let theta = asin(g / ringR)
        let xi = sqrt(ringR * ringR - g * g)

        func makeHalfPath() -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -h, y: -g))                    // 左切口：纯 90° 直角
            p.addLine(to: CGPoint(x: -h, y: -h + r))
            p.addArc(center: CGPoint(x: -h + r, y: -h + r),
                     radius: r, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: false)
            p.addLine(to: CGPoint(x: h - r, y: -h))
            p.addArc(center: CGPoint(x: h - r, y: -h + r),
                     radius: r, startAngle: 1.5 * .pi, endAngle: 2.0 * .pi, clockwise: false)
            p.addLine(to: CGPoint(x: h, y: -g))                  // 右切口：纯 90° 直角
            p.addLine(to: CGPoint(x: xi, y: -g))
            p.addArc(center: .zero, radius: ringR,
                     startAngle: -theta, endAngle: -.pi + theta, clockwise: true)
            p.closeSubpath()
            return p
        }

        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: .pi / 4) // 旋转 45°，切口呈左上→右下
        ctx.setFillColor(NSColor.black.cgColor)

        let half = makeHalfPath()
        ctx.addPath(half)
        ctx.fillPath()

        ctx.rotate(by: .pi)
        ctx.addPath(half)
        ctx.fillPath()

        ctx.fillEllipse(in: CGRect(x: -dotR, y: -dotR, width: dotR * 2, height: dotR * 2))
        ctx.restoreGState()
        return true
    }
    image.isTemplate = true
    return image
}

/// Minimalist 1.5pt geometric laptop outline icon (pure SwiftUI Path — zero Canvas/flowers/emoji).
struct OMENLaptopIcon: View {
    var color: Color
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Path { p in
                let w = size
                let h = size
                let screenRect = CGRect(x: w * 0.14, y: h * 0.16, width: w * 0.72, height: h * 0.48)
                p.addRoundedRect(in: screenRect, cornerSize: CGSize(width: 2.2, height: 2.2))
                p.move(to: CGPoint(x: w * 0.06, y: h * 0.76))
                p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.76))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

            Path { p in
                let cx = size * 0.50
                let cy = size * 0.40
                let r = size * 0.12
                p.move(to: CGPoint(x: cx, y: cy - r))
                p.addLine(to: CGPoint(x: cx + r, y: cy))
                p.addLine(to: CGPoint(x: cx, y: cy + r))
                p.addLine(to: CGPoint(x: cx - r, y: cy))
                p.closeSubpath()
            }
            .fill(color.opacity(0.85))
        }
        .frame(width: size, height: size)
    }
}

/// 4-blade geometric fan vector that rotates smoothly proportional to RPM and stops at 0 RPM.
struct SpinningFanIcon: View {
    let rpm: Int
    let tint: Color
    let reduceMotion: Bool
    var size: CGFloat = 15

    var body: some View {
        if rpm <= 0 || reduceMotion {
            FanBladesShape()
                .stroke(tint, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let rps = max(0.35, min(3.2, Double(rpm) / 1400.0))
                let angle = (timeline.date.timeIntervalSinceReferenceDate * rps * 360.0)
                    .truncatingRemainder(dividingBy: 360.0)
                FanBladesShape()
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(angle))
            }
        }
    }
}

struct FanBladesShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.46

        // Center hub circle
        let hubR = r * 0.24
        path.addEllipse(in: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2))

        // 4 minimalist swept geometric blades
        for i in 0..<4 {
            let baseAngle = Double(i) * (.pi / 2.0)
            let p1 = CGPoint(x: cx + cos(baseAngle) * hubR, y: cy + sin(baseAngle) * hubR)
            let ctrl = CGPoint(
                x: cx + cos(baseAngle + 0.52) * r * 0.85,
                y: cy + sin(baseAngle + 0.52) * r * 0.85
            )
            let tip = CGPoint(
                x: cx + cos(baseAngle + 0.14) * r,
                y: cy + sin(baseAngle + 0.14) * r
            )
            let ret = CGPoint(
                x: cx + cos(baseAngle - 0.28) * hubR * 1.15,
                y: cy + sin(baseAngle - 0.28) * hubR * 1.15
            )
            path.move(to: p1)
            path.addQuadCurve(to: tip, control: ctrl)
            path.addLine(to: ret)
        }
        return path
    }
}

/// Crisp 1.5pt geometric CPU icon.
struct CPUChipIcon: View {
    var color: Color
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: "cpu")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(color)
    }
}

/// Crisp 1.5pt GPU chip/display icon.
struct GPUCardIcon: View {
    var isDiscrete: Bool
    var color: Color
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: isDiscrete ? "display" : "rectangle.inset.filled.and.person.filled")
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(color)
            .overlay {
                if !isDiscrete {
                    EmptyView()
                }
            }
    }
}

struct GPUGeometricIcon: View {
    var isDiscrete: Bool
    var color: Color
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: isDiscrete ? "square.stack.3d.up" : "display")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(color)
    }
}

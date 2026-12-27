import SwiftUI

/// Building entrance: green door, brass handle, lamp and bell panel. The drawing shows the state of the app:
/// panel and lamp light up when the bell rings; the leaf swings and light pours out when the door opens.
struct DoorDrawing: View {
    var open = false
    var ringing = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let width: CGFloat = 280, height: CGFloat = 330

    var body: some View {
        GeometryReader { g in
            let o = min(g.size.width / width, g.size.height / height)
            scene
                .frame(width: width, height: height)
                .scaleEffect(o)
                .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(width / height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var lit: Bool { open || ringing || scheme == .dark }

    private var scene: some View {
        ZStack(alignment: .bottom) {
            glowPool
            ground
            casing.padding(.bottom, 16)
            lamp.frame(maxHeight: .infinity, alignment: .top)
            panel.offset(x: 112, y: -130)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.12), value: open)
        .animation(.smooth(duration: 0.4), value: ringing)
    }

    private var glowPool: some View {
        Ellipse()
            .fill(RadialGradient(colors: [.glow.opacity(0.5), .glow.opacity(0)], center: .center, startRadius: 4, endRadius: 150))
            .frame(width: 300, height: 340)
            .offset(y: -20)
            .opacity(open ? 1 : ringing ? 0.55 : scheme == .dark ? 0.28 : 0)
    }

    private var ground: some View {
        ZStack(alignment: .bottom) {
            if open {
                LightPath().fill(LinearGradient(colors: [.glow.opacity(0.75), .glow.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 210, height: 16)
                    .transition(.opacity)
            }
            Capsule().fill(Color.casing).frame(width: 232, height: 6).offset(y: -12)
            RoundedRectangle(cornerRadius: 3).fill(Color.casing).frame(width: 176, height: 10).offset(y: -15)
        }
    }

    private var arch: UnevenRoundedRectangle { UnevenRoundedRectangle(topLeadingRadius: 66, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 66, style: .continuous) }

    private var casing: some View {
        ZStack(alignment: .bottom) {
            UnevenRoundedRectangle(topLeadingRadius: 78, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 78, style: .continuous)
                .fill(Color.casing)
                .frame(width: 160, height: 270)
            arch
                .fill(LinearGradient(colors: [Color(hex: 0xFFE9BE), .glow, Color(hex: 0xF0B65C)], startPoint: .top, endPoint: .bottom))
                .frame(width: 136, height: 258)
            leaf
                .frame(width: 136, height: 258)
                .rotation3DEffect(.degrees(open ? -68 : 0), axis: (0, 1, 0), anchor: .leading, perspective: 0.45)
        }
    }

    private var leaf: some View {
        ZStack {
            arch.fill(Color.door)
            arch.strokeBorder(Color.doorDark, lineWidth: 5)
            // Frosted glass
            UnevenRoundedRectangle(topLeadingRadius: 34, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 34, style: .continuous)
                .fill(LinearGradient(colors: glassColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { GlassLines().stroke(Color.doorDark.opacity(0.9), lineWidth: 4) }
                .overlay { UnevenRoundedRectangle(topLeadingRadius: 34, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 34, style: .continuous).strokeBorder(Color.doorDark, lineWidth: 4) }
                .frame(width: 74, height: 150)
                .offset(y: -26)
            RoundedRectangle(cornerRadius: 5).strokeBorder(Color.doorDark, lineWidth: 4).frame(width: 74, height: 42).offset(y: 92)
            Capsule().fill(LinearGradient(colors: [Color(hex: 0xF3D08F), .brass, Color(hex: 0xB98A3C)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 7, height: 58)
                .offset(x: 52, y: 14)
        }
    }

    private var glassColors: [Color] {
        lit ? [Color(hex: 0xFFE3AE), Color(hex: 0xF4BE6B)] : [Color(hex: 0xDDEBE6), Color(hex: 0xA9C7BD)]
    }

    private var lamp: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2).fill(Color.casing).frame(width: 34, height: 6)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 11, bottomTrailingRadius: 11, topTrailingRadius: 3)
                .fill(lit ? Color.glow : Color(hex: 0xE9DFC6))
                .frame(width: 24, height: 13)
                .shadow(color: .glow.opacity(lit ? 0.9 : 0), radius: 14, y: 5)
        }
        .offset(y: 18)
    }

    private var panel: some View {
        ZStack {
            if ringing && !reduceMotion { BellRings() }
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.casing)
                .frame(width: 26, height: 52)
            VStack(spacing: 3.5) {
                ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.doorDark.opacity(0.55)).frame(width: 12, height: 2) }
                Circle().fill(ringing ? Color.glow : Color.brass).frame(width: 11, height: 11)
                    .shadow(color: .glow.opacity(ringing ? 1 : 0), radius: 7)
                    .padding(.top, 5)
            }
        }
        .frame(width: 26, height: 52)
    }
}

private struct LightPath: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX - 66, y: 0)); p.addLine(to: CGPoint(x: r.midX + 66, y: 0))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}

private struct GlassLines: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: 0)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            for y in [0.36, 0.68] { p.move(to: CGPoint(x: 0, y: r.height * y)); p.addLine(to: CGPoint(x: r.maxX, y: r.height * y)) }
        }
    }
}

private struct BellRings: View {
    var body: some View {
        TimelineView(.animation) { t in
            Canvas { c, b in
                let s = t.date.timeIntervalSinceReferenceDate, m = CGPoint(x: b.width / 2, y: b.height / 2 + 11)
                for i in 0..<3 {
                    let e = (s / 1.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1), y = 8 + e * 44
                    c.stroke(Path(ellipseIn: CGRect(x: m.x - y, y: m.y - y, width: y * 2, height: y * 2)), with: .color(.glow.opacity((1 - e) * 0.8)), lineWidth: 2.5)
                }
            }
            .frame(width: 130, height: 130)
        }
    }
}

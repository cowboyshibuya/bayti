import SwiftUI

// Used by the app and its widgets.

/// Bayti's colours: warm near-black and warm white, with one orange glow.
/// Nonisolated: SwiftUI resolves dynamic colours on its render thread while animating.
nonisolated extension Color {
    init(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32) {
        self.init(uiColor: UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light).withAlphaComponent(lightAlpha)
        })
    }
    static let page = Color(light: 0xFBFAF8, dark: 0x050403)
    static let surface = Color(light: 0xFFFFFF, dark: 0x171613)
    /// Fields and quiet buttons on a white sheet or card.
    static let well = Color(light: 0xF4F4F5, dark: 0x262420)
    /// Controls straight on the page. White in light mode, because any grey turns muddy over the glow.
    static let control = Color(light: 0xFFFFFF, dark: 0x262420)
    /// Date buttons on a tinted card.
    static let raised = Color(light: 0xFFFFFF, dark: 0x45413A)
    /// The chosen part of a segmented control, which is white in light mode.
    static let chosen = Color(light: 0xECECEE, dark: 0x45413A)
    static let hairline = Color(light: 0x000000, lightAlpha: 0.07, dark: 0x2A2824)
    static let ink = Color(light: 0x12110F, dark: 0xF3F1ED)
    static let inkSoft = Color(light: 0x66666B, dark: 0xA3A099)
    /// Text on an ink button.
    static let onInk = Color(light: 0xFFFFFF, dark: 0x12110F)
    /// The glow's orange, dark enough for text on light.
    static let accent = Color(light: 0xB4560F, dark: 0xF39A4A)
    static let accentWash = Color(light: 0xFCEBDA, dark: 0x35220F)
    static let positive = Color(light: 0x1C7A3E, dark: 0x5FCB83)
    static let urgent = Color(light: 0xC2332F, dark: 0xFF8B7D)
}

nonisolated extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Colours that tell kinds of things apart. The first eight stay distinguishable for colour-blind people in this order.
nonisolated enum Hue {
    static let blue = Color(light: 0x257DE0, dark: 0x338CED), orange = Color(light: 0xF47230, dark: 0xE76624)
    static let aqua = Color(light: 0x00B894, dark: 0x00A888), yellow = Color(light: 0xF2A600, dark: 0xD28E05)
    static let magenta = Color(light: 0xEE7FAC, dark: 0xE24D8B), green = Color(light: 0x008A17, dark: 0x0AAC23)
    static let violet = Color(light: 0x6A4CE2, dark: 0x9887EF), red = Color(light: 0xEC4647, dark: 0xEB6263)
    static let grey = Color(light: 0x8A8780, dark: 0x7C7972)
}

extension ExpenseCategory {
    var tint: Color {
        switch self {
        case .groceries: Hue.blue
        case .eatingOut: Hue.orange
        case .home: Hue.aqua
        case .transport: Hue.yellow
        case .health: Hue.magenta
        case .kids: Hue.green
        case .leisure: Hue.violet
        case .other: Hue.grey
        }
    }
}

extension Date {
    /// "tomorrow", "in 4 days", then the date itself beyond a week. Whole days, never hours.
    var relativeDay: String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: self)).day ?? 0
        guard abs(days) <= 7 else { return formatted(.dateTime.day().month(.wide)) }
        let f = RelativeDateTimeFormatter()
        f.dateTimeStyle = .named
        return f.localizedString(from: DateComponents(day: days))
    }
}

nonisolated extension String {
    var capitalizedFirst: String { prefix(1).localizedUppercase + dropFirst() }
}

// MARK: Background

/// The dashboard's light: a warm glow from the top left, and a faint one from the top centre.
struct Glow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    var strength = 1.0
    @State private var breathing = false

    var body: some View {
        GeometryReader { g in
            let reach = hypot(g.size.width * 0.82, g.size.height)
            let dark = scheme == .dark
            ZStack {
                Color.page
                RadialGradient(colors: [dark ? .white.opacity(0.07) : .black.opacity(0.03), .clear],
                               center: UnitPoint(x: 0.5, y: -0.1), startRadius: 0, endRadius: reach * 0.4)
                RadialGradient(stops: [.init(color: warm(dark, 1), location: 0), .init(color: warm(dark, 0.55), location: 0.4), .init(color: warm(dark, 0), location: 1)],
                               center: UnitPoint(x: 0.18, y: 0), startRadius: 0, endRadius: reach * 0.56)
                    .scaleEffect(breathing ? 1.12 : 1, anchor: UnitPoint(x: 0.18, y: 0))
                    .opacity(breathing ? 1 : 0.82)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 7).repeatForever(autoreverses: true)) { breathing = true }
        }
    }

    private func warm(_ dark: Bool, _ part: Double) -> Color {
        Color(uiColor: UIColor(hex: dark ? 0xFF8030 : 0xFFB45F)).opacity((dark ? 0.30 : 0.34) * part * strength)
    }
}

struct Bar: View {
    let fraction: Double
    var height: CGFloat = 10
    var tint: Color = .ink
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.well)
            Capsule().fill(tint).frame(width: max(height, g.size.width * min(max(fraction, 0), 1)))
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

/// Bayti's mark: a roof over ب, with its dot glowing.
struct BaytiMark: View {
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            Strokes().stroke(Color(light: 0x4A3B78, dark: 0xFFF4E8), style: .init(lineWidth: size * 0.115, lineCap: .round, lineJoin: .round))
            Circle().fill(Color(light: 0xE8854A, dark: 0xFFB066)).frame(width: size * 0.15).shadow(color: Hue.orange.opacity(0.6), radius: size * 0.1)
                .position(x: size * 0.5, y: size * 0.9)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
    nonisolated private struct Strokes: Shape {
        func path(in r: CGRect) -> Path {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.width * x, y: r.height * y) }
            var s = Path()
            s.move(to: p(0.13, 0.32)); s.addLine(to: p(0.5, 0.02)); s.addLine(to: p(0.87, 0.32))
            s.move(to: p(0.13, 0.5))
            s.addCurve(to: p(0.5, 0.7), control1: p(0.13, 0.65), control2: p(0.26, 0.7))
            s.addCurve(to: p(0.87, 0.5), control1: p(0.74, 0.7), control2: p(0.87, 0.65))
            return s
        }
    }
}

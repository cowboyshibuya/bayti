import SwiftUI

/// Nothing here yet: three little cards fan out, a few words, and the one thing to do about it.
struct EmptyState: View {
    let symbol: String
    let tint: Color
    /// The cards behind: what this place could hold.
    let others: [(symbol: String, tint: Color)]
    let title: Text
    let text: LocalizedStringKey
    var button: LocalizedStringKey?
    var action: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    @State private var open = false
    @State private var floating = false

    var body: some View {
        VStack(spacing: 0) {
            if !size.isAccessibilitySize { art.padding(.bottom, 26).accessibilityHidden(true) }
            title.font(.title2.bold()).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Color.inkSoft).padding(.top, 6)
            if let button { BigButton(title: button, action: action).frame(maxWidth: 280).padding(.top, 22) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: .infinity)
        .onAppear {
            if still { open = true; return }
            withAnimation(.spring(duration: 0.7, bounce: 0.35).delay(0.08)) { open = true }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true).delay(0.8)) { floating = true }
        }
    }

    private var art: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [tint.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: 110))
                .frame(width: 220, height: 220).scaleEffect(open ? 1 : 0.5).opacity(open ? 1 : 0)
            if others.count > 1 {
                card(others[0].symbol, others[0].tint, 38).rotationEffect(.degrees(open ? -13 : 0)).offset(x: open ? -72 : 0, y: open ? (floating ? 6 : 14) : 0)
                card(others[1].symbol, others[1].tint, 38, .trailing).rotationEffect(.degrees(open ? 12 : 0)).offset(x: open ? 72 : 0, y: open ? (floating ? 16 : 8) : 0)
            }
            card(symbol, tint, 52).scaleEffect(open ? 1.16 : 0.8).offset(y: floating ? -7 : 0)
        }
        .frame(height: 170)
    }

    private func card(_ symbol: String, _ tint: Color, _ disc: CGFloat, _ side: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: side, spacing: 9) {
            Disc(symbol: symbol, tint: tint, size: disc)
            Capsule().fill(Color.ink.opacity(0.14)).frame(width: 62, height: 7)
            Capsule().fill(Color.ink.opacity(0.08)).frame(width: 40, height: 7)
        }
        .padding(15).frame(width: 104, height: 122, alignment: side == .leading ? .leading : .trailing)
        .background(Color.surface, in: .rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.hairline) }
        .shadow(color: .black.opacity(0.09), radius: 14, y: 8)
    }
}

/// The main action of a page, always in reach above the tab bar.
private struct PrimaryAction: ViewModifier {
    let title: LocalizedStringKey
    let shown: Bool
    let action: () -> Void
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if shown {
                BigButton(title: title, action: action).padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 12)
                    .background { LinearGradient(colors: [Color.page.opacity(0), Color.page], startPoint: .top, endPoint: .center).allowsHitTesting(false) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.morph, value: shown)
    }
}

extension View {
    func primaryAction(_ title: LocalizedStringKey, shown: Bool, action: @escaping () -> Void) -> some View {
        modifier(PrimaryAction(title: title, shown: shown, action: action))
    }
    /// A tap on anything that isn't a control puts the keyboard away.
    func tapDismissesKeyboard(then: @escaping () -> Void = {}) -> some View { contentShape(.rect).onTapGesture { hideKeyboard(); then() } }
}

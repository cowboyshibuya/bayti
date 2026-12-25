import SwiftUI

/// The first screens: a glimpse of life at home drifting past, a few words, and one thing to do.
struct Landing<Actions: View>: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var showsCards = true
    @ViewBuilder var actions: Actions
    @Environment(\.dynamicTypeSize) private var size
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            if showsCards, !size.isAccessibilitySize { DriftingCards().frame(maxHeight: .infinity) } else { Spacer() }
            ScrollView {
                VStack(spacing: 14) {
                    BaytiMark(size: 54).padding(.bottom, 8)
                    Text(title).font(.largeTitle.bold()).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Text(text).foregroundStyle(Color.inkSoft)
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .padding(.horizontal, 32).padding(.vertical, 20)
            }
            .scrollBounceBehavior(.basedOnSize).fixedSize(horizontal: false, vertical: !size.isAccessibilitySize)
            VStack(spacing: 10) { actions }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
        }
        .opacity(shown ? 1 : 0).blur(radius: shown ? 0 : 8)
        .onAppear { withAnimation(.smooth(duration: 0.8)) { shown = true } }
        .background(Glow(strength: 1.35))
    }
}

/// Small tilted cards moving slowly sideways in two rows, like things pinned to a kitchen wall.
private struct DriftingCards: View {
    @Environment(\.accessibilityReduceMotion) private var still
    private struct Card { let symbol: String, tint: Color, title: LocalizedStringKey, detail: LocalizedStringKey, tilt: Double }
    private static let rows: [[Card]] = [
        [.init(symbol: "basket", tint: Hue.blue, title: "Milk, eggs, bread", detail: "3 things to buy", tilt: -5),
         .init(symbol: "calendar", tint: Hue.violet, title: "Dentist", detail: "Tomorrow at 3", tilt: 4),
         .init(symbol: "doc.text", tint: Hue.red, title: "Electricity", detail: "Paid this morning", tilt: -3),
         .init(symbol: "figure.and.child.holdinghands", tint: Hue.green, title: "School pick-up", detail: "Every day", tilt: 5)],
        [.init(symbol: "checklist", tint: Hue.green, title: "Water the plants", detail: "Done", tilt: 4),
         .init(symbol: "umbrella", tint: Hue.aqua, title: "Home insurance", detail: "Safe in documents", tilt: -4),
         .init(symbol: "note.text", tint: Hue.yellow, title: "Wi-Fi code", detail: "On a shared note", tilt: 3),
         .init(symbol: "fork.knife", tint: Hue.orange, title: "Pizza night", detail: "Friday, everyone", tilt: -5)],
    ]
    private let step: CGFloat = 196

    var body: some View {
        TimelineView(.animation(paused: still)) { clock in
            let t = still ? 0 : clock.date.timeIntervalSinceReferenceDate
            VStack(spacing: 26) {
                row(0, offset: t * 14)
                row(1, offset: -t * 11 + 90)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        .accessibilityElement(children: .ignore).accessibilityHidden(true)
    }

    private func row(_ index: Int, offset: Double) -> some View {
        let cards = Self.rows[index], length = Double(cards.count) * step
        return GeometryReader { g in
            ForEach(cards.indices, id: \.self) { i in
                let raw = (Double(i) * step - offset).truncatingRemainder(dividingBy: length)
                let x = raw < 0 ? raw + length : raw
                card(cards[i]).position(x: x - step / 2, y: g.size.height / 2)
            }
        }
        .frame(height: 150)
    }

    private func card(_ c: Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Disc(symbol: c.symbol, tint: c.tint, size: 42).padding(.bottom, 10)
            Text(c.title).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Color.ink)
            Text(c.detail).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(Color.inkSoft)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(16).frame(width: 170, height: 136, alignment: .leading)
        .card(28)
        .rotationEffect(.degrees(c.tilt))
    }
}

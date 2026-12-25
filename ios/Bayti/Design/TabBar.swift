import SwiftUI

extension AppTab {
    static let all: [AppTab] = [.home, .plan, .money, .household]
    var title: LocalizedStringKey {
        switch self { case .home: "tab.home"; case .plan: "Plan"; case .money: "Money"; case .household: "Household" }
    }
    var symbol: String {
        switch self { case .home: "house"; case .plan: "calendar"; case .money: "creditcard"; case .household: "person.2" }
    }
}

/// Four places on floating glass, and one round button that adds anything.
///
/// Press and a lens rises under the finger; slide it to another tab and let go. Scrolling down a page
/// folds the bar into a single circle, and scrolling back up or tapping it opens it again.
struct TabBar: View {
    static let size: CGFloat = 60
    /// How far the bar sits above the safe area: it dips towards the home indicator where there is one.
    static func lift(safeArea: CGFloat) -> CGFloat { safeArea > 0 ? -12 : 12 }
    /// The space a page keeps clear above the safe area.
    static func room(safeArea: CGFloat) -> CGFloat { size + lift(safeArea: safeArea) + 12 }

    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    /// The two ends of the lens. They move on different springs, so it stretches as it travels.
    @State private var left: CGFloat = 0
    @State private var right: CGFloat = 0
    @State private var goingRight = true
    @State private var lifted = false
    @State private var hovered: AppTab?
    @GestureState private var touching = false

    private var folded: Bool { navigator.barFolded }
    private var full: CGFloat { max(Self.size, width - (home.role.canEdit ? Self.size + 10 : 0)) }
    private var slot: CGFloat { (full - 12) / CGFloat(AppTab.all.count) }

    var body: some View {
        HStack(spacing: 0) {
            places
            Spacer(minLength: 0)
            if home.role.canEdit { add }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, 20)
        .sensoryFeedback(.selection, trigger: navigator.tab)
        .sensoryFeedback(.selection, trigger: hovered) { old, new in old != nil && new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: folded)
    }

    private var add: some View {
        Button { navigator.editing = .menu } label: {
            Image(systemName: "plus").font(.system(size: 22, weight: .bold)).foregroundStyle(Color.onInk)
                .frame(width: Self.size, height: Self.size).contentShape(.circle)
                .glassEffect(.regular.tint(.ink).interactive(), in: .circle)
        }
        .buttonStyle(.plain).accessibilityLabel("Add")
    }

    // MARK: Places

    private var places: some View {
        ZStack(alignment: .leading) {
            icons(inLens: false)
                .mask { Rectangle().padding(-20).overlay { lens.blendMode(.destinationOut) }.compositingGroup() }
            Color.clear.glassEffect(.clear, in: .capsule)
                .overlay { rim }
                .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
                .modifier(Ends(left: left, right: right, width: full, lifted: lifted, goingRight: goingRight, still: still))
                .opacity(lifted ? 1 : 0)
                .allowsHitTesting(false)
            icons(inLens: true).mask { lens }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(width: folded ? Self.size : full, height: Self.size, alignment: .leading)
        // Behind the frame, not inside it: the lens's layers keep the full width while the bar folds.
        .background { Color.clear.glassEffect(.regular, in: .capsule) }
        .contentShape(.capsule)
        .gesture(slide, isEnabled: !typeSize.isAccessibilitySize)
        .onChange(of: touching) { if !touching { settle() } }
        .animation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.2), value: folded)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isTabBar)
    }

    /// Light catching the edge of the lens.
    private var rim: some View {
        Capsule().strokeBorder(
            LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08), .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 1)
    }

    private var lens: some View {
        Capsule().modifier(Ends(left: left, right: right, width: full, lifted: lifted, goingRight: goingRight, still: still))
            .opacity(lifted ? 1 : 0)
    }

    private func icons(inLens: Bool) -> some View {
        ZStack(alignment: .leading) {
            ForEach(AppTab.all, id: \.self) { tab in
                let on = navigator.tab == tab
                let bright = inLens ? (hovered ?? navigator.tab) == tab : on
                Image(systemName: tab.symbol).symbolVariant(bright ? .fill : .none)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(bright ? Color.ink : Color.inkSoft)
                    .scaleEffect(inLens ? 1.2 : 1)
                    .frame(width: slot, height: Self.size).contentShape(.rect)
                    .onTapGesture(isEnabled: typeSize.isAccessibilitySize) { choose(tab) }
                    .accessibilityElement().accessibilityLabel(Text(tab.title))
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { choose(tab) }
                    .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.symbol) }
                    .offset(x: folded ? (Self.size - slot) / 2 : start(of: tab))
                    .opacity(folded && !on ? 0 : 1).blur(radius: folded && !on ? 6 : 0)
                    .accessibilityHidden(folded && !on)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Sliding

    private func start(of tab: AppTab) -> CGFloat { 6 + slot * CGFloat(AppTab.all.firstIndex(of: tab) ?? 0) }
    private func tab(at x: CGFloat) -> AppTab { AppTab.all[min(max(Int((x - 6) / slot), 0), AppTab.all.count - 1)] }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { touch in
                guard !folded else { return }
                if hovered == nil {
                    // Rises where the lens last rested, then goes to the finger.
                    var quiet = Transaction(); quiet.disablesAnimations = true
                    withTransaction(quiet) { place(at: start(of: navigator.tab) + slot / 2) }
                    withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.3)) { lifted = true }
                }
                hovered = tab(at: touch.location.x)
                // A tap centres on its tab; a slide follows the finger.
                let sliding = abs(touch.translation.width) > 8
                place(at: sliding ? touch.location.x : start(of: tab(at: touch.location.x)) + slot / 2)
            }
            .onEnded { touch in
                if folded { navigator.barFolded = false; return }
                guard abs(touch.location.y - Self.size / 2) < 90 else { return }
                choose(tab(at: touch.location.x))
            }
    }

    private func place(at x: CGFloat) {
        let half = slot / 2 + 10
        let x = min(max(x, half - 4), full - half + 4)
        if x + half != right { goingRight = x + half > right }
        left = x - half; right = x + half
    }

    /// Glides to the tab it's on and melts back into the bar.
    private func settle() {
        guard hovered != nil else { return }
        place(at: start(of: navigator.tab) + slot / 2)
        withAnimation(.easeOut(duration: 0.28).delay(still ? 0 : 0.16)) { lifted = false }
        hovered = nil
    }

    private func choose(_ tab: AppTab) {
        if folded { navigator.barFolded = false; return }
        hideKeyboard()
        navigator.tab = tab
    }
}

/// Puts the lens between two points. The end in front hurries and the one behind catches up.
private struct Ends: ViewModifier {
    let left: CGFloat, right: CGFloat, width: CGFloat
    let lifted: Bool, goingRight: Bool, still: Bool
    private var ahead: Animation { still ? .linear(duration: 0.05) : .spring(duration: 0.2, bounce: 0.1) }
    private var behind: Animation { still ? .linear(duration: 0.05) : .spring(duration: 0.38, bounce: 0.22) }
    func body(content: Content) -> some View {
        content
            // The insets do the animating. Left to itself, the layout would move both ends on one spring.
            .transaction { $0.animation = nil }
            .modifier(Inset(edges: .vertical, amount: lifted ? -7 : 5))
            .modifier(Inset(edges: .leading, amount: left)).animation(goingRight ? behind : ahead, value: left)
            .modifier(Inset(edges: .trailing, amount: width - right)).animation(goingRight ? ahead : behind, value: right)
            .frame(width: width, height: TabBar.size)
    }
}

private struct Inset: ViewModifier, Animatable {
    let edges: Edge.Set
    var amount: CGFloat
    var animatableData: CGFloat { get { amount } set { amount = newValue } }
    func body(content: Content) -> some View { content.padding(edges, amount) }
}

private extension View {
    @ViewBuilder func onTapGesture(isEnabled: Bool, perform action: @escaping () -> Void) -> some View {
        if isEnabled { onTapGesture(perform: action) } else { self }
    }
}

// MARK: Pages under the bar

extension EnvironmentValues {
    /// Set on the pages of the tab bar, and zero in sheets.
    @Entry var tabBarHeight: CGFloat = 0
}

/// Decides when a scroll is meant enough to fold or open the bar.
struct BarFolding {
    private var anchor: CGFloat = 0
    private var last: CGFloat = 0
    /// Offsets run from zero at the top to `end` at the bottom. Nil means leave the bar as it is.
    mutating func moved(to y: CGFloat, end: CGFloat) -> Bool? {
        defer { last = y }
        if y <= 8 { anchor = y; return false }
        // Too short to be worth it, or bouncing off the bottom.
        guard end > 80, y < end else { anchor = min(y, end); return nil }
        if (y > last) != (last > anchor) { anchor = last }
        if y - anchor > 28 { return true }
        if anchor - y > 28 { return false }
        return nil
    }
}

private struct AboveTabBar: ViewModifier {
    private struct Spot: Equatable { var y: CGFloat, end: CGFloat }
    /// Kept outside the view's state, so scrolling doesn't redraw the page.
    private final class Tracker { var folding = BarFolding(); var scrolling = false }
    @Environment(\.tabBarHeight) private var height
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(Navigator.self) private var navigator: Navigator?
    @State private var tracker = Tracker()

    func body(content: Content) -> some View {
        content.safeAreaPadding(.bottom, height)
            .onScrollPhaseChange { _, phase in tracker.scrolling = phase.isScrolling }
            .onScrollGeometryChange(for: Spot.self) {
                Spot(y: $0.contentOffset.y + $0.contentInsets.top,
                     end: $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.bounds.height)
            } action: { _, spot in
                guard height > 0, tracker.scrolling, !voiceOver, !switchControl, let navigator,
                      let fold = tracker.folding.moved(to: spot.y, end: spot.end), fold != navigator.barFolded else { return }
                navigator.barFolded = fold
            }
            .onAppear { if height > 0 { navigator?.barFolded = false } }
    }
}

extension View {
    /// Keeps the end of a page clear of the tab bar, and folds the bar as the page scrolls.
    /// Set on each page, because a navigation stack doesn't pass it down.
    func aboveTabBar() -> some View { modifier(AboveTabBar()) }
}

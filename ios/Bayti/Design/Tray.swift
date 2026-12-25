import SwiftUI

/// Closes the tray a view is shown in.
struct CloseTray { var action: () -> Void = {}; func callAsFunction() { action() } }
extension EnvironmentValues { @Entry var closeTray = CloseTray() }

/// A card that floats over the dimmed page and takes the height of whatever it holds,
/// so moving between steps reshapes it instead of opening another sheet.
private struct TrayPresenter<Item: Identifiable, Inside: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder var inside: (Item) -> Inside
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pull: CGFloat = 0
    /// How much of the screen the keyboard covers. The card is placed just above it.
    @State private var keyboard: CGFloat = 0
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.accessibilityHidden(item != nil)
            // The page shouldn't shuffle about behind the card.
            .ignoresSafeArea(item == nil ? [] : .keyboard)
            // Placed from the screen's own edges: page and keyboard both resize what's around the card.
            .overlay {
                GeometryReader { space in
                    let top = Self.window.safeAreaInsets.top + 8 - space.frame(in: .global).minY
                    let bottom = Self.window.bounds.height - keyboard - 10 - space.frame(in: .global).minY
                    ZStack(alignment: .top) {
                        if let item {
                            Color.black.opacity(0.5)
                                // With the keyboard up, the first tap only puts that away, so a slip doesn't lose what was typed.
                                .onTapGesture { if keyboard > 0 { hideKeyboard() } else { close() } }
                                .accessibilityHidden(true)
                                .transition(.opacity)
                            card(item)
                                .frame(height: max(bottom - top, 0), alignment: .bottom).padding(.top, top)
                                .transition(still ? .opacity : .move(edge: .bottom).combined(with: .offset(y: 40)))
                                .zIndex(1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .ignoresSafeArea()
            }
        .animation(.morph, value: item?.id)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let covered = max(0, Self.window.bounds.height - end.minY)
            withAnimation(.morph) { keyboard = covered }
        }
        .onChange(of: item?.id) { pull = 0; if item != nil { focused = true } }
    }

    private func card(_ item: Item) -> some View {
        VStack(spacing: 0) {
            Capsule().fill(Color.inkSoft.opacity(0.35)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).frame(height: 22).contentShape(.rect)
                .gesture(drag).accessibilityHidden(true)
            ZStack(alignment: .top) { inside(item).id(item.id).transition(.blurReplace) }
        }
        .environment(\.closeTray, CloseTray(action: close))
        .background(Color.surface)
        .tapDismissesKeyboard()
        .clipShape(.rect(cornerRadius: 40, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(Color.hairline) }
        .shadow(color: .black.opacity(0.18), radius: 30, y: 10)
        .padding(.horizontal, 10)
        .offset(y: pull)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityFocused($focused)
        .accessibilityAction(.escape, close)
    }

    private static var window: UIWindow {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? UIWindow()
    }

    private var drag: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { pull = $0.translation.height > 0 ? $0.translation.height : $0.translation.height / 12 }
            .onEnded {
                if $0.translation.height > 110 || $0.predictedEndTranslation.height > 260 { close() }
                else { withAnimation(.morph) { pull = 0 } }
            }
    }

    private func close() {
        hideKeyboard()
        withAnimation(.morph) { item = nil }
    }
}

func hideKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }

extension View {
    func tray<Item: Identifiable>(_ item: Binding<Item?>, @ViewBuilder inside: @escaping (Item) -> some View) -> some View {
        modifier(TrayPresenter(item: item, inside: inside))
    }
}

/// The top of a tray: where you are, a way back, a way out.
struct TrayHeader<Extra: View>: View {
    @Environment(\.closeTray) private var close
    let title: Text
    var back: (() -> Void)?
    @ViewBuilder var extra: Extra
    var body: some View {
        HStack(spacing: 4) {
            if let back { button("Back", "chevron.left", back).transition(.blurReplace) }
            title.font(.title3.bold()).foregroundStyle(Color.ink).lineLimit(2)
                .contentTransition(.opacity).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            extra
            button("Close", "xmark") { close() }
        }
        .padding(.leading, back == nil ? 24 : 12).padding(.trailing, 12).padding(.bottom, 6)
    }
    private func button(_ label: LocalizedStringKey, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        TrayIcon(label: label, symbol: symbol, action: action)
    }
}
extension TrayHeader where Extra == EmptyView {
    init(title: Text, back: (() -> Void)? = nil) { self.init(title: title, back: back) { EmptyView() } }
}

struct TrayIcon: View {
    let label: LocalizedStringKey
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.inkSoft)
                .frame(width: 32, height: 32).background(Color.well, in: .circle)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.press).accessibilityLabel(label)
    }
}

/// As tall as its content when there's room, scrolling when there isn't.
struct TrayScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Hug { ScrollView { content.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively) }
    }
    nonisolated private struct Hug: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let ideal = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
            return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, proposal.height ?? .infinity))
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, proposal: .init(bounds.size))
        }
    }
}

/// A question that has to be answered: symbol, words, and two capsules.
struct Confirm<Actions: View>: View {
    let symbol: String
    let title: Text
    var message: Text?
    var tint = Color.urgent
    @ViewBuilder var actions: Actions
    var body: some View {
        TrayScroll {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(tint)
                    .padding(.bottom, 4).accessibilityHidden(true)
                title.font(.title2.bold()).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                if let message { message.foregroundStyle(Color.inkSoft) }
                VStack(spacing: 10) { actions }.padding(.top, 14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 20)
        }
    }
}

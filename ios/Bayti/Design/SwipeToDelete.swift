import SwiftUI

/// Slide a row left to delete it: a little to show the button, most of the way to delete at once.
/// The system's own swipe actions only work outside lists from iOS 27.
private struct SwipeToDelete: ViewModifier {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @Environment(\.openEditing) private var openHere
    let target: Navigator.Editing
    let allowed: Bool
    /// Rows share a card and must not slide out of it. A card of its own may.
    let clips: Bool
    @State private var id = UUID()
    @State private var offset: CGFloat = 0
    @State private var start: CGFloat = 0
    @State private var width: CGFloat = 1
    private let resting: CGFloat = 84
    private var isFar: Bool { -offset > max(width * 0.55, resting + 40) }

    func body(content: Content) -> some View {
        if allowed {
            content
                // While the button shows, a tap on the row only puts it back.
                .overlay { if offset != 0 { Color.clear.contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true) } }
                .offset(x: offset)
                .overlay(alignment: .trailing) { if offset < 0 { button } }
                .clipShape(.rect.inset(by: clips ? 0 : -400))
                .contentShape(.rect)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .gesture(SidewaysPan(isOpen: offset != 0, moved: moved, ended: ended))
                .onChange(of: navigator.swiped) { if navigator.swiped != id, offset != 0 { withAnimation(.morph) { offset = 0 } } }
                .sensoryFeedback(.impact, trigger: isFar) { _, far in far }
                .accessibilityAction(named: Text("Delete"), remove)
        } else { content }
    }

    private var button: some View {
        Button(action: remove) {
            Image(systemName: "trash.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .scaleEffect(isFar ? 1.2 : 1).animation(.morph, value: isFar)
                .frame(width: max(-offset - 20, 0)).frame(minHeight: 44, maxHeight: 48)
                .background(Hue.red, in: .capsule).clipShape(.capsule)
                .padding(.trailing, 12).frame(maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.press).accessibilityHidden(true)
    }

    private func moved(_ x: CGFloat) {
        if navigator.swiped != id { navigator.swiped = id; start = offset }
        let wanted = start + x
        offset = wanted > 0 ? wanted / 12 : max(wanted, -width)
    }
    private func ended(_ speed: CGFloat) {
        if isFar { return remove() }
        let opens = offset + speed * 0.12 < -resting / 2
        withAnimation(.morph) { offset = opens ? -resting : 0 }
        start = opens ? -resting : 0
        if !opens { navigator.swiped = nil }
    }
    private func close() { withAnimation(.morph) { offset = 0 }; start = 0; navigator.swiped = nil }

    private func remove() {
        navigator.swiped = nil
        start = 0
        if target.asksBeforeDeleting {
            withAnimation(.morph) { offset = 0 }
            if let openHere { openHere(.delete(target)) } else { navigator.editing = .delete(target) }
        } else {
            withAnimation(.morph) {
                offset = -width
                target.delete(in: home)
                navigator.undo = .init { target.restore(in: home) }
            }
        }
    }
}

extension View {
    func swipeToDelete(_ target: Navigator.Editing, if allowed: Bool, clips: Bool = true) -> some View {
        modifier(SwipeToDelete(target: target, allowed: allowed, clips: clips))
    }
}

/// Only starts sideways, so the page keeps scrolling under the same finger.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let moved: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.3 && (v.x < 0 || isOpen)
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.isOpen = isOpen
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.isOpen = isOpen }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }
}

/// Says something was deleted, and offers it back for a few seconds.
struct UndoBanner: View {
    @Environment(Navigator.self) private var navigator
    var body: some View {
        ZStack {
            if let undo = navigator.undo {
                HStack(spacing: 4) {
                    Text("Deleted").foregroundStyle(Color.onInk)
                    Button { withAnimation(.morph) { undo.restore(); navigator.undo = nil } } label: {
                        Text("Undo").fontWeight(.bold).foregroundStyle(Color.onInk).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.press)
                }
                .font(.subheadline.weight(.medium)).lineLimit(1).fixedSize().padding(.leading, 20).padding(.trailing, 6)
                .background(Color.ink, in: .capsule).shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(undo.id)
                .task {
                    AccessibilityNotification.Announcement(String(localized: "Deleted")).post()
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled, navigator.undo?.id == undo.id { withAnimation(.morph) { navigator.undo = nil } }
                }
            }
        }
        .animation(.morph, value: navigator.undo?.id)
    }
}

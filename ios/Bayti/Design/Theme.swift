import SwiftUI

extension DocumentCategory {
    var tint: Color {
        switch self {
        case .invoice: Hue.red
        case .contract: Hue.violet
        case .insurance: Hue.blue
        case .identity: Hue.orange
        case .health: Hue.magenta
        case .school: Hue.yellow
        case .vehicle: Hue.aqua
        case .tax: Hue.green
        case .other: Hue.grey
        }
    }
}

extension Animation {
    /// Everything that changes shape or place.
    static let morph = Animation.spring(duration: 0.42, bounce: 0.14)
}

// MARK: Pages

/// A main page: big title, round buttons beside it, content that fades out under the status bar.
struct Page<Header: View, Content: View>: View {
    @Environment(Navigator.self) private var navigator
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { header; content }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .tapDismissesKeyboard()
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, phase in if phase == .interacting, navigator.swiped != nil { navigator.swiped = nil } }
        .scrollIndicators(.hidden)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom).frame(height: 64)
                Color.black
            }
            .ignoresSafeArea()
        }
        .aboveTabBar()
        .background(Glow())
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

struct PageTitle<Trailing: View>: View {
    let title: Text
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 8) {
            title.font(.largeTitle.bold()).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4).frame(minHeight: 48)
    }
}

struct RoundButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Color.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44).control(in: .circle)
        }
        .buttonStyle(.press)
        .accessibilityLabel(title)
    }
}

/// A titled group of rows on one shared surface.
struct Panel<Content: View, Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                trailing.font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) { content }.frame(maxWidth: .infinity).card()
        }
    }
}

extension Panel where Trailing == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

extension View {
    func card(_ radius: CGFloat = 26) -> some View {
        background(Color.surface, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline) }
            .shadow(color: .black.opacity(0.04), radius: 14, y: 6)
    }
    /// The surface of a control that sits on the page itself.
    func control(in shape: some InsettableShape) -> some View {
        background { shape.fill(Color.control).shadow(color: .black.opacity(0.04), radius: 8, y: 3) }
            .overlay { shape.strokeBorder(Color.hairline).allowsHitTesting(false) }
    }
    func inputField() -> some View {
        padding(.horizontal, 18).frame(minHeight: 58).background(Color.well, in: .rect(cornerRadius: 20))
    }
}

/// Text with something on the right, which moves below when the text is very large.
struct SideBySide<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    var body: some View {
        if size.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) { leading; HStack(spacing: 14) { trailing } }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 14) { leading; Spacer(minLength: 0); trailing }
        }
    }
}

/// A white symbol on a coloured disc.
struct Disc: View {
    let symbol: String
    var tint: Color = Hue.grey
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(tint.gradient, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Disc, two lines of text, and something on the right.
struct Row<Trailing: View>: View {
    let symbol: String
    var tint: Color = Hue.grey
    let title: Text
    var detail: Text?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Disc(symbol: symbol, tint: tint)
            SideBySide {
                VStack(alignment: .leading, spacing: 1) {
                    title.font(.body.weight(.semibold)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                    if let detail { detail.font(.subheadline).foregroundStyle(Color.inkSoft).multilineTextAlignment(.leading) }
                }
            } trailing: { trailing }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 64)
        .contentShape(.rect)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color.inkSoft.opacity(0.7)).accessibilityHidden(true)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 70
    var body: some View { Color.hairline.frame(height: 1).padding(.leading, inset) }
}

/// Rows with a line between each two.
struct Divided<Content: View>: View {
    var inset: CGFloat = 72
    @ViewBuilder var content: Content
    var body: some View {
        SwiftUI.Group(subviews: content) { rows in
            ForEach(rows) { row in
                row
                if row.id != rows.last?.id { RowDivider(inset: inset) }
            }
        }
    }
}

struct EmptyRow: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    let text: LocalizedStringKey
    /// Offers to add this right here, to those who may.
    var add: AddKind?
    init(_ text: LocalizedStringKey, add: AddKind? = nil) { self.text = text; self.add = add }
    var body: some View {
        if let add, AddKind.allowed(for: home.role).contains(add), home.role.canEdit {
            HStack(spacing: 12) {
                Text(text).foregroundStyle(Color.inkSoft)
                Spacer(minLength: 8)
                Button { navigator.editing = .add(add) } label: {
                    Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 14).frame(height: 36).background(Color.well, in: .capsule).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.press)
            }
            .padding(.leading, 18).padding(.trailing, 12).frame(maxWidth: .infinity, minHeight: 64)
        } else { Text(text).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, minHeight: 64) }
    }
}

struct Avatar: View {
    let member: Member
    var size: CGFloat = 30
    var body: some View {
        Text(member.name.prefix(1).localizedUppercase)
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(member.tint.gradient, in: .circle)
            .accessibilityLabel(member.name)
    }
}

/// An amount with its currency sign small and raised, and quieter cents.
struct MoneyText: View {
    @Environment(Household.self) private var home
    let amount: Decimal
    @ScaledMetric private var size: CGFloat
    init(_ amount: Decimal, size: CGFloat) { self.amount = amount; _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle) }

    private var styled: AttributedString {
        var text = amount.formatted(.currency(code: home.info.currency).attributed)
        for run in text.runs {
            if run.numberSymbol == .currency {
                text[run.range].font = .system(size: size * 0.52, weight: .bold, design: .rounded)
                text[run.range].baselineOffset = size * 0.3
            } else if run.numberPart == .fraction || run.numberSymbol == .decimalSeparator {
                text[run.range].foregroundColor = Color.inkSoft
            }
        }
        return text
    }
    var body: some View {
        Text(styled).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText(value: NSDecimalNumber(decimal: amount).doubleValue))
            .accessibilityLabel(home.money(amount))
    }
}

// MARK: Controls

/// Everything pressable gives a little under the finger.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PressStyle { static var press: PressStyle { .init() } }

/// The one main action. While it works, it draws in to a small spinner.
struct BigButton: View {
    enum Kind { case main, quiet, danger }
    let title: LocalizedStringKey
    var kind = Kind.main
    /// White with an edge, for a quiet button straight on the page.
    var onPage = false
    var busy = false
    var enabled = true
    let action: () -> Void
    private var fill: Color { switch kind { case .main: .ink; case .quiet: onPage ? .control : .well; case .danger: .urgent } }
    private var text: Color { kind == .quiet ? .ink : .onInk }
    var body: some View {
        Button(action: action) {
            ZStack {
                if busy { ProgressView().tint(text).transition(.blurReplace) }
                else { Text(title).font(.headline).foregroundStyle(text).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 8).transition(.blurReplace) }
            }
            .frame(maxWidth: busy ? 56 : .infinity, minHeight: 56)
            .background(fill, in: .capsule)
            .overlay { if onPage { Capsule().strokeBorder(Color.hairline) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.press)
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled || busy)
        .frame(maxWidth: .infinity)
        .animation(.morph, value: busy)
        .animation(.easeOut(duration: 0.2), value: enabled)
    }
}

/// Drag the knob all the way across. VoiceOver and Switch Control get a plain button.
struct SlideButton: View {
    let title: LocalizedStringKey
    var busy = false
    var enabled = true
    let action: () -> Void
    @State private var x: CGFloat = 0
    @State private var arrived = false
    private let knob: CGFloat = 52

    var body: some View {
        GeometryReader { g in
            let end = max(g.size.width - knob - 8, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.well)
                Capsule().fill(Color.accentWash).frame(width: x + knob + 8)
                Text(title).font(.headline).foregroundStyle(Color.inkSoft).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.leading, knob + 8).padding(.trailing, 16)
                    .frame(maxWidth: .infinity).opacity(1 - min(x / (end * 0.5), 1))
                ZStack {
                    if busy { ProgressView().tint(.onInk) } else { Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.onInk) }
                }
                .frame(width: knob, height: knob).background(Color.ink, in: .circle)
                .padding(4).offset(x: x)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { if !busy { x = min(max($0.translation.width, 0), end); arrived = x >= end * 0.97 } }
                    .onEnded { _ in
                        if arrived { withAnimation(.morph) { x = end }; action() } else { withAnimation(.morph) { x = 0 } }
                    })
            }
        }
        .frame(height: knob + 8)
        .opacity(enabled ? 1 : 0.35).allowsHitTesting(enabled && !busy)
        .sensoryFeedback(.impact, trigger: arrived) { _, new in new }
        .onChange(of: busy) { if !busy { withAnimation(.morph) { x = 0; arrived = false } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled, !busy { action() } }
    }
}

/// Two or more choices with a pill that slides between them.
struct Segments<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, LocalizedStringKey)]
    @Namespace private var space
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button { withAnimation(.morph) { selection = value } } label: {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(value == selection ? Color.ink : Color.inkSoft)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                        .background { if value == selection { Capsule().fill(Color.chosen).matchedGeometryEffect(id: "pill", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(value == selection ? .isSelected : [])
            }
        }
        .padding(4).control(in: .capsule)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct Chip: View {
    let label: Text
    let symbol: String
    let on: Bool
    /// White with an edge, for chips straight on the page.
    var onPage = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { label } icon: { Image(systemName: symbol) }
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .foregroundStyle(on ? Color.onInk : Color.ink)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(on ? Color.ink : onPage ? .control : .well, in: .capsule)
                .overlay { if onPage, !on { Capsule().strokeBorder(Color.hairline) } }
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A round checkbox with a full-size touch target.
struct Tick: View {
    var enabled = true
    let done: Bool
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 26, weight: .medium)).foregroundStyle(done ? Color.positive : Color.inkSoft.opacity(0.7))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: done)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .sensoryFeedback(.success, trigger: done) { _, new in new }
        .accessibilityLabel(label)
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}

struct ProblemText: View {
    let text: String?
    init(_ text: String?) { self.text = text }
    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.circle").font(.subheadline.weight(.medium)).foregroundStyle(Color.urgent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear { AccessibilityNotification.Announcement(text).post() }
        }
    }
}

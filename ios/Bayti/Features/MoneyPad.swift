import SwiftUI

/// An amount typed key by key, as text, so "12," and "12,5" can exist on the way to 12,50.
struct AmountEntry: Equatable {
    static let separator = Locale.current.decimalSeparator ?? "."
    private(set) var typed = ""
    /// The first digit typed over a saved amount starts a new one.
    private var replacing = false

    init() {}
    init(cents: Int) {
        let whole = cents / 100, rest = cents % 100
        typed = rest == 0 ? "\(whole)" : "\(whole)" + Self.separator + String(format: "%02d", rest)
        replacing = true
    }

    var amount: Decimal { Decimal(string: typed.replacingOccurrences(of: Self.separator, with: "."), locale: Locale(identifier: "en_US_POSIX")) ?? 0 }

    mutating func press(_ key: String) {
        defer { replacing = false }
        if key == "⌫" { _ = typed.popLast(); return }
        if replacing { typed = "" }
        if key == Self.separator {
            if !typed.contains(Self.separator) { typed += typed.isEmpty ? "0" + Self.separator : Self.separator }
            return
        }
        let parts = typed.components(separatedBy: Self.separator)
        guard parts.count < 2 || parts[1].count < 2, typed.count < 9 else { return }
        typed = typed == "0" ? key : typed + key
    }
}

/// The shape shared by expenses and bills: a big amount, a row of choices, a line of details, and a number pad
/// that folds away while the keyboard is up. Tapping the amount brings the pad back.
struct MoneyPad<Choices: View, Details: View>: View {
    @Binding var entry: AmountEntry
    /// Whether the text field in `details` has the keyboard.
    var typingText: FocusState<Bool>.Binding
    let saveTitle: LocalizedStringKey
    let canSave: Bool
    let save: () -> Void
    @ViewBuilder var choices: Choices
    @ViewBuilder var details: Details

    @Environment(\.dynamicTypeSize) private var size
    /// Follows the keyboard rather than the focus, so the pad folds exactly as the keyboard rises.
    @State private var folded = false

    var body: some View {
        VStack(spacing: 0) {
            // A scroll view takes its new height at once instead of growing into it, so only very large text gets one.
            if size.isAccessibilitySize { TrayScroll { fields } } else { fields }
            SaveButton(title: saveTitle, enabled: canSave, action: save)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            if typingText.wrappedValue { fold(true) }
        }
        .task(id: typingText.wrappedValue) {
            guard typingText.wrappedValue else { return fold(false) }
            // With a hardware keyboard nothing may slide up at all.
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { fold(true) }
        }
    }

    private func fold(_ on: Bool) { if folded != on { withAnimation(.morph) { folded = on } } }

    private var fields: some View {
        VStack(spacing: 14) {
            AmountDisplay(entry: entry, small: folded) { typingText.wrappedValue = false }
            ScrollView(.horizontal) { HStack(spacing: 8) { choices }.padding(.horizontal, 16) }.scrollIndicators(.hidden)
            details.padding(.horizontal, 16)
            Keypad(entry: $entry, folded: folded)
        }
    }
}

/// The amount being typed. While text is being typed instead, it draws in to a pill that leads back to the number pad.
private struct AmountDisplay: View {
    @Environment(Household.self) private var home
    @Environment(\.accessibilityReduceMotion) private var still
    let entry: AmountEntry
    let small: Bool
    let edit: () -> Void

    private var symbol: String { Decimal(0).formatted(.currency(code: home.info.currency).precision(.fractionLength(0))).filter { !$0.isNumber && !$0.isWhitespace } }
    private var signLeads: Bool { Decimal(1).formatted(.currency(code: home.info.currency)).first.map { !$0.isNumber } ?? true }
    private var sign: some View { Text(symbol).font(.system(size: 32, weight: .bold, design: .rounded)).alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + 20 } }

    var body: some View {
        Button(action: edit) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if signLeads { sign }
                Text(entry.typed.isEmpty ? "0" : entry.typed)
                    .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    .overlay(alignment: .trailing) { caret.offset(x: 7) }
                if !signLeads { sign.padding(.leading, 6) }
            }
            .foregroundStyle(entry.typed.isEmpty ? Color.inkSoft : Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(small ? 0.5 : 1)
            .padding(.horizontal, small ? 0 : 16)
            .frame(maxWidth: small ? 230 : .infinity).frame(height: small ? 52 : 112)
            .overlay(alignment: .trailing) {
                Image(systemName: "circle.grid.3x3.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.accent)
                    .padding(.trailing, 18).opacity(small ? 1 : 0).scaleEffect(small ? 1 : 0.4)
            }
            .background { Capsule().fill(Color.well).opacity(small ? 1 : 0).scaleEffect(small ? 1 : 1.25) }
            .contentShape(.rect)
        }
        .buttonStyle(.press).frame(maxWidth: .infinity)
        .accessibilityLabel(home.money(entry.amount))
        .accessibilityHint(small ? Text("Shows the number pad") : Text(verbatim: ""))
    }

    /// Shows that the number pad is what's writing here.
    private var caret: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { time in
            let on = still || Int(time.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Capsule().fill(Hue.orange).frame(width: 4, height: 52).opacity(on ? 1 : 0).animation(.easeInOut(duration: 0.18), value: on)
        }
        .opacity(small ? 0 : 1).accessibilityHidden(true)
    }
}

/// Folds down row by row, last row first, to make room for the keyboard.
private struct Keypad: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Binding var entry: AmountEntry
    let folded: Bool
    private static let keys = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [AmountEntry.separator, "0", "⌫"]]
    private let row: CGFloat = 54

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.keys.enumerated()), id: \.offset) { i, keys in
                HStack(spacing: 4) { ForEach(keys, id: \.self) { button($0) } }
                    .frame(height: row)
                    .scaleEffect(folded && !still ? 0.7 : 1).blur(radius: folded && !still ? 6 : 0)
                    .offset(y: folded && !still ? 44 : 0).opacity(folded ? 0 : 1)
                    .animation(.morph.delay(still ? 0 : Double(folded ? 3 - i : i) * 0.035), value: folded)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: folded ? 0 : row * 4, alignment: .top).clipped()
        .allowsHitTesting(!folded).accessibilityElement(children: folded ? .ignore : .contain).accessibilityHidden(folded)
        .sensoryFeedback(.selection, trigger: entry)
    }

    private func button(_ key: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.15)) { entry.press(key) } } label: {
            SwiftUI.Group { if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) } }
                .font(.system(size: 27, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(key == "⌫" ? Text("Delete") : Text(key))
    }
}

/// A text field beside small controls, or above them when the text is very large.
private struct DetailLine<Controls: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    let prompt: LocalizedStringKey
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    @ViewBuilder var controls: Controls
    var body: some View {
        (size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
            TextField(prompt, text: $text).submitLabel(.done).focused(focus)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(Color.well, in: .capsule)
                .overlay { Capsule().strokeBorder(Color.accent, lineWidth: 2).opacity(focus.wrappedValue ? 1 : 0) }
            HStack(spacing: 8) { controls }
        }
    }
}

/// Amount, category, done. Everything else already has a sensible value.
struct ExpenseForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    private var existing: Expense?
    @FocusState private var typingNote: Bool
    @State private var entry = AmountEntry()
    @State private var category = ExpenseCategory.groceries
    @State private var pickedCategory = false
    @State private var note = ""
    @State private var date: Date
    @State private var payerId: UUID?

    init(existing: Expense? = nil, on day: Date = .now) {
        self.existing = existing
        _date = State(initialValue: day)
        guard let existing else { return }
        _entry = State(initialValue: AmountEntry(cents: existing.amountCents))
        _category = State(initialValue: existing.kind)
        _pickedCategory = State(initialValue: true)
        _note = State(initialValue: existing.note)
        _date = State(initialValue: existing.spentOn.date)
        _payerId = State(initialValue: existing.paidBy)
    }
    private var payer: Member? { home.member(payerId) ?? home.me }

    var body: some View {
        MoneyPad(entry: $entry, typingText: $typingNote, saveTitle: existing == nil ? "Save expense" : "Save", canSave: entry.amount > 0, save: save) {
            ForEach(ExpenseCategory.allCases) { c in
                Chip(label: Text(c.label), symbol: c.symbol, on: c == category) { category = c; pickedCategory = true }
            }
        } details: {
            DetailLine(prompt: "Shop or note", text: $note, focus: $typingNote) {
                Menu {
                    Picker("Paid by", selection: $payerId) {
                        ForEach(home.allMembers.filter { $0.deletedAt == nil || $0.id == payerId }) { Text($0.name).tag(Optional($0.id)) }
                    }
                } label: {
                    if let payer { Avatar(member: payer, size: 36).frame(width: 44, height: 44) }
                }
                .accessibilityLabel("Paid by \(payer?.name ?? "")")
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date).labelsHidden()
            }
        }
        .onChange(of: note) { if !pickedCategory, let usual = home.usualCategory(for: note) { category = usual } }
    }

    private func save() {
        if let payer {
            var e = existing ?? Expense(householdId: home.info.id, amountCents: 0, category: "", note: "", spentOn: Day(date), paidBy: payer.id)
            e.amountCents = entry.amount.cents
            // Leaves a category this version doesn't know alone, unless it was changed here.
            if existing?.kind != category { e.category = category.rawValue }
            e.note = note.clipped(500)
            e.spentOn = Day(date)
            e.paidBy = payer.id
            withAnimation(.morph) { home.save(e) }
        }
        dismiss()
    }
}

/// The same steps as an expense: how much, how often, from whom, by when.
struct BillForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    private var existing: Bill?
    @FocusState private var typingName: Bool
    @State private var entry = AmountEntry()
    @State private var name = ""
    @State private var date = Date.now
    @State private var repeats: Repeat?
    @State private var reading = false

    init(existing: Bill? = nil) {
        self.existing = existing
        guard let existing else { return }
        _entry = State(initialValue: AmountEntry(cents: existing.amountCents))
        _name = State(initialValue: existing.name)
        _date = State(initialValue: existing.dueOn.date)
        _repeats = State(initialValue: existing.repeating)
    }
    private var title: String { name.clipped(200) }
    private var document: Document? { existing.flatMap(home.document(for:)) }

    var body: some View {
        MoneyPad(entry: $entry, typingText: $typingName, saveTitle: title.isEmpty && !typingName ? "Next" : existing == nil ? "Save bill" : "Save",
                 canSave: entry.amount > 0 && !(title.isEmpty && typingName), save: next) {
            Chip(label: Text("Once"), symbol: "1.circle", on: repeats == nil) { repeats = nil }
            ForEach(Repeat.forBills) { r in Chip(label: Text(r.label), symbol: "repeat", on: r == repeats) { repeats = r } }
        } details: {
            VStack(spacing: 14) {
                DetailLine(prompt: "Who is it from?", text: $name, focus: $typingName) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.inkSoft).accessibilityHidden(true)
                    DatePicker("Due", selection: $date, displayedComponents: .date).labelsHidden()
                }
                if let document, !typingName {
                    Button { reading = true } label: {
                        Row(symbol: document.kind.symbol, tint: document.kind.tint, title: Text(document.title), detail: Text("Document")) { Chevron() }
                            .background(Color.well, in: .rect(cornerRadius: 22))
                    }
                    .buttonStyle(.press).transition(.blurReplace)
                }
            }
        }
        .sheet(isPresented: $reading) {
            if let document {
                NavigationStack {
                    DocumentView(id: document.id, canEdit: false)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { reading = false } } }
                }
                .fontDesign(.rounded)
            }
        }
    }

    /// With an amount but no name yet, the button leads to what's missing.
    private func next() { if title.isEmpty { typingName = true } else { save() } }

    private func save() {
        var b = existing ?? Bill(householdId: home.info.id, name: title, amountCents: 0, dueOn: Day(date))
        let moved = !Calendar.current.isDate(date, inSameDayAs: b.dueOn.date)
        b.name = title
        b.amountCents = entry.amount.cents
        b.dueOn = Day(date)
        b.repeats = repeats?.rawValue
        // Keep "the 31st" when only the amount changes on a bill that fell on the 28th.
        if repeats == nil || repeats == .weekly { b.repeatDay = nil }
        else if moved || b.repeatDay == nil { b.repeatDay = Calendar.current.component(.day, from: date) }
        withAnimation(.morph) { home.save(b) }
        dismiss()
    }
}

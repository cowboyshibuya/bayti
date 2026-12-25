import SwiftUI

enum AddKind: String, CaseIterable, Identifiable {
    case expense, bill, event, chore, shopping, document, note
    var id: Self { self }
    static func allowed(for role: Role) -> [AddKind] { role.canEditMoney ? allCases : [.event, .chore, .shopping, .note] }
    var label: LocalizedStringResource {
        switch self {
        case .expense: "Expense"
        case .bill: "Bill"
        case .event: "Event"
        case .chore: "Task"
        case .shopping: "Shopping"
        case .document: "Document"
        case .note: "Note"
        }
    }
    var symbol: String {
        switch self {
        case .expense: "creditcard"
        case .bill: "doc.text"
        case .event: "calendar"
        case .chore: "checklist"
        case .shopping: "cart"
        case .document: "doc.viewfinder"
        case .note: "note.text"
        }
    }
    var tint: Color {
        switch self {
        case .expense: Hue.orange
        case .bill: Hue.red
        case .event: Hue.blue
        case .chore: Hue.green
        case .shopping: Hue.magenta
        case .document: Hue.violet
        case .note: Hue.yellow
        }
    }
    var newTitle: LocalizedStringKey {
        switch self {
        case .expense: "New expense"
        case .bill: "New bill"
        case .event: "New event"
        case .chore: "New task"
        case .shopping: "Shopping"
        case .document: "New document"
        case .note: "New note"
        }
    }
}

/// What every tray in the app shows: the menu, a form, or a question.
struct EditSheet: View {
    let editing: Navigator.Editing
    var body: some View {
        switch editing {
        case .member(let member): MemberTray(member: member)
        case .invite: InviteTray()
        case .leave: LeaveTray()
        case .signOut: SignOutTray()
        case .category(let id, let period): CategoryTray(id: id, period: period)
        default: EditTray(editing: editing)
        }
    }
}

/// Adds something new, or shows what a row opened. Choosing, filling in and deleting are steps of one tray.
struct EditTray: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    @Environment(Navigator.self) private var navigator
    private let original: Navigator.Editing
    /// Back to the list it was opened from, if there is one.
    private let leave: (() -> Void)?
    @State private var kind: AddKind?
    @State private var deleting: Bool
    /// Past the details, in the form.
    @State private var changing = false

    init(editing: Navigator.Editing, leave: (() -> Void)? = nil) {
        if case .delete(let target) = editing { original = target; _deleting = State(initialValue: true) }
        else { original = editing; _deleting = State(initialValue: false) }
        self.leave = leave
        _kind = State(initialValue: editing.kind)
    }
    private var editing: Navigator.Editing { original.live(in: home) ?? original }
    private var showsDetails: Bool { original.hasDetails && !changing }
    private var allowed: Bool { switch kind { case .expense, .bill, .document: home.role.canEditMoney; default: home.role.canEdit } }
    private var isNew: Bool { switch editing { case .add, .menu: true; default: false } }
    private var title: LocalizedStringKey {
        guard let kind else { return "Add" }
        if deleting { return "Delete" }
        if showsDetails { return "\(String(localized: kind.label))" }
        return isNew ? kind.newTitle : kind == .note ? "Note" : "Edit"
    }

    var body: some View {
        VStack(spacing: 0) {
            TrayHeader(title: Text(title), back: back) {
                if !isNew, !original.hasDetails, allowed, !deleting { TrayIcon(label: "Delete", symbol: "trash") { hideKeyboard(); withAnimation(.morph) { deleting = true } } }
            }
            ZStack(alignment: .top) {
                if let kind {
                    // Stays in place while asking, so changing your mind loses nothing you typed.
                    step(kind).transition(.blurReplace)
                        .frame(height: deleting ? 0 : nil, alignment: .top).clipped()
                        .opacity(deleting ? 0 : 1).allowsHitTesting(!deleting).accessibilityHidden(deleting)
                } else { AddMenu { picked in withAnimation(.morph) { kind = picked } }.transition(.blurReplace) }
                if deleting { question.transition(.blurReplace) }
            }
        }
        // Someone else deleted it.
        .onChange(of: original.live(in: home) == nil) { _, gone in if gone { finish() } }
    }

    @ViewBuilder private func step(_ kind: AddKind) -> some View {
        if showsDetails {
            DetailsView(editing: editing, canEdit: allowed) { withAnimation(.morph) { changing = true } } delete: { withAnimation(.morph) { deleting = true } }
        } else if original.hasDetails {
            // Saving leads back to the details, which show what changed.
            form(kind).id(kind).environment(\.closeTray, CloseTray(action: showDetails))
        } else { form(kind).id(kind) }
    }

    private func showDetails() { hideKeyboard(); withAnimation(.morph) { changing = false } }
    private func finish() { if let leave { leave() } else { dismiss() } }

    private var back: (() -> Void)? {
        if deleting { return { withAnimation(.morph) { deleting = false } } }
        if case .menu = editing, kind != nil { return { hideKeyboard(); withAnimation(.morph) { kind = nil } } }
        if changing { return showDetails }
        return leave
    }

    @ViewBuilder private func form(_ kind: AddKind) -> some View {
        switch kind {
        case .expense: if case .expense(let e) = editing { ExpenseForm(existing: e) } else { ExpenseForm(on: navigator.expenseDate ?? .now) }
        case .bill: if case .bill(let b) = editing { BillForm(existing: b) } else { BillForm() }
        case .shopping: if case .item(let i) = editing { ItemForm(item: i) } else { ShoppingAdder() }
        case .event: if case .event(let o) = editing { EventForm(editing: o) } else { EventForm(on: navigator.startDate) }
        case .chore: if case .chore(let c) = editing { ChoreForm(editing: c) } else { ChoreForm(on: navigator.startDate) }
        case .document: if case .document(let d) = editing { DocumentForm(editing: d) } else { DocumentAdder() }
        case .note: if case .note(let n) = editing { NoteEditor(note: n) } else { NoteEditor() }
        }
    }

    private var question: some View {
        Confirm(symbol: "trash.fill", title: Text("Delete this for everyone?"), message: editing.stopsRepeating ? Text("This also stops it from repeating.") : nil) {
            if case .event(let o) = editing, o.event.repeating != nil {
                BigButton(title: "Only this one", kind: .danger) { withAnimation(.morph) { home.remove(o, andLater: false) }; finish() }
                BigButton(title: "This one and all later ones", kind: .danger) { withAnimation(.morph) { home.remove(o, andLater: true) }; finish() }
                BigButton(title: "The whole series", kind: .danger, action: delete)
            } else {
                BigButton(title: "Delete", kind: .danger, action: delete)
            }
            BigButton(title: "Keep it", kind: .quiet) { withAnimation(.morph) { deleting = false } }
        }
    }

    private func delete() {
        withAnimation(.morph) { editing.delete(in: home) }
        finish()
    }
}

/// The commonest thing first and widest, the rest in pairs.
private struct AddMenu: View {
    @Environment(Household.self) private var home
    @Environment(\.dynamicTypeSize) private var size
    let pick: (AddKind) -> Void
    var body: some View {
        let kinds = AddKind.allowed(for: home.role)
        TrayScroll {
            VStack(spacing: 10) {
                if kinds.count % 2 == 1, let first = kinds.first { tile(first) }
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: size.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(kinds.count % 2 == 1 ? Array(kinds.dropFirst()) : kinds) { tile($0) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
    }
    private func tile(_ kind: AddKind) -> some View {
        Button { pick(kind) } label: {
            HStack(spacing: 12) {
                Disc(symbol: kind.symbol, tint: kind.tint)
                Text(kind.label).font(.body.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(12).frame(minHeight: 66).background(Color.well, in: .rect(cornerRadius: 24)).contentShape(.rect)
        }
        .buttonStyle(.press)
    }
}

/// Shopping stays open, so a whole list can go in at once.
struct ShoppingAdder: View {
    @Environment(Household.self) private var home
    var body: some View {
        TrayScroll {
            VStack(spacing: 0) {
                ShoppingEntry(focusOnAppear: true)
                ForEach(home.toBuy.reversed()) { item in
                    RowDivider()
                    ShoppingRow(item: item, opens: false)
                }
            }
            .background(Color.well, in: .rect(cornerRadius: 22))
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
    }
}

/// Something on the shopping list only has a name.
private struct ItemForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    let item: ShoppingItem
    @State private var name: String
    init(item: ShoppingItem) { self.item = item; _name = State(initialValue: item.name) }
    var body: some View {
        FormPage(canSave: !name.clipped(200).isEmpty) {
            var changed = item
            changed.name = name.clipped(200)
            withAnimation(.morph) { home.save(changed) }
            dismiss()
        } content: { TitleField(prompt: "What do you need?", text: $name) }
    }
}

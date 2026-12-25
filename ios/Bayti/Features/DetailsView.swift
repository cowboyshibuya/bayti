import SwiftUI

/// Everything known about one thing, before anyone changes it. Editing and deleting are steps from here.
struct DetailsView: View {
    @Environment(Household.self) private var home
    @Environment(\.dynamicTypeSize) private var size
    let editing: Navigator.Editing
    let canEdit: Bool
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TrayScroll {
                VStack(spacing: 20) {
                    switch editing {
                    case .expense(let e): expense(e)
                    case .bill(let b): bill(b)
                    case .event(let o): event(o)
                    case .chore(let c): chore(c)
                    default: EmptyView()
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, canEdit ? 8 : 20)
            }
            if canEdit {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    BigButton(title: "Delete", kind: .quiet, action: delete)
                    BigButton(title: "Edit", action: edit)
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
        }
    }

    // MARK: Kinds

    @ViewBuilder private func expense(_ e: Expense) -> some View {
        top(e.kind.symbol, e.kind.tint, e.note.isEmpty ? Text(e.kind.label) : Text(verbatim: e.note), amount: e.amount)
        FormCard {
            Divided(inset: 0) {
                DetailRow("Category") { Text(e.kind.label) }
                DetailRow("Date") { Text(verbatim: long(e.spentOn.date)) }
                DetailRow("Paid by") { person(e.paidBy) }
                DetailRow("\(String(localized: e.kind.label)) in \(e.spentOn.date.formatted(.dateTime.month(.wide)))") {
                    Text(home.money(home.items(in: e.kind.rawValue, during: .init(date: e.spentOn.date, unit: .month)).total)).monospacedDigit()
                }
                added(e.createdAt)
            }
        }
    }

    @ViewBuilder private func bill(_ b: Bill) -> some View {
        top("doc.text", Hue.red, Text(verbatim: b.name), amount: b.amount)
        FormCard {
            Divided(inset: 0) {
                DetailRow("Due") { Text(verbatim: long(b.dueOn.date)) }
                DetailRow("Repeats") { b.repeating.map { Text($0.label) } ?? Text("Never") }
                if let paidAt = b.paidAt {
                    DetailRow("Paid on") { Text(verbatim: long(paidAt)) }
                    if b.paidBy != nil { DetailRow("Paid by") { person(b.paidBy) } }
                } else {
                    DetailRow("Status") { Text("To pay") }
                }
                added(b.createdAt)
            }
        }
        if let document = home.document(for: b) { DocumentLink(document: document) }
    }

    @ViewBuilder private func event(_ o: Occurrence) -> some View {
        top(AddKind.event.symbol, AddKind.event.tint, Text(verbatim: o.event.title))
        FormCard {
            Divided(inset: 0) {
                DetailRow("Starts") { moment(o.start, allDay: o.event.allDay) }
                if let end = o.end { DetailRow("Ends") { moment(end, allDay: o.event.allDay) } }
                if o.event.allDay { DetailRow("Time") { Text("All day") } }
                DetailRow("Repeats") { o.event.repeating.map { Text($0.label) } ?? Text("Never") }
                if let until = o.event.repeatUntil { DetailRow("Stops repeating") { Text(verbatim: long(until.date)) } }
                if !o.event.place.isEmpty { DetailRow("Place") { Text(verbatim: o.event.place) } }
                DetailRow("Who") { who(o.event.memberId) }
                added(o.event.createdAt)
            }
        }
        note(o.event.note)
    }

    @ViewBuilder private func chore(_ c: Chore) -> some View {
        top(AddKind.chore.symbol, AddKind.chore.tint, Text(verbatim: c.title))
        FormCard {
            Divided(inset: 0) {
                DetailRow("Due") { c.dueOn.map { Text(verbatim: long($0.date)) } ?? Text("Any time") }
                DetailRow("Repeats") { c.repeating.map { Text($0.label) } ?? Text("Never") }
                DetailRow("Who") { who(c.memberId) }
                if let done = c.doneAt { DetailRow("Done") { Text(verbatim: long(done)) } }
                added(c.createdAt)
            }
        }
        note(c.note)
    }

    // MARK: Parts

    private func top(_ symbol: String, _ tint: Color, _ title: Text, amount: Decimal? = nil) -> some View {
        VStack(spacing: 8) {
            Disc(symbol: symbol, tint: tint, size: 56).padding(.bottom, 4)
            if let amount { MoneyText(amount, size: 46) }
            title.font(amount == nil ? .title2.bold() : .headline).foregroundStyle(amount == nil ? Color.ink : Color.inkSoft)
                .multilineTextAlignment(.center).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 8)
    }

    @ViewBuilder private func note(_ text: String) -> some View {
        if !text.isEmpty {
            Text(verbatim: text).foregroundStyle(Color.ink).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(18).background(Color.well, in: .rect(cornerRadius: 22))
        }
    }

    private func added(_ date: Date) -> some View {
        DetailRow("Added") { Text(date, format: .dateTime.day().month().year().hour().minute()) }
    }
    private func person(_ id: UUID?) -> some View {
        HStack(spacing: 8) {
            if let member = home.member(id) { Avatar(member: member, size: 24).accessibilityHidden(true); Text(verbatim: member.name) }
        }
    }
    @ViewBuilder private func who(_ id: UUID?) -> some View { if home.member(id) != nil { person(id) } else { Text("Everyone") } }
    private func moment(_ date: Date, allDay: Bool) -> Text {
        Text(verbatim: allDay ? long(date) : date.formatted(.dateTime.weekday().day().month().year().hour().minute()).capitalizedFirst)
    }
    private func long(_ date: Date) -> String { date.formatted(.dateTime.weekday().day().month(.wide).year()).capitalizedFirst }
}

private struct DetailRow<Value: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    let label: LocalizedStringKey
    @ViewBuilder let value: Value
    init(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) { self.label = label; self.value = value() }
    var body: some View {
        SideBySide { Text(label).foregroundStyle(Color.inkSoft) } trailing: {
            value.fontWeight(.semibold).foregroundStyle(Color.ink)
                .multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing)
        }
        .padding(.vertical, 8).frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}

/// Opens the document a bill came from, over the tray.
struct DocumentLink: View {
    let document: Document
    @State private var reading = false
    var body: some View {
        Button { reading = true } label: {
            Row(symbol: document.kind.symbol, tint: document.kind.tint, title: Text(document.title), detail: Text("Document")) { Chevron() }
                .background(Color.well, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.press)
        .sheet(isPresented: $reading) {
            NavigationStack {
                DocumentView(id: document.id, canEdit: false)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { reading = false } } }
            }
            .fontDesign(.rounded)
        }
    }
}

/// What makes up one line of a breakdown. Opening one of them stays in the same tray, with a way back.
struct CategoryTray: View {
    @Environment(Household.self) private var home
    let id: String
    let period: Household.Period
    @State private var opened: Navigator.Editing?

    private var label: LocalizedStringResource { ExpenseCategory(rawValue: id)?.label ?? "Bills" }

    var body: some View {
        ZStack(alignment: .top) {
            if let opened {
                EditTray(editing: opened) { withAnimation(.morph) { self.opened = nil } }.id(opened.id).transition(.blurReplace)
            } else { list.transition(.blurReplace) }
        }
        .environment(\.openEditing) { target in withAnimation(.morph) { opened = target } }
    }

    private var list: some View {
        let items = home.items(in: id, during: period), count = items.expenses.count + items.bills.count
        return VStack(spacing: 0) {
            TrayHeader(title: Text(label))
            TrayScroll {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        MoneyText(items.total, size: 46)
                        Text("spent in \(period.name)").font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft)
                    }
                    if count == 0 { EmptyRow("Nothing spent") } else {
                        LazyVStack(spacing: 0) {
                            ForEach(items.expenses) { e in
                                ExpenseRow(expense: e, showsDay: true)
                                if e.id != items.expenses.last?.id { RowDivider() }
                            }
                            ForEach(items.bills) { b in
                                BillRow(bill: b)
                                if b.id != items.bills.last?.id { RowDivider(inset: 72) }
                            }
                        }
                        .background(Color.well, in: .rect(cornerRadius: 22))
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
        }
    }
}

import Foundation

// What widgets and Siri read and change.

extension Snapshot {
    init(_ home: Household, now: Date = .now) {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: Self.days, to: today)!
        var items: [Item] = []
        for (day, plan) in home.plan(from: today, days: Self.days) {
            for o in plan.occurrences {
                // On the later days of something long, it's simply on that day.
                let timed = !o.event.allDay && cal.isDate(o.start, inSameDayAs: day)
                items.append(Item(kind: .event, record: o.event.id, title: o.event.title, day: day,
                                  start: timed ? o.start : nil, end: timed ? o.end : nil))
            }
        }
        for chore in home.chores where !chore.isDone {
            guard let due = chore.dueOn?.date, due < end else { continue }
            items.append(Item(kind: .chore, record: chore.id, title: chore.title, day: cal.startOfDay(for: due)))
        }
        if home.role.canEditMoney {
            for bill in home.unpaidBills where bill.dueOn.date < end {
                items.append(Item(kind: .bill, record: bill.id, title: bill.name, day: cal.startOfDay(for: bill.dueOn.date)))
            }
        }
        self.init(
            canEdit: home.role.canEdit, from: today, items: items.sorted { ($0.day, $0.id) < ($1.day, $1.id) },
            shopping: home.toBuy.prefix(Self.shoppingLimit).map { Item(kind: .shopping, record: $0.id, title: $0.name, day: today) },
            shoppingCount: home.openShopping,
            money: Money(month: cal.dateInterval(of: .month, for: now)!.start, spent: home.spent(in: now), budget: home.budget,
                         currency: home.info.currency, slices: home.breakdown(in: now).map { .init(id: $0.id, amount: $0.amount) }))
    }
}

extension Household {
    /// Only ever ticks off: tapping twice, or a widget that's a little behind, must not bring something back.
    func tick(_ id: UUID) {
        guard role.canEdit else { return }
        if let item = shopping.first(where: { $0.id == id }), !item.isDone { toggle(item) }
        if let chore = chores.first(where: { $0.id == id }), !chore.isDone { toggle(chore) }
    }

    /// The day in one or two sentences, for Siri to say.
    func spokenDay(at now: Date = .now) -> String {
        let agenda = Snapshot(self, now: now).agenda(at: now)
        guard !agenda.items.isEmpty else { return String(localized: "Nothing planned for the next two weeks.") }
        let list = agenda.items.map { item in
            if let start = item.start { return String(localized: "\(item.title) at \(start.formatted(date: .omitted, time: .shortened))") }
            return item.kind == .bill ? String(localized: "pay \(item.title)") : item.title
        }.formatted(.list(type: .and))
        if Calendar.current.isDate(agenda.day, inSameDayAs: now) { return String(localized: "Today: \(list).") }
        let day = agenda.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return String(localized: "Nothing left today. Next, \(day): \(list).")
    }

    func spokenShopping() -> String {
        guard !toBuy.isEmpty else { return String(localized: "The shopping list is empty.") }
        let named = toBuy.prefix(12).map(\.name), more = toBuy.count - named.count
        let list = (named + (more > 0 ? [String(localized: "\(more) more")] : [])).formatted(.list(type: .and))
        return String(localized: "You need \(list).")
    }

    func addExpense(_ amount: Decimal, _ category: ExpenseCategory, note: String) throws -> Expense {
        guard role.canEditMoney, let me else { throw AppModel.Problem.notAllowed }
        let expense = Expense(householdId: info.id, amountCents: amount.cents, category: category.rawValue,
                              note: note.clipped(500), spentOn: Day(.now), paidBy: me.id)
        save(expense)
        return expense
    }

    func addChore(_ title: String, due: Date?) throws -> Chore {
        guard role.canEdit else { throw AppModel.Problem.notAllowed }
        let chore = Chore(householdId: info.id, title: title.clipped(200), dueOn: due.map(Day.init))
        save(chore)
        return chore
    }
}

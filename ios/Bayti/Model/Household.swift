import SwiftUI

/// What the screens read and write. Every change is saved on the phone first, then synced.
@Observable
final class Household {
    private(set) var info: HouseholdInfo
    let userId: UUID
    var allMembers: [Member] = []
    var expenses: [Expense] = []
    var bills: [Bill] = []
    var events: [Event] = []
    var chores: [Chore] = []
    var shopping: [ShoppingItem] = []
    var documents: [Document] = []
    var notes: [Note] = []

    @ObservationIgnored let store: LocalStore
    /// Called after a local change so it can be sent.
    @ObservationIgnored var onChange: () -> Void = {}
    /// Called after any change, made here or received, so widgets can follow.
    @ObservationIgnored var onUpdate: () -> Void = {}

    init(store: LocalStore, info: HouseholdInfo, userId: UUID) {
        self.store = store
        self.info = info
        self.userId = userId
        reload()
    }

    /// Everyone who ever belonged, so old expenses keep their name.
    func member(_ id: UUID?) -> Member? { allMembers.first { $0.id == id } }
    var members: [Member] { allMembers.filter { $0.deletedAt == nil } }
    var me: Member? { members.first { $0.userId == userId } }
    var role: Role { me?.role ?? .viewer }
    var budget: Decimal? { info.budgetCents.map { Decimal($0) / 100 } }

    func money(_ amount: Decimal) -> String { amount.formatted(.currency(code: info.currency)) }
    func wholeMoney(_ amount: Decimal) -> String { amount.formatted(.currency(code: info.currency).precision(.fractionLength(0))) }

    // MARK: Totals

    /// Money out in a month: expenses, plus the bills paid in it.
    func expenses(in month: Date) -> [Expense] {
        expenses.filter { Calendar.current.isDate($0.spentOn.date, equalTo: month, toGranularity: .month) }
    }
    func billsPaid(in month: Date) -> [Bill] {
        bills.filter { bill in bill.paidAt.map { Calendar.current.isDate($0, equalTo: month, toGranularity: .month) } ?? false }
    }
    func spent(in month: Date) -> Decimal {
        expenses(in: month).reduce(0) { $0 + $1.amount } + billsPaid(in: month).reduce(0) { $0 + $1.amount }
    }
    func spent(by member: Member, in month: Date) -> Decimal {
        expenses(in: month).filter { $0.paidBy == member.id }.reduce(0) { $0 + $1.amount }
            + billsPaid(in: month).filter { $0.paidBy == member.id }.reduce(0) { $0 + $1.amount }
    }

    struct Slice: Identifiable {
        let id: String
        let label: LocalizedStringResource
        let symbol: String
        let amount: Decimal
    }
    /// Where the month's money went, biggest first.
    func breakdown(in month: Date) -> [Slice] {
        Self.slices(expenses(in: month), billsPaid(in: month))
    }
    private static func slices(_ expenses: [Expense], _ bills: [Bill]) -> [Slice] {
        var slices = Dictionary(grouping: expenses, by: \.kind).map { kind, list in
            Slice(id: kind.rawValue, label: kind.label, symbol: kind.symbol, amount: list.reduce(0) { $0 + $1.amount })
        }
        let paid = bills.reduce(Decimal(0)) { $0 + $1.amount }
        if paid > 0 { slices.append(Slice(id: "bills", label: "Bills", symbol: "doc.text", amount: paid)) }
        return slices.sorted { ($0.amount, $1.id) > ($1.amount, $0.id) }
    }
    var spent: Decimal { spent(in: .now) }

    /// A month or a year.
    struct Period: Equatable {
        let date: Date
        let unit: Calendar.Component
        func contains(_ day: Date) -> Bool { Calendar.current.isDate(day, equalTo: date, toGranularity: unit) }
        var name: String { date.formatted(unit == .year ? .dateTime.year() : .dateTime.month(.wide).year()) }
    }
    /// What a slice of a breakdown is made of, latest first.
    func items(in slice: Slice.ID, during period: Period) -> (expenses: [Expense], bills: [Bill], total: Decimal) {
        let expenses = expenses.filter { $0.kind.rawValue == slice && period.contains($0.spentOn.date) }
            .sorted { ($0.spentOn.date, $0.createdAt) > ($1.spentOn.date, $1.createdAt) }
        let bills = slice != "bills" ? [] : bills.filter { $0.paidAt.map(period.contains) ?? false }.sorted { $0.paidAt! > $1.paidAt! }
        return (expenses, bills, expenses.reduce(0) { $0 + $1.amount } + bills.reduce(0) { $0 + $1.amount })
    }

    struct MonthTotal: Identifiable {
        /// Its first moment.
        let id: Date
        let slices: [Slice]
        let spent: Decimal
    }
    /// A year's spending, month by month.
    struct YearTotal {
        /// January first, without the months that haven't started.
        let months: [MonthTotal]
        let slices: [Slice]
        let spent: Decimal
        let biggest: Expense?
        /// Finished months from the first one with spending, so a year started in October isn't averaged over twelve.
        let finished: [MonthTotal]

        /// Nil until two months can be compared.
        var highest: MonthTotal? { months.filter { $0.spent > 0 }.count > 1 ? months.max { $0.spent < $1.spent } : nil }
        var lowest: MonthTotal? { finished.count > 1 ? finished.min { $0.spent < $1.spent } : nil }
        var average: Decimal? { finished.isEmpty ? nil : finished.reduce(0) { $0 + $1.spent } / Decimal(finished.count) }
    }
    func year(_ date: Date, now: Date = .now) -> YearTotal {
        let cal = Calendar.current, range = cal.dateInterval(of: .year, for: date)!
        func start(_ day: Date) -> Date { cal.dateInterval(of: .month, for: day)!.start }
        func inYear(_ day: Date) -> Bool { day >= range.start && day < range.end }
        let expenses = expenses.filter { inYear($0.spentOn.date) }, bills = bills.filter { $0.paidAt.map(inYear) ?? false }
        let spentIn = Dictionary(grouping: expenses) { start($0.spentOn.date) }, paidIn = Dictionary(grouping: bills) { start($0.paidAt!) }
        let months = (0..<12).map { cal.date(byAdding: .month, value: $0, to: range.start)! }
            // Something dated ahead still shows, so the cards always add up to the year.
            .filter { $0 <= now || spentIn[$0] != nil }
            .map { month in
                let slices = Self.slices(spentIn[month] ?? [], paidIn[month] ?? [])
                return MonthTotal(id: month, slices: slices, spent: slices.reduce(0) { $0 + $1.amount })
            }
        return YearTotal(months: months, slices: Self.slices(expenses, bills), spent: months.reduce(0) { $0 + $1.spent },
                         biggest: expenses.max { $0.amountCents < $1.amountCents },
                         finished: Array(months.drop { $0.spent == 0 }.filter { $0.id < start(now) }))
    }
    /// When the first money went out.
    var firstSpending: Date? { (expenses.map(\.spentOn.date) + bills.compactMap(\.paidAt)).min() }
    var unpaidBills: [Bill] { bills.filter { !$0.isPaid }.sorted { $0.dueOn.date < $1.dueOn.date } }

    /// The category last used for this shop, so typing its name again picks it.
    func usualCategory(for note: String) -> ExpenseCategory? {
        let key = note.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        return expenses.last { $0.note.compare(key, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }?.kind
    }

    // MARK: Shopping

    var toBuy: [ShoppingItem] { shopping.filter { !$0.isDone } }
    var inBasket: [ShoppingItem] { shopping.filter(\.isDone).sorted { $0.doneAt! > $1.doneAt! } }
    var openShopping: Int { toBuy.count }
    /// Everything ever bought, including what has been cleared.
    private var bought: [ShoppingItem] = []

    /// Adding something already in the basket puts it back on the list instead of duplicating it.
    /// False when there was nothing to add, or it's already there.
    @discardableResult func addToShopping(_ text: String) -> Bool {
        let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !name.isEmpty else { return false }
        if let same = shopping.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            guard same.isDone else { return false }
            toggle(same)
        } else {
            save(ShoppingItem(householdId: info.id, name: name))
        }
        return true
    }

    func clearBasket() {
        for item in inBasket { delete(item) }
        loadBought()
    }

    /// Things bought before that aren't on the list, most frequent first.
    func suggestions(for text: String, limit: Int = 8) -> [String] {
        let query = text.trimmingCharacters(in: .whitespaces), listed = Set(toBuy.map { $0.name.lowercased() })
        return Dictionary(grouping: bought) { $0.name.lowercased() }
            .filter { !listed.contains($0.key) && (query.isEmpty || $0.value[0].name.localizedStandardContains(query)) }
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .prefix(limit).map { $0.value.last!.name }
    }

    private func loadBought() {
        bought = store.rows(ShoppingItem.table).compactMap { try? RowCoder.decode(ShoppingItem.self, from: $0) }
            .filter(\.isDone).sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: Calendar and tasks

    struct DayPlan {
        var occurrences: [Occurrence] = []
        var chores: [Chore] = []
        var bills: [Bill] = []
        var isEmpty: Bool { occurrences.isEmpty && chores.isEmpty && bills.isEmpty }
        /// Worth a dot in the calendar.
        var isBusy: Bool { !occurrences.isEmpty || !chores.isEmpty || bills.contains { !$0.isPaid } }
    }

    /// What's on each day, keyed by the start of the day. Something lasting several days is on each of them.
    func plan(from first: Date, days: Int) -> [Date: DayPlan] {
        let cal = Calendar.current, start = cal.startOfDay(for: first)
        let range = DateInterval(start: start, end: cal.date(byAdding: .day, value: days, to: start)!)
        var out: [Date: DayPlan] = [:]
        for occurrence in events.flatMap({ $0.occurrences(in: range) }) {
            let end = max(occurrence.start, (occurrence.end ?? occurrence.start).addingTimeInterval(occurrence.event.allDay ? 0 : -1))
            var day = max(start, cal.startOfDay(for: occurrence.start))
            while day <= end, day < range.end {
                out[day, default: DayPlan()].occurrences.append(occurrence)
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
        }
        for chore in chores { if let due = chore.dueOn?.date, range.contains(due), due < range.end { out[cal.startOfDay(for: due), default: DayPlan()].chores.append(chore) } }
        for bill in bills where range.contains(bill.dueOn.date) && bill.dueOn.date < range.end { out[cal.startOfDay(for: bill.dueOn.date), default: DayPlan()].bills.append(bill) }
        for day in out.keys { out[day]!.occurrences.sort { ($0.event.allDay ? 0 : 1, $0.start, $0.id) < ($1.event.allDay ? 0 : 1, $1.start, $1.id) } }
        return out
    }
    func plan(on day: Date) -> DayPlan { plan(from: day, days: 1)[Calendar.current.startOfDay(for: day)] ?? DayPlan() }

    /// Takes one day out of a series, or ends the series before it.
    func remove(_ occurrence: Occurrence, andLater: Bool) {
        var e = occurrence.event
        if andLater {
            guard occurrence.start > e.startsAt else { return delete(e) }
            e.repeatUntil = Day(Calendar.current.date(byAdding: .day, value: -1, to: occurrence.start)!)
        } else {
            e.skips.append(Day(occurrence.start))
        }
        save(e)
    }

    // MARK: Documents and notes

    /// Keeps the file on this phone and queues it for upload.
    func add(_ document: Document, file: Data) throws {
        try store.addFile(document.id, file)
        save(document)
    }

    /// Also removes the file, here and on the server.
    func delete(_ document: Document) {
        store.removeFile(document.id)
        var gone = document
        gone.deletedAt = .now
        save(gone)
    }

    /// Whoever added a document decides who can open it; an admin does once that person has left.
    func canChooseAudience(of document: Document) -> Bool {
        document.addedBy == me?.id || (role == .admin && !members.contains { $0.id == document.addedBy })
    }

    func document(for bill: Bill) -> Document? { documents.first { $0.billId == bill.id } }

    /// Running out within a month, or just did.
    func expiring(at now: Date = .now) -> [Document] {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let range = cal.date(byAdding: .day, value: -7, to: today)!...cal.date(byAdding: .day, value: 31, to: today)!
        return documents.filter { $0.expiresOn.map { range.contains($0.date) } ?? false }.sorted { $0.expiresOn!.date < $1.expiresOn!.date }
    }

    // MARK: Changes

    /// Adds the record, or replaces the one with the same id.
    func save<R: Record>(_ record: R) {
        do { try store.edit(R.table, id: record.id, body: RowCoder.encode(record)) }
        catch { assertionFailure("Could not save \(R.table): \(error)"); return }
        self[keyPath: R.list].removeAll { $0.id == record.id }
        if record.deletedAt == nil {
            self[keyPath: R.list].append(record)
            self[keyPath: R.list].sort { $0.createdAt < $1.createdAt }
        }
        onChange()
        onUpdate()
    }

    @discardableResult func write(_ content: String, in note: Note?) -> Note {
        var new = note ?? Note(householdId: info.id, content: "")
        if note != nil, new.editedBy != me?.id { new.seenAt = new.editedAt }
        new.content = content
        new.editedAt = .now
        new.editedBy = me?.id
        save(new)
        return new
    }

    func delete<R: Record>(_ record: R) {
        var gone = record
        gone.deletedAt = .now
        save(gone)
    }

    /// Paying a repeating bill adds the next one; undoing that takes it away again.
    func toggle(_ bill: Bill) {
        var b = bill
        let next = bills.first { $0.id == bill.nextId }
        if b.isPaid {
            b.paidAt = nil; b.paidBy = nil
            if let next, !next.isPaid { delete(next) }
        } else {
            b.paidAt = .now; b.paidBy = me?.id
            if next == nil, let new = b.next { save(new) }
        }
        save(b)
    }
    func toggle(_ chore: Chore) {
        var c = chore
        let next = chores.first { $0.id == chore.id.following }
        if c.isDone {
            c.doneAt = nil
            if let next, !next.isDone { delete(next) }
        } else {
            c.doneAt = .now
            if next == nil, let new = c.next(doneAt: .now) { save(new) }
        }
        save(c)
    }
    func toggle(_ item: ShoppingItem) { var i = item; i.doneAt = i.isDone ? nil : .now; save(i) }

    // MARK: Loading

    func reload() {
        if let saved = store.household { info = saved }
        load(Member.self, keepDeleted: true)
        load(Expense.self); load(Bill.self); load(Event.self); load(Chore.self); load(ShoppingItem.self)
        load(Document.self); load(Note.self)
        store.pruneFiles(keeping: Set(documents.map(\.id)))
        loadBought()
        onUpdate()
    }

    private func load<R: Record>(_: R.Type, keepDeleted: Bool = false) {
        self[keyPath: R.list] = store.rows(R.table)
            .compactMap { try? RowCoder.decode(R.self, from: $0) }
            .filter { keepDeleted || $0.deletedAt == nil }
            .sorted { $0.createdAt < $1.createdAt }
    }
}

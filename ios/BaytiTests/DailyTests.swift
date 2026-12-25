import Foundation
import Testing
@testable import Bayti

struct DailyTests {
    let cal = Calendar.current
    let home: Household
    let me: Member, other: Member

    init() throws {
        let user = UUID(), h = UUID()
        home = Household(store: try LocalStore(path: ":memory:"),
                         info: HouseholdInfo(id: h, name: "Home", currency: "EUR", budgetCents: nil, rev: 0), userId: user)
        me = Member(householdId: h, userId: user, name: "Ana", color: 0, role: .admin)
        other = Member(householdId: h, name: "Ben", color: 1, role: .adult)
        home.save(me); home.save(other)
    }

    func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
    }
    func bill(_ due: Date, _ repeats: Repeat? = nil, day: Int? = nil) -> Bill {
        Bill(householdId: home.info.id, name: "EDF", amountCents: 9420, dueOn: Day(due), repeats: repeats?.rawValue, repeatDay: day)
    }

    // MARK: The year

    func spend(_ cents: Int, _ date: Date, _ category: String = "groceries") {
        home.save(Expense(householdId: home.info.id, amountCents: cents, category: category, note: "", spentOn: Day(date), paidBy: me.id))
    }

    @Test func aYearMonthByMonth() {
        spend(99_900, day(2025, 12, 31)); spend(100, day(2027, 1, 1))
        spend(10_000, day(2026, 3, 1)); spend(30_000, day(2026, 4, 30), "transport"); spend(500, day(2026, 6, 2))
        var paid = bill(day(2026, 4, 28)); paid.paidAt = day(2026, 5, 1, 0); paid.paidBy = me.id
        home.save(paid); home.save(bill(day(2026, 5, 20)))

        let year = home.year(day(2026, 7, 1), now: day(2026, 6, 15))
        #expect(year.months.map(\.spent) == [0, 0, 100, 300, Decimal(string: "94.2")!, 5], "a bill counts when it's paid")
        #expect(year.spent == Decimal(string: "499.2"))
        #expect(year.slices.map(\.id) == ["transport", "groceries", "bills"])
        #expect(year.months[4].slices.map(\.id) == ["bills"])
        #expect(year.biggest?.amount == 300)
        #expect(cal.component(.month, from: year.highest!.id) == 4)
        #expect(cal.component(.month, from: year.lowest!.id) == 5, "June isn't over")
        #expect(year.average == Decimal(string: "494.2")! / 3, "from March, the first month with spending")
        #expect(home.year(day(2025, 6, 1), now: day(2026, 6, 15)).months.count == 12)
        #expect(cal.component(.year, from: home.firstSpending!) == 2025)
    }

    @Test func aYearWithTooLittleToCompare() {
        let now = day(2026, 6, 15)
        #expect(home.firstSpending == nil && home.year(now, now: now).spent == 0)
        spend(1000, now)
        let year = home.year(now, now: now)
        #expect(year.highest == nil && year.lowest == nil && year.average == nil)
        spend(700, day(2026, 8, 1))
        #expect(home.year(now, now: now).months.last?.spent == 7, "dated ahead, but still in the total")
    }

    @Test func whatACategoryIsMadeOf() {
        spend(1000, day(2026, 3, 1)); spend(2000, day(2026, 3, 9)); spend(400, day(2026, 3, 9), "transport"); spend(300, day(2026, 5, 2))
        spend(50, day(2026, 3, 5), "from a newer version")
        var paid = bill(day(2026, 3, 1)); paid.paidAt = day(2026, 3, 2)
        home.save(paid); home.save(bill(day(2026, 3, 20)))
        let march = Household.Period(date: day(2026, 3, 20), unit: .month), year = Household.Period(date: day(2026, 1, 1), unit: .year)
        #expect(home.items(in: "groceries", during: march).expenses.map(\.amountCents) == [2000, 1000])
        #expect(home.items(in: "groceries", during: year).total == 33)
        #expect(home.items(in: "bills", during: march).bills.map(\.id) == [paid.id])
        for slice in home.breakdown(in: march.date) { #expect(home.items(in: slice.id, during: march).total == slice.amount) }
    }

    // MARK: Deleting

    @Test func deletingCanBeUndone() {
        spend(1000, day(2026, 3, 1))
        let target = Navigator.Editing.expense(home.expenses[0])
        #expect(!target.asksBeforeDeleting)
        target.delete(in: home)
        #expect(home.expenses.isEmpty && target.live(in: home) == nil)
        target.restore(in: home)
        #expect(home.expenses.map(\.amountCents) == [1000])
        home.reload()
        #expect(home.expenses.count == 1, "also after opening the app again")
    }

    @Test func whatEndsASeriesAsksFirst() {
        var b = bill(day(2026, 3, 1), .monthly)
        #expect(Navigator.Editing.bill(b).asksBeforeDeleting)
        b.paidAt = day(2026, 3, 1)
        #expect(!Navigator.Editing.bill(b).asksBeforeDeleting && !Navigator.Editing.bill(bill(day(2026, 3, 1))).asksBeforeDeleting)
        #expect(Navigator.Editing.document(Document(householdId: home.info.id, title: "Lease", category: "contract")).asksBeforeDeleting)
    }

    @Test func detailsFollowAnEditedEvent() {
        let event = Event(householdId: home.info.id, title: "Swim", startsAt: day(2026, 3, 2, 18), repeats: "weekly")
        let third = Occurrence(event: event, start: day(2026, 3, 16, 18))
        var moved = event; moved.startsAt = day(2026, 3, 3, 19, 30)
        #expect(third.following(moved).start == day(2026, 3, 17, 19, 30))
        #expect(Occurrence(event: event, start: day(2026, 4, 6, 18)).following(moved).start == day(2026, 4, 7, 19, 30), "past the clock change")
        moved.repeats = nil
        #expect(Occurrence(event: event, start: event.startsAt).following(moved).start == moved.startsAt)
    }

    // MARK: Bills

    @Test func endOfMonthBillsComeBackToTheirDay() {
        let feb = bill(day(2027, 1, 31), .monthly, day: 31).next!
        #expect(cal.isDate(feb.dueOn.date, inSameDayAs: day(2027, 2, 28)))
        #expect(cal.isDate(feb.next!.dueOn.date, inSameDayAs: day(2027, 3, 31)))
    }

    @Test func otherRepeats() {
        #expect(cal.isDate(bill(day(2026, 12, 28), .weekly).next!.dueOn.date, inSameDayAs: day(2027, 1, 4)))
        #expect(cal.isDate(bill(day(2026, 11, 30), .quarterly, day: 30).next!.dueOn.date, inSameDayAs: day(2027, 2, 28)))
        #expect(cal.isDate(bill(day(2028, 2, 29), .yearly, day: 29).next!.dueOn.date, inSameDayAs: day(2029, 2, 28)))
        #expect(bill(day(2026, 1, 1)).next == nil)
    }

    @Test func payingAndUndoing() {
        home.save(bill(day(2027, 1, 31), .monthly, day: 31))
        home.toggle(home.bills[0])
        #expect(home.bills.count == 2 && home.unpaidBills.count == 1)
        #expect(home.bills.first(where: \.isPaid)?.paidBy == me.id)
        home.toggle(home.bills.first(where: \.isPaid)!)
        #expect(home.bills.count == 1 && home.bills[0].paidBy == nil)
        home.toggle(home.bills[0])
        #expect(home.unpaidBills.count == 1, "paying again brings the next one back")
    }

    @Test func paidBillsCountInTheMonth() {
        home.save(Expense(householdId: home.info.id, amountCents: 2000, category: "groceries", note: "", spentOn: Day(.now), paidBy: other.id))
        home.save(Expense(householdId: home.info.id, amountCents: 500, category: "groceries", note: "", spentOn: Day(day(2020, 1, 5)), paidBy: me.id))
        home.save(bill(.now))
        #expect(home.spent == 20)
        home.toggle(home.bills[0])
        #expect(home.spent == Decimal(string: "114.2"))
        #expect(home.spent(by: me, in: .now) == Decimal(string: "94.2"))
        #expect(home.spent(in: day(2020, 1, 20)) == 5)
        #expect(home.breakdown(in: .now).map(\.id) == ["bills", "groceries"])
    }

    @Test func aKnownShopPicksItsCategory() {
        home.save(Expense(householdId: home.info.id, amountCents: 2000, category: "transport", note: "Café Vélo", spentOn: Day(.now), paidBy: me.id))
        #expect(home.usualCategory(for: " cafe velo ") == .transport)
        #expect(home.usualCategory(for: "Caf") == nil)
    }

    // MARK: Shopping

    @Test func shoppingDoesNotDuplicateAndRemembers() {
        home.addToShopping("Milk"); home.addToShopping(" milk "); home.addToShopping("  ")
        #expect(home.toBuy.count == 1)
        home.toggle(home.toBuy[0])
        #expect(home.toBuy.isEmpty && home.inBasket.count == 1)
        home.addToShopping("MILK")
        #expect(home.toBuy.map(\.name) == ["Milk"] && home.inBasket.isEmpty)
        home.toggle(home.toBuy[0]); home.clearBasket()
        #expect(home.shopping.isEmpty)
        #expect(home.suggestions(for: "mi") == ["Milk"])
        #expect(home.suggestions(for: "bread").isEmpty)
        home.addToShopping("Milk")
        #expect(home.suggestions(for: "").isEmpty, "already on the list")
    }

    // MARK: Reminders

    @Test func remindersCoverOnlyWhatMatters() {
        let h = home.info.id, now = day(2027, 3, 10, 10)
        home.save(bill(day(2027, 3, 12)))
        home.save(bill(day(2027, 3, 10))) // both mornings have passed
        home.save(Event(householdId: h, title: "Dentist", startsAt: day(2027, 3, 11, 15), memberId: me.id))
        home.save(Event(householdId: h, title: "Ben's thing", startsAt: day(2027, 3, 11, 15), memberId: other.id))
        home.save(Chore(householdId: h, title: "Bins", dueOn: Day(day(2027, 3, 11)), memberId: nil))
        home.save(Chore(householdId: h, title: "Plants", dueOn: Day(day(2027, 3, 11)), memberId: me.id))
        home.save(Chore(householdId: h, title: "Done", dueOn: Day(day(2027, 3, 11)), memberId: me.id, doneAt: now))
        let plan = Reminders.plan(for: home, settings: .init(), now: now)
        #expect(plan.map(\.date) == [day(2027, 3, 11, 9), day(2027, 3, 11, 9), day(2027, 3, 11, 14), day(2027, 3, 12, 9)])
        #expect(plan.contains { $0.title == "Dentist" } && !plan.contains { $0.title == "Ben's thing" })
        #expect(plan.first { $0.id.hasPrefix("chores") }?.body.contains("Done") == false)

        home.toggle(home.bills[0])
        #expect(!Reminders.plan(for: home, settings: .init(), now: now).contains { $0.id.hasPrefix("bill") }, "paid means quiet")
        #expect(Reminders.plan(for: home, settings: .init(bills: false, events: false, chores: false), now: now).isEmpty)
    }

    @Test func childrenHearNothingAboutBills() {
        var child = me; child.role = .child; home.save(child)
        home.save(bill(day(2027, 3, 12)))
        #expect(Reminders.plan(for: home, settings: .init(), now: day(2027, 3, 10)).isEmpty)
    }

    @Test func remindersStayUnderTheSystemLimit() {
        for i in 1...50 { home.save(bill(day(2027, 1, 1).addingTimeInterval(Double(i) * 86400))) }
        #expect(Reminders.plan(for: home, settings: .init(), now: day(2026, 12, 1)).count == 60)
    }
}

struct BarFoldingTests {
    private func run(_ path: [CGFloat], end: CGFloat = 1000) -> Bool {
        var folding = BarFolding(), folded = false
        for y in path { folded = folding.moved(to: y, end: end) ?? folded }
        return folded
    }

    @Test func foldsOnTheWayDownAndOpensOnTheWayUp() {
        #expect(run([0, 10, 25, 45, 60]))
        #expect(!run([0, 10, 25, 45, 60, 50, 35, 20]))
        #expect(!run([0, 100, 300, 280, 260]), "opens before reaching the top")
        #expect(!run([0, 100, 4]), "always open at the top")
    }

    @Test func smallMovementsAndShortPagesLeaveItAlone() {
        #expect(!run([0, 12, 20, 14, 22, 16]))
        #expect(run([0, 100, 200, 190, 195, 188]), "a wobble doesn't open it")
        #expect(!run([0, 30, 60, 90], end: 40))
        #expect(run([0, 400, 1000, 1060, 1000]), "bouncing off the bottom doesn't open it")
    }
}

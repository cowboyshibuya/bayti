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

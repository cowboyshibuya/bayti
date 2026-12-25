import Foundation
import Testing
@testable import Bayti

/// What widgets show, and what Siri and widgets change.
struct OutsideTests {
    let cal = Calendar.current
    let now: Date

    init() { now = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 10))! }

    func home(_ role: Role = .admin) throws -> Household {
        let user = UUID(), h = UUID()
        let home = Household(store: try LocalStore(path: ":memory:"),
                             info: HouseholdInfo(id: h, name: "Home", currency: "EUR", budgetCents: 100_000, rev: 0), userId: user)
        home.save(Member(householdId: h, userId: user, name: "Ana", color: 0, role: role))
        return home
    }
    func at(_ days: Int, _ hour: Int = 12) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: days, to: now)!)!
    }
    func titles(_ home: Household, _ date: Date) -> [String] { Snapshot(home, now: now).agenda(at: date).items.map(\.title) }

    @Test func todayMovesOnWithTheClock() throws {
        let home = try home(), id = home.info.id
        home.save(Event(householdId: id, title: "Lunch", startsAt: at(0, 12), endsAt: at(0, 13)))
        home.save(Event(householdId: id, title: "Breakfast", startsAt: at(0, 8), endsAt: at(0, 9)))
        home.save(Event(householdId: id, title: "Zoo", startsAt: at(2, 12), allDay: true))
        #expect(titles(home, now) == ["Lunch"])
        #expect(titles(home, at(0, 14)) == ["Zoo"])
        #expect(Snapshot(home, now: now).agenda(at: at(0, 14)).day == cal.startOfDay(for: at(2)))
        #expect(titles(home, at(3)).isEmpty)
        let moments = Snapshot(home, now: now).moments(from: now)
        #expect(moments.first == now && moments == moments.sorted())
        #expect(moments.contains(at(0, 13)) && moments.contains(cal.startOfDay(for: at(1))))
        #expect(!moments.contains(at(0, 9)))
    }

    @Test func lateTasksAndBillsStay() throws {
        let home = try home(), id = home.info.id
        home.save(Chore(householdId: id, title: "Bins", dueOn: Day(at(-3))))
        home.save(Chore(householdId: id, title: "Someday"))
        home.save(Chore(householdId: id, title: "Done", dueOn: Day(now), doneAt: now))
        home.save(Bill(householdId: id, name: "EDF", amountCents: 5000, dueOn: Day(at(1))))
        #expect(titles(home, now) == ["Bins"])
        #expect(titles(home, at(1)) == ["Bins", "EDF"])
    }

    @Test func childrenAreNotAskedToPayBills() throws {
        let home = try home(.child)
        home.save(Bill(householdId: home.info.id, name: "EDF", amountCents: 5000, dueOn: Day(now)))
        #expect(titles(home, now).isEmpty)
        #expect(throws: AppModel.Problem.self) { try home.addExpense(5, .home, note: "") }
    }

    @Test func aLongEventIsOnEachOfItsDays() throws {
        let home = try home()
        home.save(Event(householdId: home.info.id, title: "Trip", startsAt: at(0, 15), endsAt: at(2, 11)))
        let items = Snapshot(home, now: now).items
        #expect(items.count == 3 && Set(items.map(\.id)).count == 3)
        #expect(items.map { $0.start != nil } == [true, false, false])
        #expect(titles(home, at(0, 23)) == ["Trip"])
        #expect(titles(home, at(1)) == ["Trip"])
    }

    @Test func moneyStartsAgainEachMonth() throws {
        let home = try home()
        home.save(Expense(householdId: home.info.id, amountCents: 4250, category: "groceries", note: "", spentOn: Day(now), paidBy: home.me!.id))
        let snapshot = Snapshot(home, now: now)
        #expect(snapshot.money(at: now).spent == Decimal(string: "42.5"))
        #expect(snapshot.money(at: now).slices.map(\.id) == ["groceries"])
        #expect(snapshot.money(at: at(30)).spent == 0 && snapshot.money(at: at(30)).budget == 1000)
    }

    @Test func theFileIsOnlyWrittenWhenSomethingChanged() throws {
        let home = try home(), file = URL.temporaryDirectory.appending(path: "\(UUID()).json")
        home.addToShopping("Milk")
        #expect(Snapshot(home, now: now).save(to: file))
        #expect(!Snapshot(home, now: now).save(to: file))
        #expect(Snapshot.load(from: file) == Snapshot(home, now: now))
        home.addToShopping("Eggs")
        #expect(Snapshot(home, now: now).save(to: file))
        #expect(Snapshot.clear(file))
        #expect(Snapshot.load(from: file) == nil)
    }

    @Test func aLongListSaysHowLongItIs() throws {
        let home = try home()
        for i in 1...30 { home.addToShopping("Thing \(i)") }
        let snapshot = Snapshot(home, now: now)
        #expect(snapshot.shopping.count == Snapshot.shoppingLimit && snapshot.shoppingCount == 30)
    }

    @Test func tickingTwiceDoesNotBringItBack() throws {
        let home = try home()
        #expect(home.addToShopping("Milk"))
        #expect(!home.addToShopping("milk"))
        let milk = home.toBuy[0].id
        home.tick(milk); home.tick(milk)
        #expect(home.toBuy.isEmpty && home.inBasket.count == 1)
        #expect(home.addToShopping("Milk"))
        let chore = try home.addChore("  Bins ", due: now)
        #expect(chore.title == "Bins")
        home.tick(chore.id); home.tick(chore.id)
        #expect(home.chores[0].isDone)
    }

    @Test func viewersCannotTick() throws {
        let home = try home(.viewer)
        home.addToShopping("Milk")
        home.tick(home.toBuy[0].id)
        #expect(home.toBuy.count == 1)
        #expect(!Snapshot(home, now: now).canEdit)
        #expect(throws: AppModel.Problem.self) { try home.addChore("Bins", due: nil) }
    }

    @Test func anySpokenItemCanBeAdded() async throws {
        #expect(try await ProductQuery().entities(matching: "Oat milk").map(\.id) == ["Oat milk"])
    }

    @Test(arguments: [
        ("12", 1200), ("12,35", 1235), ("12.35", 1235), ("12,5", 1250), ("€ 12,35", 1235), ("12,35 €", 1235), ("0,99", 99),
        ("1.234,50", 123_450), ("1,234.50", 123_450), ("1 234,50 €", 123_450), ("1234,5", 123_450), ("1,234", 123_400),
        ("12 euros 35", 1235), ("12 euros and 5 cents", 1205), ("12 euros et 35 centimes", 1235), ("12€35", 1235), ("50 cents", 50), ("about 20 euros", 2000),
    ]) func amountsAsPeopleSayThem(_ text: String, _ cents: Int) {
        #expect(Decimal(spoken: text)?.cents == cents)
    }
    @Test(arguments: ["", "a lot", "-5", "3 coffees for 12 euros", "12,3456", "1.2.3", "12:30", "12,35 cents", "1 2 3"])
    func unclearAmountsAreAskedAgain(_ text: String) {
        #expect(Decimal(spoken: text) == nil)
    }

    @Test func spokenExpensesAreExact() throws {
        let home = try home()
        #expect(try home.addExpense(Decimal(spoken: "12,35")!, .eatingOut, note: " Pizza ").amountCents == 1235)
        #expect(home.expenses[0].note == "Pizza")
    }

    @Test func onlyKnownLinksOpen() {
        let navigator = Navigator()
        navigator.open(URL(string: "bayti://money")!)
        #expect(navigator.tab == .money)
        navigator.open(URL(string: "https://home")!); navigator.open(URL(string: "bayti://nowhere")!)
        #expect(navigator.tab == .money)
    }
}

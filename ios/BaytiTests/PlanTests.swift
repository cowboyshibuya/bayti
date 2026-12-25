import Foundation
import Testing
@testable import Bayti

struct PlanTests {
    let cal = Calendar.current
    let home: Household

    init() throws {
        let user = UUID(), h = UUID()
        home = Household(store: try LocalStore(path: ":memory:"),
                         info: HouseholdInfo(id: h, name: "Home", currency: "EUR", budgetCents: nil, rev: 0), userId: user)
        home.save(Member(householdId: h, userId: user, name: "Ana", color: 0, role: .admin))
    }
    func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))! }
    func event(_ start: Date, _ repeats: Repeat? = nil, end: Date? = nil, allDay: Bool = false) -> Event {
        Event(householdId: home.info.id, title: "Swim", startsAt: start, endsAt: end, allDay: allDay, repeats: repeats?.rawValue)
    }
    func days(_ e: Event, _ from: Date, _ to: Date) -> [String] {
        e.occurrences(in: DateInterval(start: from, end: to)).map { $0.start.formatted(.iso8601.year().month().day()) }
    }

    @Test func seriesFallOnTheRightDays() {
        #expect(days(event(day(2026, 9, 3, 18), .biweekly), day(2027, 1, 1, 0), day(2027, 2, 1, 0)) == ["2027-01-07", "2027-01-21"])
        #expect(days(event(day(2026, 1, 31), .monthly), day(2027, 2, 1, 0), day(2027, 4, 1, 0)) == ["2027-02-28", "2027-03-31"])
        #expect(days(event(day(1984, 2, 29), .yearly), day(2027, 1, 1, 0), day(2028, 12, 31, 0)) == ["2027-02-28", "2028-02-29"])
        #expect(days(event(day(2026, 1, 1), .daily), day(2026, 12, 30, 0), day(2027, 1, 2, 0)).count == 3)
        #expect(days(event(day(2027, 3, 1), .weekly), day(2027, 1, 1, 0), day(2027, 2, 1, 0)).isEmpty, "nothing before it starts")
    }

    @Test func seriesKeepTheirTimeWhenTheClocksChange() {
        let all = event(day(2027, 1, 4, 18), .weekly).occurrences(in: DateInterval(start: day(2027, 1, 1), end: day(2027, 12, 1)))
        #expect(Set(all.map { cal.component(.hour, from: $0.start) }) == [18])
    }

    @Test func removingFromASeries() {
        home.save(event(day(2027, 1, 4), .weekly))
        func shown() -> [String] { days(home.events[0], day(2027, 1, 1, 0), day(2027, 2, 1, 0)) }
        func occurrence(_ i: Int) -> Occurrence { home.events[0].occurrences(in: DateInterval(start: day(2027, 1, 1, 0), end: day(2027, 2, 1, 0)))[i] }
        #expect(shown().count == 4)
        home.remove(occurrence(1), andLater: false)
        #expect(shown() == ["2027-01-04", "2027-01-18", "2027-01-25"])
        home.remove(occurrence(2), andLater: true)
        #expect(shown() == ["2027-01-04", "2027-01-18"])
        home.remove(occurrence(0), andLater: true)
        #expect(home.events.isEmpty)
    }

    @Test func longEventsShowOnEveryDay() {
        home.save(event(day(2027, 7, 30), end: day(2027, 8, 2), allDay: true))
        home.save(event(day(2027, 8, 1, 20), end: day(2027, 8, 2, 0)))
        let plan = home.plan(from: day(2027, 7, 1), days: 60)
        #expect(plan.keys.sorted() == [day(2027, 7, 30, 0), day(2027, 7, 31, 0), day(2027, 8, 1, 0), day(2027, 8, 2, 0)])
        #expect(plan[day(2027, 8, 2, 0)]!.occurrences.count == 1, "ending at midnight isn't the next day")
        #expect(home.plan(on: day(2027, 8, 1)).occurrences.map(\.event.allDay) == [true, false])
    }

    @Test func aLateRepeatingTaskSkipsWhatWasMissed() {
        func next(_ due: Date, _ r: Repeat, done: Date) -> String? {
            Chore(householdId: home.info.id, title: "Bins", dueOn: Day(due), repeats: r.rawValue).next(doneAt: done)?.dueOn?.date.formatted(.iso8601.year().month().day())
        }
        #expect(next(day(2027, 1, 4), .weekly, done: day(2027, 1, 4)) == "2027-01-11")
        #expect(next(day(2027, 1, 4), .weekly, done: day(2027, 1, 3)) == "2027-01-11", "done early")
        #expect(next(day(2027, 1, 4), .weekly, done: day(2027, 1, 27)) == "2027-02-01", "three weeks late")
        #expect(next(day(2027, 1, 1), .daily, done: day(2027, 6, 1)) == "2027-06-02")
    }

    @Test func tickingAndUntickingATask() {
        home.save(Chore(householdId: home.info.id, title: "Bins", dueOn: Day(.now), repeats: "weekly"))
        home.save(Chore(householdId: home.info.id, title: "Shelf"))
        home.toggle(home.chores[0]); home.toggle(home.chores.first { $0.title == "Shelf" }!)
        #expect(home.chores.count == 3 && home.chores.filter { !$0.isDone }.count == 1)
        home.toggle(home.chores.first { $0.title == "Bins" && $0.isDone }!)
        #expect(home.chores.count == 2)
    }

    @Test func remindersForSeriesWholeDaysAndDocuments() {
        let now = day(2027, 3, 10, 10)
        home.save(event(day(2027, 3, 1, 18), .weekly))
        home.save(event(day(1990, 3, 12), .yearly, allDay: true))
        home.save(Document(householdId: home.info.id, title: "Passport", category: "identity", expiresOn: Day(day(2027, 5, 1))))
        let plan = Reminders.plan(for: home, settings: .init(), now: now)
        #expect(plan.first?.date == day(2027, 3, 12, 9), "a birthday is announced in the morning")
        #expect(plan.contains { $0.date == day(2027, 3, 15, 17) } && plan.contains { $0.date == day(2027, 3, 22, 17) })
        #expect(plan.contains { $0.title == "Passport" && $0.date == day(2027, 4, 1, 9) })
    }

    @Test func oldReminderSettingsKeepTheirChoices() throws {
        let old = try JSONDecoder().decode(Reminders.Settings.self, from: Data(#"{"bills":false,"events":true,"chores":true,"morning":480}"#.utf8))
        #expect(!old.bills && old.morning == 480 && old.documents)
    }
}

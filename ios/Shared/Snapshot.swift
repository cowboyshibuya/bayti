import Foundation

/// What the widgets show: the next two weeks, the shopping list and this month's money.
/// The app writes it to the folder it shares with them each time something changes.
nonisolated struct Snapshot: Codable, Equatable, Sendable {
    static let days = 14
    /// Plenty for the largest widget.
    static let shoppingLimit = 20

    nonisolated enum Kind: String, Codable, Sendable { case event, chore, bill, shopping }

    struct Item: Codable, Equatable, Identifiable, Sendable {
        var kind: Kind
        /// The record's own id.
        var record: UUID
        var title: String
        /// The start of the day it belongs to.
        var day: Date
        /// Set when it happens at a certain time that day.
        var start: Date?
        var end: Date?
        var id: String { "\(record)-\(Int(day.timeIntervalSince1970))" }

        /// An event leaves the list once it's over, or half an hour in when nobody said how long it lasts.
        var over: Date? { start.map { max(end ?? $0, $0.addingTimeInterval(30 * 60)) } }
    }

    struct Money: Codable, Equatable, Sendable {
        struct Slice: Codable, Equatable, Identifiable, Sendable {
            /// An expense category, or "bills".
            var id: String
            var amount: Decimal
        }
        var month: Date
        var spent: Decimal
        var budget: Decimal?
        var currency: String
        var slices: [Slice]
    }

    var canEdit: Bool
    /// From the first day on; anything later isn't known here.
    var from: Date
    var items: [Item]
    var shopping: [Item]
    var shoppingCount: Int
    var money: Money

    var until: Date { Calendar.current.date(byAdding: .day, value: Self.days, to: from)! }

    // MARK: Reading

    struct Agenda: Equatable {
        /// Today, or the next day with something on it.
        var day: Date
        var items: [Item]
    }

    func agenda(at now: Date) -> Agenda {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let open = items.filter { item in
            switch item.kind {
            // Late tasks and bills stay until they're done.
            case .chore, .bill, .shopping: true
            case .event: item.day >= today && (item.over.map { $0 > now } ?? true)
            }
        }
        let due = open.filter { $0.day <= today }
        if !due.isEmpty { return Agenda(day: today, items: due.sorted(by: Self.inOrder)) }
        guard let next = open.map(\.day).min() else { return Agenda(day: today, items: []) }
        return Agenda(day: next, items: open.filter { $0.day == next }.sorted(by: Self.inOrder))
    }

    /// Timed events by the clock, then the rest of the day, oldest first.
    private static func inOrder(_ a: Item, _ b: Item) -> Bool {
        (a.start ?? .distantFuture, rank(a), a.day, a.title) < (b.start ?? .distantFuture, rank(b), b.day, b.title)
    }
    private static func rank(_ item: Item) -> Int {
        switch item.kind { case .event: 0; case .chore: 1; case .bill: 2; case .shopping: 3 }
    }

    /// Each moment the agenda looks different.
    func moments(from now: Date) -> [Date] {
        let cal = Calendar.current
        let midnights = (1...Self.days).compactMap { cal.date(byAdding: .day, value: $0, to: from) }
        return [now] + Set(midnights + items.compactMap(\.over)).filter { $0 > now }.sorted().prefix(60)
    }

    /// A new month starts from nothing, even if the app hasn't been opened since.
    func money(at now: Date) -> Money {
        guard !Calendar.current.isDate(money.month, equalTo: now, toGranularity: .month) else { return money }
        return Money(month: now, spent: 0, budget: money.budget, currency: money.currency, slices: [])
    }

    // MARK: Sharing

    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.cowboyshibuya.bayti")?.appending(path: "widgets.json")
    }
    static func load(from file: URL? = file) -> Snapshot? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }
    /// True if the widgets have something new to show.
    func save(to file: URL? = file) -> Bool {
        guard let file, self != Self.load(from: file), let data = try? JSONEncoder().encode(self) else { return false }
        // Readable on the Lock Screen, but not before the phone's first unlock.
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    static func clear(_ file: URL? = file) -> Bool {
        file.map { (try? FileManager.default.removeItem(at: $0)) != nil } ?? false
    }
}

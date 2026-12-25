import CryptoKit
import SwiftUI

/// A calendar day with no time or time zone, stored as "2026-12-24".
/// A bill due on the 24th stays due on the 24th wherever the phone is.
nonisolated struct Day: Codable, Hashable, Sendable {
    let date: Date
    init(_ date: Date) { self.date = date }

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        let parts = try c.decode(String.self).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let d = Self.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a day") }
        date = d
    }
    func encode(to encoder: any Encoder) throws {
        let p = Self.calendar.dateComponents([.year, .month, .day], from: date)
        var c = encoder.singleValueContainer()
        try c.encode(String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!))
    }
}

/// One synced row. The property names match the database columns, in camel case.
protocol Record: Codable, Identifiable, Sendable {
    nonisolated static var table: String { get }
    /// Columns that must be sent as null when empty, so clearing a value reaches the server.
    nonisolated static var nullable: [String] { get }
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Self]> { get }
    var id: UUID { get }
    var createdAt: Date { get }
    var deletedAt: Date? { get set }
}

nonisolated enum RowCoder {
    static func encode<R: Record>(_ r: R) throws -> Data {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)))
        }
        var row = try JSONSerialization.jsonObject(with: e.encode(r)) as? [String: Any] ?? [:]
        for key in R.nullable + ["deleted_at"] where row[key] == nil { row[key] = NSNull() }
        return try JSONSerialization.data(withJSONObject: row)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                ?? (try? Date(s, strategy: .iso8601)) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a timestamp: \(s)")
        }
        return try d.decode(type, from: data)
    }
}

nonisolated enum Role: String, Codable, CaseIterable, Identifiable, Sendable {
    case admin, adult, child, viewer
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .admin: "Admin"
        case .adult: "Adult"
        case .child: "Child"
        case .viewer: "Can view"
        }
    }
    var explanation: LocalizedStringResource {
        switch self {
        case .admin: "Can do everything, including inviting people"
        case .adult: "Can add and edit everything"
        case .child: "Can edit tasks, events and shopping, and see money"
        case .viewer: "Can look at things but not change them"
        }
    }
    var canEdit: Bool { self != .viewer }
    var canEditMoney: Bool { self == .admin || self == .adult }
}

nonisolated struct HouseholdInfo: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var currency: String
    var budgetCents: Int?
    var rev: Int
}

nonisolated struct Member: Record, Hashable {
    static let table = "members"
    static let nullable = ["user_id"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Member]> { \.allMembers }
    var id = UUID()
    var householdId: UUID
    var userId: UUID?
    var name: String
    var color: Int
    var role: Role
    var createdAt = Date.now
    var deletedAt: Date?

    var tint: Color {
        let palette: [UInt32] = [0x6A55A8, 0x3B729B, 0xB4501E, 0x4C7A36, 0xA8456B, 0x7A6420]
        return Color(uiColor: UIColor(hex: palette[abs(color) % palette.count]))
    }
}

nonisolated struct Expense: Record {
    static let table = "expenses"
    static let nullable: [String] = []
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Expense]> { \.expenses }
    var id = UUID()
    var householdId: UUID
    var amountCents: Int
    /// Kept as text so a category from a newer app version survives an edit here.
    var category: String
    var note: String
    var spentOn: Day
    var paidBy: UUID
    var createdAt = Date.now
    var deletedAt: Date?

    var amount: Decimal { Decimal(amountCents) / 100 }
    var kind: ExpenseCategory { ExpenseCategory(rawValue: category) ?? .other }
}

nonisolated enum Repeat: String, CaseIterable, Identifiable, Sendable {
    case daily, weekly, biweekly, monthly, quarterly, yearly
    static let forBills: [Repeat] = [.weekly, .monthly, .quarterly, .yearly]
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .daily: "Every day"
        case .weekly: "Every week"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Every month"
        case .quarterly: "Every 3 months"
        case .yearly: "Every year"
        }
    }
    private var days: Int? { switch self { case .daily: 1; case .weekly: 7; case .biweekly: 14; default: nil } }
    private var months: Int { switch self { case .quarterly: 3; case .yearly: 12; default: 1 } }
    /// The longest one step can be, for skipping ahead without overshooting.
    private var longestStep: Int { days ?? (months * 31) }

    /// `steps` repeats after `start`, at the same time of day. Months that are too short use their
    /// last day; `day` is the day of the month it's meant to fall on.
    func date(from start: Date, steps: Int, day: Int? = nil) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        if let days { return cal.date(byAdding: .day, value: days * steps, to: start)! }
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: start)
        let wanted = day ?? parts.day!
        parts.day = 1
        parts.month! += months * steps
        let month = cal.date(from: parts)!
        let last = cal.range(of: .day, in: .month, for: month)!.count
        return cal.date(byAdding: .day, value: min(wanted, last) - 1, to: month)!
    }

    /// A number of steps that is certain not to go past `date`.
    func safeSteps(from start: Date, to date: Date) -> Int {
        max(0, Int(date.timeIntervalSince(start) / 86400) / longestStep - 1)
    }
}

nonisolated extension UUID {
    /// The id of what follows a repeating item. The same on every phone, so ticking one item twice
    /// can't create two next ones.
    var following: UUID {
        var b = Array(SHA256.hash(data: Data("next:\(uuidString.lowercased())".utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

nonisolated struct Bill: Record {
    static let table = "bills"
    static let nullable = ["paid_at", "paid_by", "repeats", "repeat_day"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Bill]> { \.bills }
    var id = UUID()
    var householdId: UUID
    var name: String
    var amountCents: Int
    var dueOn: Day
    var paidAt: Date?
    var paidBy: UUID?
    var repeats: String?
    var repeatDay: Int?
    var createdAt = Date.now
    var deletedAt: Date?

    var amount: Decimal { Decimal(amountCents) / 100 }
    var isPaid: Bool { paidAt != nil }
    var repeating: Repeat? { repeats.flatMap(Repeat.init) }

    var nextId: UUID { id.following }

    /// The following bill, unpaid. Nil when this one doesn't repeat.
    var next: Bill? {
        guard let repeating else { return nil }
        return Bill(id: nextId, householdId: householdId, name: name, amountCents: amountCents,
                    dueOn: Day(repeating.date(from: dueOn.date, steps: 1, day: repeatDay)), repeats: repeats, repeatDay: repeatDay)
    }
}

nonisolated struct Event: Record {
    static let table = "events"
    static let nullable = ["member_id", "ends_at", "repeats", "repeat_until"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Event]> { \.events }
    var id = UUID()
    var householdId: UUID
    var title: String
    /// Noon when it lasts all day.
    var startsAt: Date
    var place = ""
    var memberId: UUID?
    var endsAt: Date?
    var allDay = false
    var repeats: String?
    var repeatUntil: Day?
    /// Days taken out of a series.
    var skips: [Day] = []
    var note = ""
    var createdAt = Date.now
    var deletedAt: Date?
    var repeating: Repeat? { repeats.flatMap(Repeat.init) }

    /// Each time it happens within the interval, including one that started earlier and is still going.
    func occurrences(in range: DateInterval) -> [Occurrence] {
        let length = endsAt.map { max(0, $0.timeIntervalSince(startsAt)) } ?? 0
        func overlaps(_ start: Date) -> Bool {
            start < range.end && (start >= range.start || start.addingTimeInterval(length) > range.start)
        }
        guard let repeating else { return overlaps(startsAt) ? [Occurrence(event: self, start: startsAt)] : [] }
        let cal = Calendar.current
        let last = repeatUntil.map { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0.date))! } ?? .distantFuture
        var out: [Occurrence] = [], step = repeating.safeSteps(from: startsAt, to: range.start.addingTimeInterval(-length))
        while true {
            let start = repeating.date(from: startsAt, steps: step)
            guard start < range.end, start < last else { return out }
            if overlaps(start), !skips.contains(where: { cal.isDate($0.date, inSameDayAs: start) }) {
                out.append(Occurrence(event: self, start: start))
            }
            step += 1
        }
    }
}

/// One time an event happens.
nonisolated struct Occurrence: Identifiable, Sendable {
    let event: Event
    let start: Date
    var id: String { "\(event.id)-\(Int(start.timeIntervalSince1970))" }
    var end: Date? { event.endsAt.map { start.addingTimeInterval($0.timeIntervalSince(event.startsAt)) } }

    /// The same turn once the event was changed: moving a series moves each of its turns.
    func following(_ changed: Event) -> Occurrence {
        let start = start.addingTimeInterval(changed.startsAt.timeIntervalSince(event.startsAt))
        // Found rather than computed when it repeats, as a clock change can fall in between.
        let near = changed.repeating == nil ? [] : changed.occurrences(in: DateInterval(start: start.addingTimeInterval(-43_200), duration: 86_400))
        return near.min { abs($0.start.timeIntervalSince(start)) < abs($1.start.timeIntervalSince(start)) } ?? Occurrence(event: changed, start: start)
    }
}

nonisolated struct Chore: Record {
    static let table = "chores"
    static let nullable = ["member_id", "done_at", "due_on", "repeats", "repeat_day"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Chore]> { \.chores }
    var id = UUID()
    var householdId: UUID
    var title: String
    var dueOn: Day?
    var memberId: UUID?
    var doneAt: Date?
    var repeats: String?
    var repeatDay: Int?
    var note = ""
    var createdAt = Date.now
    var deletedAt: Date?
    var isDone: Bool { doneAt != nil }
    var repeating: Repeat? { repeats.flatMap(Repeat.init) }

    func isDue(on day: Date) -> Bool { dueOn.map { Calendar.current.isDate($0.date, inSameDayAs: day) } ?? false }
    func isLate(at now: Date = .now) -> Bool { !isDone && (dueOn.map { $0.date < Calendar.current.startOfDay(for: now) } ?? false) }

    /// The next one to do. Turns missed while this one was late are skipped rather than piling up.
    func next(doneAt now: Date) -> Chore? {
        guard let repeating, let due = dueOn?.date else { return nil }
        let today = Calendar.current.startOfDay(for: now)
        var step = max(1, repeating.safeSteps(from: due, to: today)), date = repeating.date(from: due, steps: step, day: repeatDay)
        while Calendar.current.startOfDay(for: date) <= today {
            step += 1
            date = repeating.date(from: due, steps: step, day: repeatDay)
        }
        return Chore(id: id.following, householdId: householdId, title: title, dueOn: Day(date), memberId: memberId,
                     repeats: repeats, repeatDay: repeatDay, note: note)
    }
}

nonisolated enum DocumentCategory: String, CaseIterable, Identifiable, Sendable {
    case invoice, contract, insurance, identity, health, school, vehicle, tax, other
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .invoice: "Invoices"
        case .contract: "Contracts"
        case .insurance: "Insurance"
        case .identity: "Identity"
        case .health: "Health"
        case .school: "School"
        case .vehicle: "Vehicle"
        case .tax: "Taxes"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .invoice: "doc.text"
        case .contract: "signature"
        case .insurance: "umbrella"
        case .identity: "person.text.rectangle"
        case .health: "cross.case"
        case .school: "graduationcap"
        case .vehicle: "car"
        case .tax: "building.columns"
        case .other: "folder"
        }
    }
}

/// Who may open a document. The database enforces it; whoever added the document can always open it.
nonisolated enum Audience: String, Sendable { case everyone, adults, chosen }

/// A PDF kept for the household. The row syncs like any other; the file travels separately.
nonisolated struct Document: Record {
    static let table = "documents"
    static let nullable = ["expires_on", "bill_id", "added_by"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Document]> { \.documents }
    var id = UUID()
    var householdId: UUID
    var title: String
    var category: String
    /// The text read in it, for searching.
    var content = ""
    var pages = 1
    var expiresOn: Day?
    var billId: UUID?
    var addedBy: UUID?
    var audience = Audience.adults.rawValue
    /// The members who may open it, for `chosen`.
    var viewers: [UUID] = []
    var createdAt = Date.now
    var deletedAt: Date?
    var kind: DocumentCategory { DocumentCategory(rawValue: category) ?? .other }
    var path: String { "\(householdId.uuidString.lowercased())/\(id.uuidString.lowercased()).pdf" }

    func matches(_ query: String) -> Bool {
        query.split(separator: " ").allSatisfy { title.localizedStandardContains($0) || content.localizedStandardContains($0) }
    }
}

nonisolated struct Note: Record {
    static let table = "notes"
    static let nullable = ["edited_by", "seen_at"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [Note]> { \.notes }
    var id = UUID()
    var householdId: UUID
    var content: String
    var pinned = false
    var editedAt = Date.now
    var editedBy: UUID?
    /// When the last version by someone else, that this text builds on, was written. The server keeps both texts if it has a newer one.
    var seenAt: Date?
    var createdAt = Date.now
    var deletedAt: Date?

    /// The first line with something on it is the title, the rest a preview.
    private var lines: [String] {
        content.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var title: String { lines.first ?? "" }
    var preview: String { lines.dropFirst().prefix(3).joined(separator: " ") }
}

nonisolated struct ShoppingItem: Record {
    static let table = "shopping_items"
    static let nullable = ["done_at"]
    @MainActor static var list: ReferenceWritableKeyPath<Household, [ShoppingItem]> { \.shopping }
    var id = UUID()
    var householdId: UUID
    var name: String
    var doneAt: Date?
    var createdAt = Date.now
    var deletedAt: Date?
    var isDone: Bool { doneAt != nil }
}

nonisolated extension Decimal {
    /// Whole cents, rounded the way people expect.
    var cents: Int {
        var source = self * 100, rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}

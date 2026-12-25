import Foundation
import Testing
@testable import Bayti

struct RecordTests {
    @Test func clearingAValueIsSentAsNull() throws {
        let bill = Bill(householdId: UUID(), name: "EDF", amountCents: 9420, dueOn: Day(.now), paidAt: nil)
        let row = try JSONSerialization.jsonObject(with: RowCoder.encode(bill)) as! [String: Any]
        #expect(row["paid_at"] is NSNull)
        #expect(row["deleted_at"] is NSNull)
        #expect(row["amount_cents"] as? Int == 9420)
    }

    @Test func daysKeepTheirDate() throws {
        let day = try JSONDecoder().decode([Day].self, from: Data(#"["2026-03-29"]"#.utf8))[0]
        #expect(Calendar.current.dateComponents([.year, .month, .day], from: day.date) == DateComponents(year: 2026, month: 3, day: 29))
        #expect(String(decoding: try JSONEncoder().encode([day]), as: UTF8.self) == #"["2026-03-29"]"#)
    }

    @Test(arguments: ["2026-12-24T17:00:00+00:00", "2026-12-24T17:00:00.5+00:00", "2026-12-24T17:00:00.123456+00:00", "2026-12-24T17:00:00.123Z"])
    func readsServerTimestamps(_ text: String) throws {
        let date = try RowCoder.decode([Date].self, from: Data("[\"\(text)\"]".utf8))[0]
        #expect(abs(date.timeIntervalSince1970 - 1798131600) < 1)
    }

    @Test func centsRoundLikeMoney() {
        #expect(Decimal(string: "23.5")!.cents == 2350)
        #expect(Decimal(string: "0.29")!.cents == 29)
        #expect(Decimal(string: "19.999")!.cents == 2000)
    }

    @Test func anEditMadeWhileSendingStaysPending() throws {
        let store = try LocalStore(path: ":memory:"), id = UUID()
        try store.edit("bills", id: id, body: Data("1".utf8))
        let sent = try store.pending("bills")[0]
        try store.edit("bills", id: id, body: Data("2".utf8))
        try store.confirm("bills", sent)
        #expect(store.pendingCount == 1)
        try store.apply("bills", [(id.uuidString, Data("server".utf8))])
        #expect(store.rows("bills") == [Data("2".utf8)], "the server must not overwrite an unsent edit")
        try store.confirm("bills", store.pending("bills")[0])
        try store.apply("bills", [(id.uuidString, Data("server".utf8))])
        #expect(store.rows("bills") == [Data("server".utf8)])
    }
}

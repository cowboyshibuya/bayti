import Foundation
import Testing
@testable import Bayti

struct AmountEntryTests {
    private let dot = AmountEntry.separator
    private func typing(_ keys: [String], in start: AmountEntry = .init()) -> AmountEntry {
        var entry = start
        keys.forEach { entry.press($0) }
        return entry
    }

    @Test func typesEurosAndCents() {
        #expect(typing(["1", "2", dot, "3", "5"]).amount == Decimal(string: "12.35"))
        #expect(typing([dot, "5"]).typed == "0\(dot)5")
        #expect(typing(["0", "7"]).typed == "7")
    }
    @Test func refusesAThirdDecimalAndASecondSeparator() {
        #expect(typing(["1", dot, "2", "3", "4", dot]).typed == "1\(dot)23")
    }
    @Test func typingOverASavedAmountStartsAgainButDeletingEditsIt() {
        let saved = AmountEntry(cents: 9405)
        #expect(saved.typed == "94\(dot)05")
        #expect(typing(["7"], in: saved).amount == 7)
        #expect(typing(["⌫", "9"], in: saved).amount == Decimal(string: "94.09"))
    }
    @Test func emptyIsZero() { #expect(typing(["4", "⌫", "⌫"]).amount == 0) }
}

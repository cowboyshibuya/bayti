import SwiftUI
import Testing
import UIKit
@testable import Bayti

struct ShoppingEntryTests {
    /// Types many items without a pause, as fast as the field accepts them.
    @Test func fastTypingLosesNothing() async throws {
        let user = UUID()
        let home = Household(store: try LocalStore(path: ":memory:"),
                             info: HouseholdInfo(id: UUID(), name: "Home", currency: "EUR", budgetCents: nil, rev: 0), userId: user)
        home.save(Member(householdId: home.info.id, userId: user, name: "Ana", color: 0, role: .admin))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ShoppingEntry().environment(home))
        window.isHidden = false
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))

        func find(_ v: UIView) -> UITextField? { v as? UITextField ?? v.subviews.lazy.compactMap(find).first }
        let field = try #require(find(window))
        window.makeKey()
        field.becomeFirstResponder()
        let words = (1...30).map { "Item\($0)" }
        for (i, word) in words.enumerated() {
            for letter in word {
                field.insertText(String(letter))
                // Let the screen refresh in the middle of words too.
                if i % 3 == 0 { await Task.yield() }
                if i % 5 == 0 { try await Task.sleep(for: .milliseconds(5)) }
            }
            _ = field.delegate?.textFieldShouldReturn?(field)
        }
        #expect(home.toBuy.map(\.name) == words)
        #expect(field.isFirstResponder)
        #expect(field.text == "")
        window.isHidden = true
    }
}

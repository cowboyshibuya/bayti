import AppIntents
import SwiftUI

// What Siri, Shortcuts and Spotlight can do. Everything works on the phone's own copy, so it works offline too.

struct AddShoppingIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to the shopping list"
    static let description = IntentDescription("Adds something to buy to your home's shopping list.")
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    @Parameter(title: "Item", requestValueDialog: "What do you need?") var item: String
    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$item) to the shopping list") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw $item.needsValueError("What do you need?") }
        return .result(dialog: try await addToShopping(item))
    }
}

/// Siri only recognises names inside a sentence if it was given them beforehand. Things bought before are, so
/// "Add milk to Bayti" works in one go once milk has been on the list.
struct BuyAgainIntent: AppIntent {
    static let title: LocalizedStringResource = "Buy again"
    static let description = IntentDescription("Puts something your home has bought before back on the shopping list.")
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    @Parameter(title: "Item", requestValueDialog: "What do you need?") var item: Product
    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$item) to the shopping list") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await addToShopping(item.id))
    }
}

/// Something bought before.
nonisolated struct Product: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shopping item"
    static let defaultQuery = ProductQuery()
    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

nonisolated struct ProductQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [Product] { identifiers.map(Product.init) }
    /// Whatever was said is what gets added.
    func entities(matching string: String) async throws -> [Product] { [Product(id: string)] }
    @MainActor func suggestedEntities() async throws -> [Product] {
        AppModel.shared.savedHome()?.suggestions(for: "", limit: 40).map(Product.init) ?? []
    }
}

@MainActor private func addToShopping(_ name: String) async throws -> IntentDialog {
    let home = try openHome()
    guard home.role.canEdit else { throw AppModel.Problem.notAllowed }
    guard home.addToShopping(name) else { return "\(name) is already on the list." }
    await AppModel.shared.finishChange()
    return "Added \(name) to the shopping list."
}

struct ShoppingListIntent: AppIntent {
    static let title: LocalizedStringResource = "Read the shopping list"
    static let description = IntentDescription("Says what your home still needs to buy.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[String]> {
        let home = try openHome()
        return .result(value: home.toBuy.map(\.name), dialog: "\(home.spokenShopping())")
    }
}

struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "What's on today"
    static let description = IntentDescription("Says what's planned at home today: events, tasks and bills to pay.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try openHome().spokenDay())")
    }
}

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Adds a task for everyone at home.")
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    @Parameter(title: "Task", requestValueDialog: "What needs doing?") var task: String
    @Parameter(title: "Due", kind: .date) var due: Date?
    static var parameterSummary: some ParameterSummary { Summary("Add the task \(\.$task)") { \.$due } }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let home = try openHome()
        guard !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw $task.needsValueError("What needs doing?") }
        let chore = try home.addChore(task, due: due)
        await AppModel.shared.finishChange()
        return .result(dialog: "Added the task \(chore.title).")
    }
}

extension ExpenseCategory: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category"
    static let caseDisplayRepresentations: [ExpenseCategory: DisplayRepresentation] = [
        .groceries: DisplayRepresentation(title: "Groceries", image: .init(systemName: "basket")),
        .eatingOut: DisplayRepresentation(title: "Eating out", image: .init(systemName: "fork.knife")),
        .home: DisplayRepresentation(title: "Home", image: .init(systemName: "sofa")),
        .transport: DisplayRepresentation(title: "Transport", image: .init(systemName: "tram")),
        .health: DisplayRepresentation(title: "Health", image: .init(systemName: "cross.case")),
        .kids: DisplayRepresentation(title: "Kids", image: .init(systemName: "figure.and.child.holdinghands")),
        .leisure: DisplayRepresentation(title: "Leisure", image: .init(systemName: "ticket")),
        .other: DisplayRepresentation(title: "Other", image: .init(systemName: "ellipsis.circle")),
    ]
}

struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add an expense"
    static let description = IntentDescription("Records something you paid for your home today.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    /// Text, because Shortcuts drops the cents of a number typed with a decimal comma.
    @Parameter(title: "Amount", inputOptions: String.IntentInputOptions(keyboardType: .numbersAndPunctuation), requestValueDialog: "How much was it?") var amount: String
    @Parameter(title: "Category", requestValueDialog: "What was it for?") var category: ExpenseCategory
    @Parameter(title: "Shop or note") var note: String?
    static var parameterSummary: some ParameterSummary { Summary("Add an expense of \(\.$amount) for \(\.$category)") { \.$note } }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let home = try openHome()
        guard home.role.canEditMoney else { throw AppModel.Problem.notAllowed }
        // Catches an amount that was misheard.
        guard let paid = Decimal(spoken: amount), paid.cents > 0, paid < 1_000_000 else { throw $amount.needsValueError("How much was it?") }
        let expense = try home.addExpense(paid, category, note: note ?? "")
        await AppModel.shared.finishChange()
        return .result(dialog: "Added \(home.money(expense.amount)) for \(String(localized: category.label)).")
    }
}

@MainActor private func openHome() throws -> Household {
    guard let home = AppModel.shared.savedHome() else { throw AppModel.Problem.notOpen }
    return home
}

/// Ready to use without any setup. French phrases are in AppShortcuts.xcstrings.
struct BaytiShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddShoppingIntent(), phrases: [
            "Add something to my \(.applicationName) list",
            "Add to the shopping list in \(.applicationName)",
        ], shortTitle: "Add to shopping", systemImageName: "cart.badge.plus")
        AppShortcut(intent: BuyAgainIntent(), phrases: [
            "Add \(\.$item) to \(.applicationName)",
            "Add \(\.$item) to my \(.applicationName) list",
        ], shortTitle: "Buy again", systemImageName: "arrow.clockwise")
        AppShortcut(intent: AddExpenseIntent(), phrases: [
            "Add an expense in \(.applicationName)",
            "Add an expense to \(.applicationName)",
            "Add a \(\.$category) expense in \(.applicationName)",
        ], shortTitle: "Add an expense", systemImageName: "creditcard")
        AppShortcut(intent: AddTaskIntent(), phrases: [
            "Add a task in \(.applicationName)",
            "Add a task to \(.applicationName)",
        ], shortTitle: "Add a task", systemImageName: "checklist")
        AppShortcut(intent: TodayIntent(), phrases: [
            "What's on today in \(.applicationName)",
            "What's today in \(.applicationName)",
        ], shortTitle: "What's on today", systemImageName: "sun.horizon")
        AppShortcut(intent: ShoppingListIntent(), phrases: [
            "What's on my \(.applicationName) list",
            "Read my \(.applicationName) shopping list",
        ], shortTitle: "Shopping list", systemImageName: "cart")
    }
}

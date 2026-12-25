import SwiftUI

/// Which tab is showing and what's being added or edited. Shared, so any row or notification can open things.
@Observable
final class Navigator {
    /// Shared, so widgets and Siri can open things too.
    static let shared = Navigator()

    indirect enum Editing: Identifiable {
        case menu, add(AddKind)
        case expense(Expense), bill(Bill), event(Occurrence), chore(Chore), item(ShoppingItem), document(Document), note(Note)
        /// Straight to the question of deleting it.
        case delete(Editing)
        /// What makes up one line of a breakdown.
        case category(String, Household.Period)
        case member(Member), invite, leave, signOut

        var id: String {
            switch self {
            // One id, so choosing from the menu reshapes the tray instead of swapping it.
            case .menu, .add: "add"
            case .expense(let r): r.id.uuidString
            case .bill(let r): r.id.uuidString
            case .event(let r): r.id
            case .chore(let r): r.id.uuidString
            case .item(let r): r.id.uuidString
            case .document(let r): r.id.uuidString
            case .note(let r): r.id.uuidString
            case .delete(let r): r.id
            case .category(let id, _): "category-\(id)"
            case .member(let r): r.id.uuidString
            case .invite: "invite"
            case .leave: "leave"
            case .signOut: "signOut"
            }
        }
        /// What the tray adds or edits, if anything.
        var kind: AddKind? {
            switch self {
            case .add(let kind): kind
            case .expense: .expense
            case .bill: .bill
            case .event: .event
            case .chore: .chore
            case .item: .shopping
            case .document: .document
            case .note: .note
            case .delete(let r): r.kind
            case .menu, .category, .member, .invite, .leave, .signOut: nil
            }
        }
    }

    /// Launch with `-tab money` to open on a given tab.
    var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .home { didSet { barFolded = false } }
    /// The tab bar is down to one circle while a page is being read.
    var barFolded = false
    var editing: Editing? { didSet { if editing == nil { expenseDate = nil } } }
    /// The row that has been slid aside, so only one is at a time.
    var swiped: UUID?
    struct Undo: Identifiable { let id = UUID(); let restore: () -> Void }
    /// What was just deleted without asking, for as long as it's offered back.
    var undo: Undo?
    /// For an expense added from an earlier month's page.
    var expenseDate: Date?
    /// Back to the start, for whoever signs in next.
    func reset() { editing = nil; undo = nil; tab = .home; day = .now }
    /// Where a widget leads: bayti://plan and so on.
    func open(_ url: URL) {
        guard url.scheme == "bayti", let tab = AppTab(rawValue: url.host() ?? "") else { return }
        editing = nil
        self.tab = tab
    }
    /// The day picked in the calendar, so something added from there lands on it.
    var day = Date.now
    var startDate: Date { tab == .plan && !Calendar.current.isDateInToday(day) ? day : .now }
}

// MARK: What's behind a row

extension Navigator.Editing {
    /// The same thing as it is now, or nil once it's gone.
    func live(in home: Household) -> Self? {
        func find<R: Record>(_ r: R) -> R? { home[keyPath: R.list].first { $0.id == r.id } }
        switch self {
        case .expense(let r): return find(r).map(Self.expense)
        case .bill(let r): return find(r).map(Self.bill)
        case .chore(let r): return find(r).map(Self.chore)
        case .item(let r): return find(r).map(Self.item)
        case .document(let r): return find(r).map(Self.document)
        case .note(let r): return find(r).map(Self.note)
        case .event(let o): return find(o.event).map { .event(o.following($0)) }
        default: return self
        }
    }

    /// Whether it opens on its details instead of a form.
    var hasDetails: Bool { switch self { case .expense, .bill, .event, .chore: true; default: false } }

    /// Deleting ends a series, or can't be undone.
    var asksBeforeDeleting: Bool {
        switch self {
        case .document: true
        case .event(let o): o.event.repeating != nil
        default: stopsRepeating
        }
    }
    var stopsRepeating: Bool {
        switch self {
        case .bill(let b): b.repeating != nil && !b.isPaid
        case .chore(let c): c.repeating != nil && !c.isDone
        default: false
        }
    }

    func delete(in home: Household) {
        switch self {
        case .expense(let r): home.delete(r)
        case .bill(let r): home.delete(r)
        case .event(let r): home.delete(r.event)
        case .chore(let r): home.delete(r)
        case .item(let r): home.delete(r)
        case .document(let r): home.delete(r)
        case .note(let r): home.delete(r)
        default: break
        }
    }
    /// Puts back what `delete` took away. A document's file is gone for good, so it can't come back.
    func restore(in home: Household) {
        switch self {
        case .expense(let r): home.save(r)
        case .bill(let r): home.save(r)
        case .event(let r): home.save(r.event)
        case .chore(let r): home.save(r)
        case .item(let r): home.save(r)
        case .note(let r): home.save(r)
        default: break
        }
    }
}

extension EnvironmentValues {
    /// Set inside a tray that opens rows itself instead of being replaced.
    @Entry var openEditing: ((Navigator.Editing) -> Void)?
}

/// Makes a row open what it shows.
struct Opens: ViewModifier {
    @Environment(Navigator.self) private var navigator
    @Environment(\.openEditing) private var openHere
    let target: Navigator.Editing
    let allowed: Bool
    func body(content: Content) -> some View {
        if allowed {
            Button { if let openHere { openHere(target) } else { navigator.editing = target } } label: { content.contentShape(.rect) }
                .buttonStyle(.press)
                .accessibilityHint(target.hasDetails ? Text("Shows the details") : Text("Opens it to edit"))
        } else {
            content
        }
    }
}

extension View {
    func opens(_ target: Navigator.Editing, if allowed: Bool = true) -> some View { modifier(Opens(target: target, allowed: allowed)) }
}

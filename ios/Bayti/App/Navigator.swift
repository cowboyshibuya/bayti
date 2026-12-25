import SwiftUI

/// Which tab is showing and what's being added or edited. Shared, so any row or notification can open things.
@Observable
final class Navigator {
    /// Shared, so widgets and Siri can open things too.
    static let shared = Navigator()

    enum Editing: Identifiable {
        case menu, add(AddKind)
        case expense(Expense), bill(Bill), event(Occurrence), chore(Chore), item(ShoppingItem), document(Document), note(Note)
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
            case .menu, .member, .invite, .leave, .signOut: nil
            }
        }
    }

    /// Launch with `-tab money` to open on a given tab.
    var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .today
    var editing: Editing? { didSet { if editing == nil { expenseDate = nil } } }
    /// For an expense added from an earlier month's page.
    var expenseDate: Date?
    /// Back to the start, for whoever signs in next.
    func reset() { editing = nil; tab = .today; day = .now }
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

/// Makes a row open its editor, for people allowed to edit it.
struct Opens: ViewModifier {
    @Environment(Navigator.self) private var navigator
    let target: Navigator.Editing
    let allowed: Bool
    func body(content: Content) -> some View {
        if allowed {
            Button { navigator.editing = target } label: { content.contentShape(.rect) }
                .buttonStyle(.press)
                .accessibilityHint("Opens it to edit")
        } else {
            content
        }
    }
}

extension View {
    func opens(_ target: Navigator.Editing, if allowed: Bool) -> some View { modifier(Opens(target: target, allowed: allowed)) }
}

import SwiftUI

nonisolated enum ExpenseCategory: String, CaseIterable, Identifiable, Sendable {
    case groceries, eatingOut, home, transport, health, kids, leisure, other
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .groceries: "Groceries"
        case .eatingOut: "Eating out"
        case .home: "Home"
        case .transport: "Transport"
        case .health: "Health"
        case .kids: "Kids"
        case .leisure: "Leisure"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .groceries: "basket"
        case .eatingOut: "fork.knife"
        case .home: "sofa"
        case .transport: "tram"
        case .health: "cross.case"
        case .kids: "figure.and.child.holdinghands"
        case .leisure: "ticket"
        case .other: "ellipsis.circle"
        }
    }
}

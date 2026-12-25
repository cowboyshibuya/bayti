import Charts
import SwiftUI

struct MoneyView: View {
    enum Section: Hashable { case expenses, bills }
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @State private var section = Section.expenses
    @State private var month = Date.now
    @State private var open = false
    @State private var path = NavigationPath()
    private let cal = Calendar.current

    var body: some View {
        NavigationStack(path: $path) {
            page
                .navigationDestination(for: InsightsView.Year.self) { InsightsView(year: $0.date) }
                .navigationDestination(for: InsightsView.Month.self) { MonthView(month: $0.date) }
        }
    }

    private var page: some View {
        Page {
            PageTitle(title: Text(month.formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year()).capitalizedFirst)) {
                RoundButton(title: "Previous month", symbol: "chevron.left") { move(-1) }
                RoundButton(title: "Next month", symbol: "chevron.right") { move(1) }.disabled(isThisMonth).opacity(isThisMonth ? 0.35 : 1)
            }
        } content: {
            summary
            if home.firstSpending != nil { insights }
            Segments(selection: $section, options: [(.expenses, "Expenses"), (.bills, "Bills")])
            if section == .expenses { expenses.transition(.blurReplace) } else { bills.transition(.blurReplace) }
        }
    }

    private var isThisMonth: Bool { cal.isDate(month, equalTo: .now, toGranularity: .month) }
    private var isThisYear: Bool { cal.isDate(month, equalTo: .now, toGranularity: .year) }
    private func move(_ months: Int) {
        withAnimation(.morph) { month = min(cal.date(byAdding: .month, value: months, to: month)!, .now) }
    }

    // MARK: Summary

    private var summary: some View {
        let spent = home.spent(in: month), slices = home.breakdown(in: month)
        return VStack(spacing: 20) {
            VStack(spacing: 6) {
                MoneyText(spent, size: 60)
                caption.font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft).multilineTextAlignment(.center)
            }
            if let budget = home.budget {
                Bar(fraction: NSDecimalNumber(decimal: spent / budget).doubleValue, height: 12, tint: spent > budget ? .urgent : Hue.orange)
            }
            if !slices.isEmpty {
                if open { Breakdown(slices: slices, period: .init(date: month, unit: .month), total: spent).transition(.blurReplace) }
                Button { withAnimation(.morph) { open.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(open ? "Hide breakdown" : "See breakdown").contentTransition(.opacity)
                        Image(systemName: "chevron.down").font(.footnote.weight(.bold)).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.press)
            }
        }
        .padding(.horizontal, 18).padding(.top, 28).padding(.bottom, slices.isEmpty ? 28 : 8)
        .frame(maxWidth: .infinity).card(30)
    }

    private var caption: Text {
        guard isThisMonth else { return Text("spent in \(month.formatted(.dateTime.month(.wide).year()))") }
        guard let budget = home.budget else { return Text("spent this month") }
        let left = budget - home.spent
        return left >= 0
            ? Text("spent this month, \(home.wholeMoney(left)) left of \(home.wholeMoney(budget))")
            : Text("spent this month, \(home.wholeMoney(-left)) over \(home.wholeMoney(budget))")
    }

    private var insights: some View {
        Button { path.append(InsightsView.Year(date: month)) } label: {
            Row(symbol: "chart.bar.fill", tint: Hue.orange, title: Text("Insights"),
                detail: Text("\(month.formatted(.dateTime.year())), month by month")) { Chevron() }
                .card()
        }
        .buttonStyle(.press)
    }

    // MARK: Lists

    @ViewBuilder private var expenses: some View {
        let list = home.expenses(in: month)
        if list.isEmpty {
            EmptyState(symbol: "creditcard.fill", tint: AddKind.expense.tint,
                       others: [(ExpenseCategory.groceries.symbol, ExpenseCategory.groceries.tint), (ExpenseCategory.eatingOut.symbol, ExpenseCategory.eatingOut.tint)],
                       title: isThisMonth ? Text("No expenses yet") : Text("No expenses in \(month.formatted(.dateTime.month(.wide)))"),
                       text: isThisMonth ? "Add what you buy, and see where the money goes." : "Found an old receipt? You can still add it.",
                       button: home.role.canEditMoney ? "Add an expense" : nil) {
                if !isThisMonth { navigator.expenseDate = cal.date(byAdding: .day, value: -1, to: cal.dateInterval(of: .month, for: month)!.end) }
                navigator.editing = .add(.expense)
            }
        }
        ExpenseDays(expenses: list)
    }

    private var bills: some View {
        VStack(spacing: 28) {
            let paid = home.billsPaid(in: month).sorted { $0.paidAt! > $1.paidAt! }
            if home.unpaidBills.isEmpty {
                EmptyState(symbol: "checkmark", tint: Hue.green, others: [("bolt.fill", Hue.yellow), ("house.fill", Hue.blue)],
                           title: Text("Nothing to pay"), text: "Add a bill once, and get a reminder before it's due.",
                           button: home.role.canEditMoney ? "Add a bill" : nil) { navigator.editing = .add(.bill) }
            } else { Panel("To pay") { Divided { ForEach(home.unpaidBills) { BillRow(bill: $0) } } } }
            if !paid.isEmpty { Panel("Paid") { Divided { ForEach(paid) { BillRow(bill: $0) } } } }
        }
    }
}

/// Expenses under the day they were made, latest first.
struct ExpenseDays: View {
    @Environment(Household.self) private var home
    let expenses: [Expense]
    private let cal = Calendar.current

    var body: some View {
        let days = Dictionary(grouping: expenses) { cal.startOfDay(for: $0.spentOn.date) }
        VStack(spacing: 28) {
            ForEach(days.keys.sorted(by: >), id: \.self) { d in
                let title: LocalizedStringKey = cal.isDateInToday(d) ? "Today" : cal.isDateInYesterday(d) ? "Yesterday"
                    : "\(d.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedFirst)"
                Panel(title: title) {
                    Text(home.money(days[d]!.reduce(0) { $0 + $1.amount })).monospacedDigit()
                } content: {
                    ForEach(days[d]!.reversed()) { e in
                        ExpenseRow(expense: e)
                        if e.id != days[d]!.first?.id { RowDivider() }
                    }
                }
            }
        }
    }
}

struct ExpenseRow: View {
    @Environment(Household.self) private var home
    let expense: Expense
    /// Says the day instead of the category, for a list that is all one category.
    var showsDay = false
    private var detail: Text? {
        if showsDay { return Text(verbatim: expense.spentOn.date.formatted(.dateTime.weekday().day().month()).capitalizedFirst) }
        return expense.note.isEmpty ? nil : Text(expense.kind.label)
    }
    var body: some View {
        Row(symbol: expense.kind.symbol, tint: expense.kind.tint, title: expense.note.isEmpty ? Text(expense.kind.label) : Text(expense.note), detail: detail) {
            Text(home.money(expense.amount)).font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).foregroundStyle(Color.ink)
            if let payer = home.member(expense.paidBy) { Avatar(member: payer, size: 24) }
        }
        .opens(.expense(expense))
        .swipeToDelete(.expense(expense), if: home.role.canEditMoney)
    }
}

extension Household.Slice {
    var tint: Color { ExpenseCategory(rawValue: id)?.tint ?? Hue.red }
}
extension [Household.Slice] {
    /// Always the same order, so neighbouring colours stay easy to tell apart.
    var inColourOrder: [Household.Slice] {
        let order = ExpenseCategory.allCases.filter { $0 != .other }.map(\.rawValue) + ["bills", "other"]
        return sorted { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
    }
}

/// Where the month went: a ring, then the same colours named with their amounts.
struct Breakdown: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    let slices: [Household.Slice]
    /// Also says who paid, when it's about one month.
    let period: Household.Period
    let total: Decimal

    private func share(_ s: Household.Slice) -> Double { total == 0 ? 0 : NSDecimalNumber(decimal: s.amount / total).doubleValue }

    var body: some View {
        VStack(spacing: 18) {
            Chart(slices.inColourOrder) { s in
                SectorMark(angle: .value("Amount", NSDecimalNumber(decimal: s.amount).doubleValue), innerRadius: .ratio(0.7), angularInset: 1.5)
                    .cornerRadius(4).foregroundStyle(s.tint)
            }
            .frame(height: 170).padding(.vertical, 6).accessibilityHidden(true)
            VStack(spacing: 4) {
                ForEach(slices) { s in
                    Button { navigator.editing = .category(s.id, period) } label: {
                        SideBySide {
                            HStack(spacing: 12) { Disc(symbol: s.symbol, tint: s.tint, size: 32); Text(s.label).fontWeight(.semibold) }
                        } trailing: {
                            Text(share(s), format: .percent.precision(.fractionLength(0))).foregroundStyle(Color.inkSoft)
                            Text(home.money(s.amount)).fontWeight(.semibold).lineLimit(1)
                            Chevron()
                        }
                        .font(.subheadline).monospacedDigit().foregroundStyle(Color.ink).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.press).accessibilityHint("Shows what it's made of")
                }
            }
            if period.unit == .month, case let payers = home.allMembers.filter({ home.spent(by: $0, in: period.date) > 0 }), !payers.isEmpty {
                VStack(spacing: 4) {
                    RowDivider(inset: 0).padding(.bottom, 8)
                    ForEach(payers) { m in
                        HStack(spacing: 12) {
                            Avatar(member: m, size: 32).accessibilityHidden(true)
                            Text("\(m.name) paid \(home.wholeMoney(home.spent(by: m, in: period.date)))").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
        }
    }
}

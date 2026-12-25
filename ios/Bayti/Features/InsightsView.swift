import Charts
import SwiftUI

/// A whole year of spending on one page: a card for each month, then where it all went.
struct InsightsView: View {
    struct Year: Hashable { let date: Date }
    struct Month: Hashable { let date: Date }

    @Environment(Household.self) private var home
    @Environment(\.dynamicTypeSize) private var size
    @State var year: Date
    private let cal = Calendar.current

    private var name: String { year.formatted(.dateTime.year()) }
    private var isFirst: Bool { home.firstSpending.map { cal.compare($0, to: year, toGranularity: .year) != .orderedAscending } ?? true }
    private var isLast: Bool { cal.compare(year, to: .now, toGranularity: .year) != .orderedAscending }

    var body: some View {
        let total = home.year(year)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PageTitle(title: Text(verbatim: name)) {
                    RoundButton(title: "Previous year", symbol: "chevron.left") { move(-1) }.disabled(isFirst).opacity(isFirst ? 0.35 : 1)
                    RoundButton(title: "Next year", symbol: "chevron.right") { move(1) }.disabled(isLast).opacity(isLast ? 0.35 : 1)
                }
                summary(total)
                months(total)
                if total.spent > 0 {
                    highlights(total)
                    categories(total)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .aboveTabBar()
        .background(Glow())
        .navigationTitle("Insights").navigationBarTitleDisplayMode(.inline)
    }

    private func move(_ years: Int) { withAnimation(.morph) { year = cal.date(byAdding: .year, value: years, to: year)! } }
    private func monthName(_ month: Household.MonthTotal) -> String { month.id.formatted(.dateTime.month(.wide)).capitalizedFirst }

    // MARK: Parts

    private func summary(_ total: Household.YearTotal) -> some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                MoneyText(total.spent, size: 52)
                (total.average.map { Text("spent in \(name), about \(home.wholeMoney($0)) a month") } ?? Text("spent in \(name)"))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft).multilineTextAlignment(.center)
            }
            if total.spent > 0 { bars(total) }
        }
        .padding(.horizontal, 18).padding(.vertical, 28).frame(maxWidth: .infinity).card(30)
    }

    /// The shape of the year. The cards below say the same in words, so VoiceOver skips this.
    private func bars(_ total: Household.YearTotal) -> some View {
        // Named slots rather than dates, which would leave December without its letter.
        Chart {
            ForEach(total.months) { month in
                BarMark(x: .value("Month", slot(month.id)), y: .value("Amount", month.spent.double), width: .ratio(0.62))
                    .cornerRadius(5)
                    .foregroundStyle(total.highest == nil || month.id == total.highest?.id ? Hue.orange : Hue.orange.opacity(0.4))
            }
        }
        .chartXScale(domain: (1...12).map(String.init))
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let month = value.as(String.self).flatMap(Int.init) { Text(verbatim: cal.veryShortStandaloneMonthSymbols[month - 1]).foregroundStyle(Color.inkSoft) }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 130).accessibilityHidden(true)
    }

    private func slot(_ month: Date) -> String { String(cal.component(.month, from: month)) }

    private func months(_ total: Household.YearTotal) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2)
        let top = total.months.map(\.spent).max() ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text("Month by month").font(.headline).foregroundStyle(Color.ink).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(total.months) { month in
                    NavigationLink(value: Month(date: month.id)) {
                        MonthCard(month: month, top: top, isHighest: month.id == total.highest?.id)
                    }
                    .buttonStyle(.press).disabled(month.spent == 0)
                }
            }
        }
    }

    private func highlights(_ total: Household.YearTotal) -> some View {
        Panel("Highlights") {
            Divided {
                if let month = total.highest { highlight("arrow.up", Hue.orange, "Highest month", Text(verbatim: monthName(month)), month.spent) }
                if let month = total.lowest { highlight("arrow.down", Hue.green, "Lowest month", Text(verbatim: monthName(month)), month.spent) }
                if let expense = total.biggest {
                    highlight(expense.kind.symbol, expense.kind.tint, "Biggest expense", expense.note.isEmpty ? Text(expense.kind.label) : Text(verbatim: expense.note), expense.amount)
                }
            }
        }
    }

    private func highlight(_ symbol: String, _ tint: Color, _ label: LocalizedStringKey, _ value: Text, _ amount: Decimal) -> some View {
        Row(symbol: symbol, tint: tint, title: value, detail: Text(label)) {
            Text(home.money(amount)).font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).foregroundStyle(Color.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func categories(_ total: Household.YearTotal) -> some View {
        Panel("Where it went") {
            Breakdown(slices: total.slices, period: .init(date: year, unit: .year), total: total.spent).padding(18)
        }
    }
}

private struct MonthCard: View {
    @Environment(Household.self) private var home
    let month: Household.MonthTotal
    /// The year's highest month, which fills the strip.
    let top: Decimal
    let isHighest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: month.id.formatted(.dateTime.month(.wide)).capitalizedFirst)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if isHighest {
                        Text("Highest").font(.caption2.weight(.bold)).foregroundStyle(Color.accent).lineLimit(1).fixedSize()
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Color.accentWash, in: .capsule)
                    }
                }
                .frame(minHeight: 22)
                Text(home.wholeMoney(month.spent)).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(month.spent == 0 ? Color.inkSoft : Color.ink)
            }
            strip
            if let main = month.slices.first {
                Label { Text(main.label) } icon: { Image(systemName: main.symbol).foregroundStyle(main.tint) }
                    .font(.footnote.weight(.medium)).foregroundStyle(Color.inkSoft).lineLimit(1)
            } else {
                Text("Nothing spent").font(.footnote.weight(.medium)).foregroundStyle(Color.inkSoft).lineLimit(1)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card().contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// As long as the month was expensive, in the colours of what it went on.
    private var strip: some View {
        GeometryReader { g in
            Capsule().fill(Color.well)
            if top > 0, month.spent > 0 {
                HStack(spacing: 0) {
                    ForEach(month.slices.inColourOrder) { s in
                        s.tint.frame(width: g.size.width * (s.amount / top).double)
                    }
                }
                .clipShape(.capsule)
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }
}

/// One month in full, opened from its card.
struct MonthView: View {
    @Environment(Household.self) private var home
    let month: Date

    var body: some View {
        let spent = home.spent(in: month), slices = home.breakdown(in: month)
        let paid = home.billsPaid(in: month).sorted { $0.paidAt! > $1.paidAt! }
        let name = month.formatted(.dateTime.month(.wide).year())
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        MoneyText(spent, size: 52)
                        Text("spent in \(name)").font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft)
                    }
                    if !slices.isEmpty { Breakdown(slices: slices, period: .init(date: month, unit: .month), total: spent) }
                }
                .padding(.horizontal, 18).padding(.vertical, 28).frame(maxWidth: .infinity).card(30)
                if !paid.isEmpty { Panel("Bills paid") { Divided { ForEach(paid) { BillRow(bill: $0) } } } }
                ExpenseDays(expenses: home.expenses(in: month))
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .aboveTabBar()
        .background(Glow())
        .navigationTitle(Text(verbatim: name.capitalizedFirst)).navigationBarTitleDisplayMode(.inline)
    }
}

private extension Decimal {
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}

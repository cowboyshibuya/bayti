import SwiftUI
import WidgetKit

@main
struct BaytiWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        ShoppingWidget()
        MoneyWidget()
        AddExpenseControl()
        AddShoppingControl()
        AddDocumentControl()
    }
}

// MARK: Timeline

nonisolated struct Moment: TimelineEntry {
    let date: Date
    /// Nil until someone signs in.
    let home: Snapshot?
}

/// The app reloads these when something changes. In between, the timeline moves on by itself: events end, days pass.
nonisolated struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Moment { Moment(date: .now, home: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        completion(Moment(date: .now, home: Snapshot.load() ?? (context.isPreview ? .sample : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let home = Snapshot.load()
        completion(Timeline(entries: (home?.moments(from: .now) ?? [.now]).map { Moment(date: $0, home: home) }, policy: .never))
    }
}

nonisolated extension Snapshot {
    /// Shown in the widget gallery before there's anything real.
    static var sample: Snapshot {
        let today = Calendar.current.startOfDay(for: .now)
        func item(_ kind: Kind, _ title: LocalizedStringResource) -> Item { Item(kind: kind, record: UUID(), title: String(localized: title), day: today) }
        return Snapshot(canEdit: true, from: today,
                        items: [item(.event, "Dentist"), item(.chore, "Water the plants"), item(.bill, "Electricity")],
                        shopping: [item(.shopping, "Milk"), item(.shopping, "Eggs"), item(.shopping, "Bread")], shoppingCount: 3,
                        money: Money(month: .now, spent: 640, budget: 1200, currency: Locale.current.currency?.identifier ?? "EUR",
                                     slices: [.init(id: "groceries", amount: 320), .init(id: "bills", amount: 210), .init(id: "eatingOut", amount: 110)]))
    }
}

// MARK: Pieces

extension View {
    /// What every widget has in common: Bayti's glow, its rounded font, and where a tap leads.
    func bayti(_ tab: String) -> some View {
        fontDesign(.rounded)
            .containerBackground(for: .widget) { Glow() }
            .widgetURL(URL(string: "bayti://\(tab)"))
    }
}

struct WidgetTitle: View {
    let title: Text
    var trailing: Text?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            title.font(.headline).foregroundStyle(Color.ink).widgetAccentable()
            Spacer(minLength: 4)
            trailing?.font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft).monospacedDigit()
        }
        .lineLimit(1)
    }
}

struct Message: View {
    let symbol: String
    let text: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(Color.accent).widgetAccentable()
            Text(text).font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Fills in straight away, before the app has saved the change.
struct TickStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 19, weight: .medium))
                .foregroundStyle(configuration.isOn ? Color.positive : Color.inkSoft)
                .frame(width: 22)
            configuration.label.opacity(configuration.isOn ? 0.45 : 1)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

struct ItemRow: View {
    @Environment(\.widgetFamily) private var family
    let item: Snapshot.Item
    let now: Date
    let canTick: Bool

    private var isLate: Bool { item.kind != .event && item.kind != .shopping && item.day < Calendar.current.startOfDay(for: now) }

    var body: some View {
        if canTick, item.kind == .chore || item.kind == .shopping {
            Toggle(isOn: false, intent: TickIntent(item)) { words }.toggleStyle(TickStyle())
        } else {
            HStack(spacing: 8) {
                Capsule().fill(tint).frame(width: 4, height: isStacked ? 32 : 22).frame(width: 22).widgetAccentable()
                words
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var tint: Color {
        switch item.kind { case .event: Hue.violet; case .chore: Hue.green; case .bill: Hue.red; case .shopping: Hue.blue }
    }
    /// The small widget is too narrow for a name and a time side by side.
    private var isStacked: Bool { family == .systemSmall && item.kind != .shopping }
    private var words: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        return layout {
            Text(verbatim: item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
            if isLate { Text("Late").font(.caption.weight(.semibold)).foregroundStyle(Color.urgent).layoutPriority(1) }
            else if let start = item.start { Text(start, style: .time).font(.caption.weight(.medium)).foregroundStyle(Color.inkSoft).layoutPriority(1) }
            else if item.kind == .bill { Text("To pay").font(.caption.weight(.medium)).foregroundStyle(Color.inkSoft).layoutPriority(1) }
        }
        .lineLimit(1)
    }
}

/// As many rows as fit at the current text size, and how many more there are.
struct ItemList: View {
    @Environment(\.widgetFamily) private var family
    let items: [Snapshot.Item]
    /// How many there really are, if `items` was cut short.
    var total: Int?
    let now: Date
    let canTick: Bool

    var body: some View {
        let most = min(items.count, family == .systemLarge ? 10 : 5)
        ViewThatFits(in: .vertical) {
            ForEach(Array((1...max(most, 1)).reversed()), id: \.self) { rows($0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rows(_ count: Int) -> some View {
        let more = (total ?? items.count) - count
        return VStack(alignment: .leading, spacing: family == .systemLarge ? 11 : 4) {
            ForEach(items.prefix(count)) { ItemRow(item: $0, now: now, canTick: canTick) }
            if more > 0 {
                Text("\(more) more").font(.caption.weight(.semibold)).foregroundStyle(Color.inkSoft).padding(.leading, 30)
            }
        }
    }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { TodayWidgetView(moment: $0) }
            .configurationDisplayName("Today")
            .description("Events, tasks and bills to pay. Tick tasks off right here.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: Moment

    private var isStale: Bool { moment.home.map { moment.date >= $0.until } ?? false }

    var body: some View {
        if let home = moment.home, !isStale {
            let agenda = home.agenda(at: moment.date)
            switch family {
            case .accessoryInline: inline(agenda)
            case .accessoryRectangular: rectangular(agenda)
            default:
                VStack(alignment: .leading, spacing: 7) {
                    WidgetTitle(title: title(agenda), trailing: family == .systemSmall ? nil : Text(agenda.day, format: .dateTime.day().month(.abbreviated)))
                    if agenda.items.isEmpty { Message(symbol: "sun.horizon", text: "Nothing planned") }
                    else { ItemList(items: agenda.items, now: moment.date, canTick: home.canEdit) }
                }
                .bayti("today")
            }
        } else {
            NotReady(stale: isStale).bayti("today")
        }
    }

    private func title(_ agenda: Snapshot.Agenda) -> Text {
        let cal = Calendar.current
        if cal.isDate(agenda.day, inSameDayAs: moment.date) { return Text("Today") }
        if let next = cal.date(byAdding: .day, value: 1, to: moment.date), cal.isDate(agenda.day, inSameDayAs: next) { return Text("Tomorrow") }
        return Text(agenda.day.formatted(.dateTime.weekday(.wide)).capitalizedFirst)
    }

    @ViewBuilder private func inline(_ agenda: Snapshot.Agenda) -> some View {
        Group {
            if let first = agenda.items.first {
                let time = first.start.map { $0.formatted(date: .omitted, time: .shortened) + " " } ?? ""
                Label { Text(verbatim: time + first.title) } icon: { Image(systemName: "house") }
            } else {
                Label("Nothing planned", systemImage: "house")
            }
        }
        .bayti("today")
    }

    private func rectangular(_ agenda: Snapshot.Agenda) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            title(agenda).font(.headline).widgetAccentable()
            if agenda.items.isEmpty { Text("Nothing planned").foregroundStyle(.secondary) }
            ForEach(agenda.items.prefix(2)) { item in
                HStack(spacing: 4) {
                    if let start = item.start { Text(start, style: .time).foregroundStyle(.secondary).layoutPriority(1) }
                    Text(verbatim: item.title)
                }
                .lineLimit(1)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .bayti("today")
    }
}

/// Signed out, or not opened for so long that the days ahead aren't known.
struct NotReady: View {
    @Environment(\.widgetFamily) private var family
    var stale = false
    private var text: LocalizedStringKey { stale ? "Open Bayti to catch up" : "Open Bayti to sign in" }
    var body: some View {
        switch family {
        case .accessoryInline: Label(text, systemImage: "house")
        case .accessoryCircular: ZStack { AccessoryWidgetBackground(); Image(systemName: "house").font(.title3) }.accessibilityLabel(text)
        case .accessoryRectangular: Label(text, systemImage: "house").font(.subheadline)
        default:
            VStack(alignment: .leading) {
                BaytiMark(size: 38)
                Spacer(minLength: 8)
                Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: Shopping

struct ShoppingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "shopping", provider: Provider()) { ShoppingWidgetView(moment: $0) }
            .configurationDisplayName("Shopping")
            .description("What your home needs. Tick things off as you find them.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

struct ShoppingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: Moment

    var body: some View {
        if let home = moment.home {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "cart").font(.system(size: 15, weight: .semibold))
                        Text(home.shoppingCount, format: .number).font(.system(size: 20, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                    }
                    .widgetAccentable()
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(home.shoppingCount) things to buy")
                .bayti("home")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: "cart").font(.caption.weight(.semibold))
                        Text("Shopping").font(.headline)
                    }
                    .widgetAccentable()
                    Group {
                        if home.shopping.isEmpty { Text("Nothing to buy") }
                        else { Text(verbatim: home.shopping.map(\.title).formatted(.list(type: .and, width: .narrow))) }
                    }
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .bayti("home")
            default:
                VStack(alignment: .leading, spacing: 7) {
                    WidgetTitle(title: Text("Shopping"), trailing: home.shoppingCount > 0 ? Text(home.shoppingCount, format: .number) : nil)
                    if home.shopping.isEmpty { Message(symbol: "cart", text: "Nothing to buy") }
                    else { ItemList(items: home.shopping, total: home.shoppingCount, now: moment.date, canTick: home.canEdit) }
                }
                .bayti("home")
            }
        } else {
            NotReady().bayti("home")
        }
    }
}

// MARK: Money

struct MoneyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "money", provider: Provider()) { MoneyWidgetView(moment: $0) }
            .configurationDisplayName("Money")
            .description("What your home has spent this month, and what's left.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MoneyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: Moment

    var body: some View {
        if let home = moment.home {
            let money = home.money(at: moment.date)
            HStack(spacing: 20) {
                total(money)
                if family == .systemMedium, !money.slices.isEmpty { slices(money) }
            }
            .bayti("money")
        } else {
            NotReady().bayti("money")
        }
    }

    private func whole(_ amount: Decimal, _ money: Snapshot.Money) -> String {
        amount.formatted(.currency(code: money.currency).precision(.fractionLength(0)))
    }

    private func total(_ money: Snapshot.Money) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetTitle(title: Text(money.month.formatted(.dateTime.month(.wide)).capitalizedFirst))
            Spacer(minLength: 0)
            Text(whole(money.spent, money)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.5).privacySensitive().widgetAccentable()
            if let budget = money.budget, budget > 0 {
                let left = budget - money.spent
                Text(left >= 0 ? "\(whole(left, money)) left" : "\(whole(-left, money)) over budget")
                    .font(.caption.weight(.semibold)).foregroundStyle(left >= 0 ? Color.inkSoft : Color.urgent).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                Bar(fraction: NSDecimalNumber(decimal: money.spent / budget).doubleValue, height: 8, tint: left < 0 ? .urgent : Hue.orange).padding(.top, 4)
            } else {
                Text("spent this month").font(.caption.weight(.semibold)).foregroundStyle(Color.inkSoft).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func slices(_ money: Snapshot.Money) -> some View {
        VStack(spacing: 9) {
            ForEach(money.slices.prefix(4)) { slice in
                let category = ExpenseCategory(rawValue: slice.id) ?? .other, bills = slice.id == "bills"
                HStack(spacing: 7) {
                    Circle().fill(bills ? Hue.red : category.tint).frame(width: 9, height: 9).widgetAccentable()
                    Text(bills ? "Bills" : category.label).foregroundStyle(Color.ink)
                    Spacer(minLength: 2)
                    Text(whole(slice.amount, money)).foregroundStyle(Color.inkSoft).monospacedDigit().privacySensitive().layoutPriority(1)
                }
                .font(.caption.weight(.semibold)).lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Control Center

struct AddExpenseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "add-expense") {
            ControlWidgetButton(action: OpenAddIntent("expense")) { Label("New expense", systemImage: "creditcard") }
        }
        .displayName("New expense")
    }
}

struct AddShoppingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "add-shopping") {
            ControlWidgetButton(action: OpenAddIntent("shopping")) { Label("Add to shopping", systemImage: "cart.badge.plus") }
        }
        .displayName("Add to shopping")
    }
}

struct AddDocumentControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "add-document") {
            ControlWidgetButton(action: OpenAddIntent("document")) { Label("Add a document", systemImage: "doc.viewfinder") }
        }
        .displayName("Add a document")
    }
}

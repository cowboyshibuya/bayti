import SwiftUI

/// The Home tab: what matters today.
struct TodayView: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @Environment(Reminders.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now

    private var greeting: LocalizedStringKey {
        let name = home.me?.name ?? ""
        return switch Calendar.current.component(.hour, from: now) { case 5..<12: "Good morning, \(name)."; case 12..<18: "Good afternoon, \(name)."; default: "Good evening, \(name)." }
    }
    private var dueSoon: [Bill] {
        let cal = Calendar.current
        let limit = cal.date(byAdding: .day, value: 7, to: now)!
        // Overdue bills stay until paid; one paid today stays visible so it can be unticked.
        return home.bills
            .filter { $0.dueOn.date < limit && ($0.paidAt.map(cal.isDateInToday) ?? true) }
            .sorted { $0.dueOn.date < $1.dueOn.date }
    }
    /// Late tasks stay until done; one ticked today stays visible so it can be unticked.
    private var chores: [Chore] {
        let cal = Calendar.current
        return home.chores
            .filter { chore in chore.dueOn.map { cal.isDateInToday($0.date) || ($0.date < now && (chore.doneAt.map(cal.isDateInToday) ?? true)) } ?? false }
            .sorted { $0.dueOn!.date < $1.dueOn!.date }
    }
    /// The whole day in one line, counting only what's still ahead.
    private var summary: String {
        let endOfDay = Calendar.current.dateInterval(of: .day, for: now)!.end
        let events = home.plan(on: now).occurrences.filter { $0.event.allDay || ($0.end ?? $0.start) >= now }.count
        let open = chores.filter { !$0.isDone }.count
        let bills = home.role.canEditMoney ? home.unpaidBills.filter { $0.dueOn.date < endOfDay }.count : 0
        var parts: [String] = []
        if events > 0 { parts.append(String(localized: "\(events) events")) }
        if open > 0 { parts.append(String(localized: "\(open) tasks")) }
        if bills > 0 { parts.append(String(localized: "\(bills) bills to pay")) }
        return parts.isEmpty ? String(localized: "Nothing left to do today.") : String(localized: "\(parts.formatted(.list(type: .and))) today.")
    }

    var body: some View {
        Page { header } content: {
            if reminders.shouldOffer(home) { ReminderOffer() }
            todayPanel
            if !dueSoon.isEmpty { billsPanel }
            if !home.expiring(at: now).isEmpty { expiringPanel }
            if home.spent > 0 || home.budget != nil { moneyPanel }
            shoppingPanel
        }
        // Yesterday's screen shouldn't still be there in the morning.
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in now = .now }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(spacing: 10) {
                if let me = home.me { Avatar(member: me, size: 36).accessibilityHidden(true) }
                Text(verbatim: home.info.name).font(.headline).foregroundStyle(Color.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft)
            }
            .frame(minHeight: 48)
            // Two tones, as on the web dashboard: the greeting steps back, the day comes forward.
            Text("\(Text(greeting).foregroundStyle(Color.inkSoft))\n\(Text(summary).foregroundStyle(Color.ink))")
                .font(.system(.largeTitle, design: .rounded, weight: .bold)).lineSpacing(2)
                .contentTransition(.numericText())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 4).padding(.bottom, 4)
    }

    private var todayPanel: some View {
        let events = home.plan(on: now).occurrences
        return Panel("Today") {
            if events.isEmpty && chores.isEmpty { EmptyRow("Nothing planned", add: .event) }
            ForEach(Array(events.enumerated()), id: \.element.id) { i, event in
                EventRow(occurrence: event, day: now)
                if i < events.count - 1 || !chores.isEmpty { RowDivider(inset: 72) }
            }
            ForEach(Array(chores.enumerated()), id: \.element.id) { i, chore in
                ChoreRow(chore: chore)
                if i < chores.count - 1 { RowDivider(inset: 72) }
            }
        }
    }

    private var billsPanel: some View {
        Panel(title: "Due this week") {
            let total = dueSoon.filter { !$0.isPaid }.reduce(Decimal(0)) { $0 + $1.amount }
            if total > 0 { Text(home.money(total)).monospacedDigit() }
        } content: {
            if dueSoon.isEmpty { EmptyRow("No bills due") }
            ForEach(Array(dueSoon.enumerated()), id: \.element.id) { i, bill in
                BillRow(bill: bill)
                if i < dueSoon.count - 1 { RowDivider(inset: 72) }
            }
        }
    }

    private var expiringPanel: some View {
        Panel("Expiring") {
            Divided { ForEach(home.expiring(at: now)) { document in
                DocumentRow(document: document).opens(.document(document), if: home.role.canEditMoney)
            } }
        }
    }

    private var moneyPanel: some View {
        Panel("This month") {
            Button { navigator.tab = .money } label: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        MoneyText(home.spent, size: 38)
                        Spacer(minLength: 8)
                        Chevron()
                    }
                    if let budget = home.budget {
                        let left = budget - home.spent
                        Bar(fraction: NSDecimalNumber(decimal: home.spent / budget).doubleValue, tint: left < 0 ? .urgent : Hue.orange)
                        (left >= 0 ? Text("\(home.wholeMoney(left)) left") : Text("\(home.wholeMoney(-left)) over budget"))
                            .font(.subheadline.weight(.medium)).foregroundStyle(left < 0 ? Color.urgent : Color.inkSoft)
                    } else {
                        Text("spent this month").font(.subheadline.weight(.medium)).foregroundStyle(Color.inkSoft)
                    }
                }
                .padding(18).contentShape(.rect)
            }
            .buttonStyle(.press)
        }
    }

    private var shoppingPanel: some View {
        Panel("Shopping") {
            if home.openShopping == 0 { EmptyRow("Nothing to buy", add: .shopping) } else {
                Button { navigator.tab = .household } label: {
                    Row(symbol: "cart", tint: AddKind.shopping.tint, title: Text("\(home.openShopping) things to buy"),
                        detail: Text(home.toBuy.prefix(3).map(\.name).formatted(.list(type: .and, width: .narrow)))) { Chevron() }
                }
                .buttonStyle(.press)
            }
        }
    }
}

struct EventRow: View {
    @Environment(Household.self) private var home
    let occurrence: Occurrence
    /// The day it's listed under, which can be a later day of something that lasts several.
    let day: Date
    private var event: Event { occurrence.event }
    private var startsToday: Bool { Calendar.current.isDate(occurrence.start, inSameDayAs: day) }
    private var detail: String {
        var parts: [String] = []
        if let end = occurrence.end, !Calendar.current.isDate(end, inSameDayAs: occurrence.start) {
            parts.append(String(localized: "Until \(end.formatted(.dateTime.weekday(.wide).day()))"))
        } else if event.allDay {
            parts.append(String(localized: "All day"))
        } else if let end = occurrence.end {
            parts.append(String(localized: "Until \(end.formatted(date: .omitted, time: .shortened))"))
        }
        if !event.place.isEmpty { parts.append(event.place) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 0) {
            SwiftUI.Group {
                if event.allDay || !startsToday { Image(systemName: "calendar").accessibilityHidden(true) }
                else { Text(occurrence.start, format: .dateTime.hour().minute()).monospacedDigit() }
            }
            .font(.subheadline.weight(.bold)).foregroundStyle(Color.accent)
            .padding(.trailing, 8).frame(minWidth: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                if !detail.isEmpty || event.repeating != nil {
                    HStack(spacing: 5) {
                        if !detail.isEmpty { Text(detail) }
                        if event.repeating != nil { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                    }
                    .font(.subheadline).foregroundStyle(Color.inkSoft)
                }
            }
            Spacer(minLength: 8)
            if let m = home.member(event.memberId) { Avatar(member: m) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
        .opens(.event(occurrence))
        .swipeToDelete(.event(occurrence), if: home.role.canEdit)
    }
}

struct ChoreRow: View {
    @Environment(Household.self) private var home
    let chore: Chore
    /// Says when it's due, for lists that aren't about one day.
    var showsDay = false
    private var day: String? {
        guard !chore.isDone, let due = chore.dueOn?.date, chore.isLate() || showsDay else { return nil }
        return due.relativeDay.capitalizedFirst
    }
    var body: some View {
        HStack(spacing: 20) {
            Tick(enabled: home.role.canEdit, done: chore.isDone, label: chore.title) { withAnimation(.morph) { home.toggle(chore) } }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chore.title).font(.body.weight(.semibold))
                        .strikethrough(chore.isDone).foregroundStyle(chore.isDone ? Color.inkSoft : Color.ink)
                    if day != nil || chore.repeating != nil {
                        HStack(spacing: 5) {
                            if let day { Text(day) }
                            if chore.repeating != nil { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                        }
                        .font(.subheadline).foregroundStyle(chore.isLate() ? Color.urgent : Color.inkSoft)
                    }
                }
                Spacer(minLength: 8)
                if let m = home.member(chore.memberId) { Avatar(member: m) }
            }
            .frame(minHeight: 44)
            .opens(.chore(chore))
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8).frame(minHeight: 60)
        .swipeToDelete(.chore(chore), if: home.role.canEdit)
    }
}

/// Same gesture as a task: tick it when it's paid.
struct BillRow: View {
    @Environment(Household.self) private var home
    let bill: Bill
    private var status: String {
        guard bill.isPaid else { return bill.dueOn.date.relativeDay.capitalizedFirst }
        return home.member(bill.paidBy).map { String(localized: "Paid by \($0.name)") } ?? String(localized: "Paid")
    }
    private var isUrgent: Bool {
        !bill.isPaid && bill.dueOn.date < Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: .now))!
    }
    var body: some View {
        HStack(spacing: 20) {
            Tick(enabled: home.role.canEditMoney, done: bill.isPaid, label: String(localized: "Mark \(bill.name) paid")) { withAnimation(.morph) { home.toggle(bill) } }
            SideBySide {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bill.name).font(.body.weight(.semibold)).foregroundStyle(bill.isPaid ? Color.inkSoft : Color.ink)
                    HStack(spacing: 5) {
                        Text(status)
                        if bill.repeating != nil { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                    }
                    .font(.subheadline).foregroundStyle(isUrgent ? Color.urgent : Color.inkSoft)
                }
            } trailing: {
                Text(home.money(bill.amount)).font(.body.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(bill.isPaid ? Color.inkSoft : Color.ink)
            }
            .frame(minHeight: 44)
            .opens(.bill(bill))
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8).frame(minHeight: 60)
        .swipeToDelete(.bill(bill), if: home.role.canEditMoney)
    }
}

extension String {
    /// Trimmed, and no longer than the database accepts.
    func clipped(_ length: Int) -> String { String(trimmingCharacters(in: .whitespacesAndNewlines).prefix(length)) }
}

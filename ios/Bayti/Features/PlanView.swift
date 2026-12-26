import SwiftUI

struct PlanView: View {
    enum Pane: String { case calendar, tasks }
    @Environment(Navigator.self) private var navigator
    @SceneStorage("planPage") private var page = Pane.calendar
    /// Changes to stored settings don't animate, so this is only read at the start and written after.
    @State private var showsMonth = UserDefaults.standard.bool(forKey: "showsMonth")
    @State private var selected = Calendar.current.startOfDay(for: .now)
    private let cal = Calendar.current

    var body: some View {
        Page {
            VStack(spacing: 16) {
                PageTitle(title: page == .tasks ? Text("Tasks") : Text(selected.formatted(.dateTime.month(.wide).year()).capitalizedFirst)) {
                    if page == .calendar {
                        RoundButton(title: showsMonth ? "Previous month" : "Previous week", symbol: "chevron.left") { move(-1) }
                        RoundButton(title: showsMonth ? "Next month" : "Next week", symbol: "chevron.right") { move(1) }
                    }
                }
                Segments(selection: $page, options: [(.calendar, "Calendar"), (.tasks, "Tasks")])
            }
        } content: {
            switch page {
            case .calendar: CalendarPage(selected: $selected, showsMonth: $showsMonth, move: move).transition(.blurReplace)
            case .tasks: TasksPage().transition(.blurReplace)
            }
        }
        .onChange(of: selected, initial: true) { navigator.day = selected }
        .onChange(of: showsMonth) { UserDefaults.standard.set(showsMonth, forKey: "showsMonth") }
        .onChange(of: page) { navigator.day = page == .tasks ? .now : selected }
    }

    private func move(_ by: Int) {
        withAnimation(.morph) { selected = cal.date(byAdding: showsMonth ? .month : .weekOfYear, value: by, to: selected)! }
    }
}

private struct CalendarPage: View {
    @Environment(Household.self) private var home
    @Binding var selected: Date
    @Binding var showsMonth: Bool
    @Namespace private var space
    let move: (Int) -> Void
    private let cal = Calendar.current

    @Environment(\.accessibilityReduceMotion) private var still
    @ScaledMetric(relativeTo: .title3) private var line: CGFloat = 46

    /// All the weeks that touch the month. Showing one week folds the others away, so opening the month
    /// unfolds it around the week you were looking at.
    private var days: [Date] {
        let month = cal.dateInterval(of: .month, for: selected)!
        let first = month.start, last = cal.date(byAdding: .day, value: -1, to: month.end)!
        let start = cal.dateInterval(of: .weekOfYear, for: first)!.start
        let count = cal.dateComponents([.day], from: start, to: cal.dateInterval(of: .weekOfYear, for: last)!.end).day!
        return (0..<count).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }

    var body: some View {
        let days = days
        let grid = home.plan(from: days[0], days: days.count)
        let ahead = home.plan(from: selected, days: 15)
        VStack(spacing: 28) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(days.prefix(7), id: \.self) {
                        Text($0, format: .dateTime.weekday(.narrow)).font(.caption.weight(.medium)).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true).padding(.bottom, 4)
                let current = days.firstIndex { cal.isDate($0, inSameDayAs: selected) }! / 7
                ForEach(0..<(days.count / 7), id: \.self) { week in
                    let shown = showsMonth || week == current
                    HStack(spacing: 4) { ForEach(days[(week * 7)..<(week * 7 + 7)], id: \.self) { cell($0, busy: grid[$0]?.isBusy ?? false) } }
                        .frame(height: line)
                        .scaleEffect(shown || still ? 1 : 0.86).blur(radius: shown || still ? 0 : 5).opacity(shown ? 1 : 0)
                        // The nearest weeks go first, like a blind being drawn. Only the look is staggered: heights move together with the card.
                        .animation(.easeOut(duration: 0.28).delay(still || !showsMonth ? 0 : Double(abs(week - current)) * 0.05), value: showsMonth)
                        .frame(height: shown ? (showsMonth ? line + 2 : line + 14) : 0, alignment: week < current ? .bottom : .top)
                        .allowsHitTesting(shown).accessibilityHidden(!shown)
                }
            }
            .clipped()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 26).card()
            .contentShape(.rect)
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { g in
                if abs(g.translation.width) > 60, abs(g.translation.width) > 2 * abs(g.translation.height) { move(g.translation.width < 0 ? 1 : -1) }
            })
            .overlay(alignment: .bottom) {
                HStack(spacing: 8) {
                    if !cal.isDateInToday(selected) {
                        handle("Today", "arrow.uturn.left") { selected = cal.startOfDay(for: .now) }.transition(.blurReplace)
                    }
                    handle(showsMonth ? "Show week" : "Show month", "chevron.down", flipped: showsMonth) { showsMonth.toggle() }
                }
                .offset(y: 18)
            }
            .padding(.bottom, 14)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: showsMonth)
            // The selected day first, then the next days that have something planned.
            ForEach([selected] + ahead.keys.sorted().filter { $0 != selected }, id: \.self) { dayPanel($0, ahead[$0] ?? .init()) }
        }
    }

    /// Hangs from the calendar's edge and changes it in place.
    private func handle(_ title: LocalizedStringKey, _ symbol: String, flipped: Bool = false, _ change: @escaping () -> Void) -> some View {
        Button { withAnimation(.morph, change) } label: {
            Label { Text(title).contentTransition(.numericText()) } icon: { Image(systemName: symbol).rotationEffect(.degrees(flipped ? 180 : 0)) }.font(.footnote.weight(.semibold)).foregroundStyle(Color.inkSoft)
                .padding(.horizontal, 14).frame(height: 36).background(Color.surface, in: .capsule).overlay { Capsule().strokeBorder(Color.hairline) }
                .frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.press).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func cell(_ d: Date, busy: Bool) -> some View {
        let on = cal.isDate(d, inSameDayAs: selected)
        let outside = showsMonth && !cal.isDate(d, equalTo: selected, toGranularity: .month)
        return Button { withAnimation(.morph) { selected = d } } label: {
            VStack(spacing: 4) {
                Text(d, format: .dateTime.day()).font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(on ? Color.onInk : cal.isDateInToday(d) ? Color.accent : outside ? Color.inkSoft : Color.ink)
                Circle().fill(on ? Color.onInk : Hue.orange).frame(width: 5).opacity(busy ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if on { RoundedRectangle(cornerRadius: 18).fill(Color.ink).matchedGeometryEffect(id: "day", in: space) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(d, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(busy ? Text("Something planned") : Text(verbatim: ""))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func dayPanel(_ d: Date, _ plan: Household.DayPlan) -> some View {
        let sameMonth = cal.isDate(d, equalTo: selected, toGranularity: .month)
        let format = Date.FormatStyle.dateTime.weekday(.wide).day()
        let title: LocalizedStringKey = cal.isDateInToday(d) ? "Today" : cal.isDateInTomorrow(d) ? "Tomorrow"
            : "\(d.formatted(sameMonth ? format : format.month(.wide)).capitalizedFirst)"
        return Panel(title) {
            if plan.isEmpty { EmptyRow("Nothing planned", add: .event) }
            Divided {
                ForEach(plan.occurrences) { EventRow(occurrence: $0, day: d) }
                ForEach(plan.chores) { ChoreRow(chore: $0) }
                ForEach(plan.bills) { BillRow(bill: $0) }
            }
        }
    }
}

private struct TasksPage: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @SceneStorage("onlyMine") private var onlyMine = false
    private let cal = Calendar.current

    var body: some View {
        let chores = home.chores.filter { !onlyMine || $0.memberId == nil || $0.memberId == home.me?.id }
        let open = chores.filter { !$0.isDone }.sorted { ($0.dueOn?.date ?? .distantFuture, $0.createdAt) < ($1.dueOn?.date ?? .distantFuture, $1.createdAt) }
        let today = cal.startOfDay(for: .now), week = cal.date(byAdding: .day, value: 7, to: today)!, recent = cal.date(byAdding: .day, value: -7, to: today)!
        let dated = open.filter { $0.dueOn != nil }
        VStack(spacing: 28) {
            if home.members.count > 1 {
                HStack(spacing: 8) {
                    Chip(label: Text("Everyone"), symbol: "person.2", on: !onlyMine, onPage: true) { withAnimation(.morph) { onlyMine = false } }
                    Chip(label: Text("For me"), symbol: "person", on: onlyMine, onPage: true) { withAnimation(.morph) { onlyMine = true } }
                    Spacer(minLength: 0)
                }
            }
            if open.isEmpty {
                EmptyState(symbol: "checklist", tint: AddKind.chore.tint, others: [("leaf.fill", Hue.aqua), ("washer.fill", Hue.violet)],
                           title: Text("Nothing to do"), text: "Share out the bins, the plants and everything else at home.",
                           button: home.role.canEdit ? "Add a task" : nil) { navigator.editing = .add(.chore) }
            }
            section("Late", dated.filter { $0.isLate() })
            section("Today", dated.filter { $0.isDue(on: .now) }, showsDay: false)
            section("Next 7 days", dated.filter { !$0.isLate() && !$0.isDue(on: .now) && $0.dueOn!.date < week })
            section("Later", dated.filter { $0.dueOn!.date >= week })
            section("Any time", open.filter { $0.dueOn == nil })
            section("Done", chores.filter { ($0.doneAt ?? .distantPast) >= recent }.sorted { $0.doneAt! > $1.doneAt! })
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ chores: [Chore], showsDay: Bool = true) -> some View {
        if !chores.isEmpty {
            Panel(title) {
                ForEach(chores) { chore in
                    ChoreRow(chore: chore, showsDay: showsDay)
                    if chore.id != chores.last?.id { RowDivider(inset: 72) }
                }
            }
        }
    }
}

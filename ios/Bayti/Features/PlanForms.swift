import SwiftUI

struct EventForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    private var occurrence: Occurrence?
    @State private var name = ""
    @State private var allDay = false
    @State private var start: Date
    @State private var end: Date?
    @State private var repeats: Repeat?
    @State private var until: Date?
    @State private var place = ""
    @State private var memberId: UUID?
    @State private var note = ""
    @FocusState private var focused: Bool

    /// A new event starts at the next full hour.
    init(on day: Date) {
        let cal = Calendar.current
        let next = cal.dateInterval(of: .hour, for: .now)!.end
        let hour = cal.isDateInToday(next) ? cal.component(.hour, from: next) : 9
        _start = State(initialValue: cal.isDateInToday(day) ? next : cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day)
    }

    init(editing o: Occurrence) {
        occurrence = o
        _name = State(initialValue: o.event.title)
        _allDay = State(initialValue: o.event.allDay)
        _start = State(initialValue: o.start)
        _end = State(initialValue: o.end)
        _repeats = State(initialValue: o.event.repeating)
        _until = State(initialValue: o.event.repeatUntil?.date)
        _place = State(initialValue: o.event.place)
        _memberId = State(initialValue: o.event.memberId)
        _note = State(initialValue: o.event.note)
    }

    private var parts: DatePickerComponents { allDay ? .date : [.date, .hourAndMinute] }

    var body: some View {
        FormPage(canSave: !name.clipped(200).isEmpty, save: save) {
            TitleField(prompt: "What's happening?", text: $name).focused($focused)
            FormCard {
                Toggle("All day", isOn: $allDay.animation(.morph)).frame(minHeight: 54)
                Divider()
                DatePicker("Starts", selection: $start, displayedComponents: parts).frame(minHeight: 54)
                    .onChange(of: start) { old, new in
                        // Moving the start keeps the length.
                        end = end?.addingTimeInterval(new.timeIntervalSince(old))
                    }
                Divider()
                OptionalDateRow(title: "Ends", date: $end, from: start,
                                suggestion: allDay ? Calendar.current.date(byAdding: .day, value: 1, to: start)! : start.addingTimeInterval(3600), parts: parts)
                Divider()
                RepeatPicker(selection: $repeats.animation(.morph))
                if repeats != nil {
                    Divider()
                    OptionalDateRow(title: "Stops repeating", date: $until, from: start, suggestion: Calendar.current.date(byAdding: .month, value: 3, to: start)!)
                }
            }
            FormCard {
                WhoPicker(selection: $memberId)
                Divider()
                TextField("Place", text: $place).frame(minHeight: 54)
                Divider()
                TextField("Details", text: $note, axis: .vertical).lineLimit(1...6).padding(.vertical, 16)
            }
            if occurrence?.event.repeating != nil {
                Text("Changes apply to every time it repeats.").font(.footnote).foregroundStyle(Color.inkSoft)
            }
        }
        .onAppear { focused = occurrence == nil }
    }

    private func save() {
        let cal = Calendar.current
        func noon(_ d: Date) -> Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d }
        let from = allDay ? noon(start) : start
        let to = end.map { max(from, allDay ? noon($0) : $0) }

        var e = occurrence?.event ?? Event(householdId: home.info.id, title: "", startsAt: from)
        if let occurrence, e.repeating != nil {
            // The form shows one time out of a series: move the whole series by as much as this one moved.
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: occurrence.start), to: cal.startOfDay(for: from)).day ?? 0
            let time = cal.dateComponents([.hour, .minute], from: from)
            let first = cal.date(byAdding: .day, value: days, to: e.startsAt)!
            e.startsAt = cal.date(bySettingHour: time.hour!, minute: time.minute!, second: 0, of: first) ?? first
            if days != 0 { e.skips = e.skips.map { Day(cal.date(byAdding: .day, value: days, to: $0.date)!) } }
        } else {
            e.startsAt = from
        }
        e.endsAt = to.map { e.startsAt.addingTimeInterval($0.timeIntervalSince(from)) }
        e.title = name.clipped(200)
        e.allDay = allDay
        e.repeats = repeats?.rawValue
        e.repeatUntil = repeats == nil ? nil : until.map(Day.init)
        if repeats == nil { e.skips = [] }
        e.place = place.clipped(200)
        e.memberId = memberId
        e.note = note.clipped(2000)
        withAnimation(.morph) { home.save(e) }
        dismiss()
    }
}

struct ChoreForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    private var existing: Chore?
    private let day: Date
    @State private var name = ""
    @State private var due: Date?
    @State private var repeats: Repeat?
    @State private var memberId: UUID?
    @State private var note = ""
    @FocusState private var focused: Bool

    init(on day: Date) {
        self.day = day
        _due = State(initialValue: day)
    }
    init(editing c: Chore) {
        existing = c
        day = .now
        _name = State(initialValue: c.title)
        _due = State(initialValue: c.dueOn?.date)
        _repeats = State(initialValue: c.repeating)
        _memberId = State(initialValue: c.memberId)
        _note = State(initialValue: c.note)
    }

    var body: some View {
        FormPage(canSave: !name.clipped(200).isEmpty, save: save) {
            TitleField(prompt: "What needs doing?", text: $name).focused($focused)
            FormCard {
                OptionalDateRow(title: "Due", date: $due, suggestion: day)
                if due != nil {
                    Divider()
                    RepeatPicker(selection: $repeats)
                }
                Divider()
                WhoPicker(selection: $memberId)
                Divider()
                TextField("Details", text: $note, axis: .vertical).lineLimit(1...6).padding(.vertical, 16)
            }
        }
        .onAppear { focused = existing == nil }
    }

    private func save() {
        var c = existing ?? Chore(householdId: home.info.id, title: "")
        let moved = due.map { !c.isDue(on: $0) } ?? true
        c.title = name.clipped(200)
        c.dueOn = due.map(Day.init)
        c.repeats = due == nil ? nil : repeats?.rawValue
        if c.repeating == nil { c.repeatDay = nil }
        else if moved || c.repeatDay == nil { c.repeatDay = due.map { Calendar.current.component(.day, from: $0) } }
        c.memberId = memberId
        c.note = note.clipped(2000)
        withAnimation(.morph) { home.save(c) }
        dismiss()
    }
}

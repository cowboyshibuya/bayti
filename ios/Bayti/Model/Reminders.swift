import BackgroundTasks
import SwiftUI
import UserNotifications

/// Notifications for bills, events and tasks. They're planned from the phone's own copy, so they
/// arrive offline too, and planned again whenever something changes here or arrives from someone else.
@Observable
final class Reminders {
    struct Settings: Codable, Equatable {
        var bills = true
        var events = true
        var chores = true
        var documents = true
        /// When bills and tasks are announced, in minutes after midnight.
        var morning = 9 * 60

        init(bills: Bool = true, events: Bool = true, chores: Bool = true) { self.bills = bills; self.events = events; self.chores = chores }
        /// Settings saved by an older version keep their choices; anything new starts on.
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bills = try c.decodeIfPresent(Bool.self, forKey: .bills) ?? true
            events = try c.decodeIfPresent(Bool.self, forKey: .events) ?? true
            chores = try c.decodeIfPresent(Bool.self, forKey: .chores) ?? true
            documents = try c.decodeIfPresent(Bool.self, forKey: .documents) ?? true
            morning = try c.decodeIfPresent(Int.self, forKey: .morning) ?? 9 * 60
        }
    }

    struct Reminder: Equatable {
        let id: String
        let title: String
        let body: String
        let date: Date
        let tab: AppTab
    }

    private(set) var status = UNAuthorizationStatus.notDetermined
    var settings: Settings { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "reminders") } }
    private var declinedOffer: Bool { didSet { UserDefaults.standard.set(declinedOffer, forKey: "remindersDeclined") } }
    var isOn: Bool { status == .authorized || status == .provisional }

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var scheduling: Task<Void, Never>?

    init() {
        settings = UserDefaults.standard.data(forKey: "reminders").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        declinedOffer = UserDefaults.standard.bool(forKey: "remindersDeclined")
    }

    // MARK: Permission

    /// Only offered once there is something to be reminded of.
    func shouldOffer(_ home: Household) -> Bool {
        status == .notDetermined && !declinedOffer && !(home.bills.isEmpty && home.events.isEmpty && home.chores.isEmpty)
    }
    func declineOffer() { declinedOffer = true }

    func refreshStatus() async { status = await center.notificationSettings().authorizationStatus }
    func turnOn() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refreshStatus()
    }

    // MARK: Planning

    /// What this person should hear about from now on, soonest first.
    static func plan(for home: Household, settings: Settings, now: Date = .now) -> [Reminder] {
        let cal = Calendar.current
        func morning(_ day: Date, _ offset: Int = 0) -> Date {
            let d = cal.date(byAdding: .day, value: offset, to: day)!
            return cal.date(bySettingHour: settings.morning / 60, minute: settings.morning % 60, second: 0, of: d) ?? d
        }
        func isForMe(_ member: UUID?) -> Bool { member == nil || member == home.me?.id }
        var out: [Reminder] = []

        if settings.bills, home.role.canEditMoney {
            for bill in home.unpaidBills {
                let amount = home.money(bill.amount)
                out.append(Reminder(id: "bill-soon-\(bill.id)", title: bill.name, body: String(localized: "\(amount) due tomorrow"),
                                    date: morning(bill.dueOn.date, -1), tab: .money))
                out.append(Reminder(id: "bill-due-\(bill.id)", title: bill.name, body: String(localized: "\(amount) due today"),
                                    date: morning(bill.dueOn.date), tab: .money))
            }
        }
        if settings.events {
            // Two months ahead is plenty: this is planned again long before.
            let ahead = DateInterval(start: cal.startOfDay(for: now), duration: 60 * 86400)
            for event in home.events where isForMe(event.memberId) {
                for o in event.occurrences(in: ahead) {
                    if event.allDay {
                        out.append(Reminder(id: "event-\(o.id)", title: event.title,
                                            body: event.place.isEmpty ? String(localized: "Today") : String(localized: "Today, \(event.place)"),
                                            date: morning(o.start), tab: .plan))
                    } else {
                        let time = o.start.formatted(date: .omitted, time: .shortened)
                        out.append(Reminder(id: "event-\(o.id)", title: event.title,
                                            body: event.place.isEmpty ? String(localized: "At \(time)") : String(localized: "At \(time), \(event.place)"),
                                            date: o.start.addingTimeInterval(-3600), tab: .plan))
                    }
                }
            }
        }
        if settings.chores {
            // One message for the day, however many tasks there are.
            let days = Dictionary(grouping: home.chores.filter { !$0.isDone && $0.dueOn != nil && isForMe($0.memberId) }) { cal.startOfDay(for: $0.dueOn!.date) }
            for (day, chores) in days {
                out.append(Reminder(id: "chores-\(Int(day.timeIntervalSince1970))", title: String(localized: "\(chores.count) tasks today"),
                                    body: chores.map(\.title).formatted(.list(type: .and)), date: morning(day), tab: .home))
            }
        }
        if settings.documents, home.role.canEditMoney {
            for document in home.documents {
                guard let expiry = document.expiresOn?.date else { continue }
                let day = expiry.formatted(.dateTime.day().month(.wide))
                out.append(Reminder(id: "document-\(document.id)", title: document.title, body: String(localized: "Expires on \(day)"),
                                    date: morning(expiry, -30), tab: .household))
            }
        }
        // iOS keeps at most 64 waiting notifications.
        return Array(out.filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(60))
    }

    func schedule(_ plan: [Reminder]) {
        let previous = scheduling
        scheduling = Task { [center, isOn] in
            await previous?.value
            center.removeAllPendingNotificationRequests()
            guard isOn else { return }
            for r in plan {
                let content = UNMutableNotificationContent()
                content.title = r.title
                content.body = r.body
                content.sound = .default
                content.userInfo = ["tab": r.tab.rawValue]
                let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: r.date)
                try? await center.add(UNNotificationRequest(identifier: r.id, content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    func finishScheduling() async { await scheduling?.value }

    func clear() {
        schedule([])
        center.removeAllDeliveredNotifications()
    }

    // MARK: Background refresh

    nonisolated static let refreshTask = "com.cowboyshibuya.bayti.refresh"
    /// Asks iOS to wake the app now and then, so reminders cover what others added. iOS decides when.
    static func requestRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = .now.addingTimeInterval(2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Shows reminders while the app is open, and opens the right tab when one is tapped.
final class NotificationTaps: NSObject, UNUserNotificationCenterDelegate {
    private let navigator: Navigator
    init(navigator: Navigator) { self.navigator = navigator }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let tab = (response.notification.request.content.userInfo["tab"] as? String).flatMap(AppTab.init) else { return }
        await open(tab)
    }
    private func open(_ tab: AppTab) {
        navigator.editing = nil
        navigator.tab = tab
    }
}

struct ReminderOffer: View {
    @Environment(Reminders.self) private var reminders
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Want a reminder?", systemImage: "bell").font(.headline).foregroundStyle(Color.ink)
                Text("Before bills are due and events start, and in the morning for your tasks.")
                    .font(.subheadline).foregroundStyle(Color.ink)
            }
            HStack(spacing: 8) {
                Button { Task { await reminders.turnOn() } } label: {
                    Text("Turn on").foregroundStyle(Color.onInk).padding(.horizontal, 18).frame(minHeight: 44).background(Color.ink, in: .capsule)
                }
                Button { withAnimation(.snappy) { reminders.declineOffer() } } label: {
                    Text("Not now").foregroundStyle(Color.ink).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect)
                }
            }
            .buttonStyle(.press).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Color.accentWash, in: .rect(cornerRadius: 26))
    }
}

/// In household settings, but only for this phone.
struct ReminderSettings: View {
    @Environment(Reminders.self) private var reminders
    @Environment(Household.self) private var home
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var reminders = reminders
        Panel("Reminders on this phone") {
            VStack(spacing: 0) {
                if reminders.isOn {
                    if home.role.canEditMoney { line { Toggle("Bills", isOn: $reminders.settings.bills) }; RowDivider(inset: 0) }
                    line { Toggle("Events", isOn: $reminders.settings.events) }; RowDivider(inset: 0)
                    line { Toggle("Tasks", isOn: $reminders.settings.chores) }; RowDivider(inset: 0)
                    if home.role.canEditMoney { line { Toggle("Documents that expire", isOn: $reminders.settings.documents) }; RowDivider(inset: 0) }
                    line { DatePicker("Morning reminders at", selection: morning, displayedComponents: .hourAndMinute) }
                } else {
                    BigButton(title: reminders.status == .denied ? "Turn on in Settings" : "Turn on reminders", kind: .quiet) {
                        if reminders.status == .denied { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) } else { Task { await reminders.turnOn() } }
                    }
                    .padding(.vertical, 16)
                }
            }
            .foregroundStyle(Color.ink).tint(Color.positive).padding(.horizontal, 18)
        }
        if reminders.isOn {
            Text("Bills the day before and on the day, events an hour before, tasks in the morning, documents a month before they expire.")
                .font(.footnote).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.top, -18)
        }
    }

    private func line(_ content: () -> some View) -> some View { content().padding(.vertical, 6).frame(minHeight: 56) }

    private var morning: Binding<Date> {
        .init {
            Calendar.current.date(bySettingHour: reminders.settings.morning / 60, minute: reminders.settings.morning % 60, second: 0, of: .now) ?? .now
        } set: {
            let p = Calendar.current.dateComponents([.hour, .minute], from: $0)
            reminders.settings.morning = p.hour! * 60 + p.minute!
        }
    }
}

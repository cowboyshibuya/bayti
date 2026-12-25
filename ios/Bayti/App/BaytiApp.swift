import SwiftUI
import UserNotifications

@main
struct BaytiApp: App {
    private let app = AppModel.shared
    private let navigator = Navigator.shared
    private let taps: NotificationTaps

    init() {
        // Must be in place before launch finishes, or the tap that opened the app is missed.
        taps = NotificationTaps(navigator: navigator)
        UNUserNotificationCenter.current().delegate = taps
    }

    var body: some Scene {
        WindowGroup {
            PhaseView().environment(app).environment(app.reminders).environment(navigator)
                .tint(.accent).fontDesign(.rounded)
                .onOpenURL { navigator.open($0) }
        }
        .backgroundTask(.appRefresh(Reminders.refreshTask)) { await app.refreshInBackground() }
    }
}

struct PhaseView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            // Stays put while the pages cross-fade above it.
            Glow()
            content.transition(.blurReplace)
        }
            .animation(.smooth(duration: 0.55), value: step)
            .task { await app.reminders.refreshStatus(); await app.start() }
            .onChange(of: scenePhase) {
                if scenePhase == .background { Reminders.requestRefresh() }
                guard scenePhase == .active else { return }
                Task { await app.reminders.refreshStatus() }
                app.publish()
                if case .ready(_, let sync) = app.phase { Task { await sync.sync() } }
            }
    }

    private var step: Int {
        switch app.phase { case .loading: 0; case .signedOut: 1; case .noHousehold: 2; case .unreachable: 3; case .ready: 4 }
    }

    @ViewBuilder private var content: some View {
        switch app.phase {
        case .loading:
            BaytiMark(size: 84).phaseAnimator([1, 0.92]) { $0.scaleEffect($1) } animation: { _ in .easeInOut(duration: 0.9) }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Glow())
                .accessibilityElement().accessibilityLabel("Opening Bayti")
        case .signedOut: WelcomeView()
        case .noHousehold: OnboardingView()
        case .unreachable:
            Landing(title: "Can't reach Bayti", text: "Check your connection to open your home for the first time.") {
                BigButton(title: "Try again") { Task { await app.findHousehold() } }
            }
        case .ready(let household, let sync):
            RootView().environment(household).environment(sync).id(household.info.id)
        }
    }
}

/// The raw values are in widget links and in reminders already scheduled on phones, so they stay
/// what they were when the tabs were called Today and Home.
enum AppTab: String { case home = "today", plan, money, household = "home" }

struct RootView: View {
    @Environment(Household.self) private var home
    @Environment(SyncEngine.self) private var sync
    @Environment(Navigator.self) private var navigator
    @Environment(Reminders.self) private var reminders

    var body: some View {
        @Bindable var navigator = navigator
        ZStack {
            TabView(selection: $navigator.tab) {
                Tab(value: AppTab.home) { page { TodayView() } }
                Tab(value: AppTab.plan) { page { PlanView() } }
                Tab(value: AppTab.money) { page { MoneyView() } }
                Tab(value: AppTab.household) { page { HouseholdView() } }
            }
            VStack(spacing: 0) { Spacer(minLength: 0); TabBar() }.ignoresSafeArea(.keyboard)
        }
        .tray($navigator.editing) { EditSheet(editing: $0) }
        .overlay(alignment: .top) { UndoBanner().padding(.top, 4) }
        .onChange(of: Reminders.plan(for: home, settings: reminders.settings), initial: true) { _, plan in reminders.schedule(plan) }
        .onChange(of: reminders.isOn) { reminders.schedule(Reminders.plan(for: home, settings: reminders.settings)) }
        .alert("A change wasn't saved", isPresented: .init(get: { sync.refusedChange }, set: { sync.refusedChange = $0 })) {} message: {
            Text("Your role may have changed. Bayti went back to the shared version.")
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        content().environment(\.tabBarHeight, TabBar.height).toolbarVisibility(.hidden, for: .tabBar)
    }
}

extension EnvironmentValues {
    /// Set on the pages of the tab bar, and zero in sheets.
    @Entry var tabBarHeight: CGFloat = 0
}

private struct AboveTabBar: ViewModifier {
    @Environment(\.tabBarHeight) private var height
    func body(content: Content) -> some View { content.safeAreaPadding(.bottom, height) }
}

extension View {
    /// Keeps the end of a page clear of the tab bar. Set on each page, because a navigation stack doesn't pass it down.
    func aboveTabBar() -> some View { modifier(AboveTabBar()) }
}

/// Four places and one round button that adds anything.
struct TabBar: View {
    static let height: CGFloat = 66
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator

    var body: some View {
        HStack(spacing: 0) {
            tab(.home, "tab.home", "house")
            tab(.plan, "Plan", "calendar")
            tab(.money, "Money", "creditcard")
            tab(.household, "Household", "person.2")
            if home.role.canEdit {
                Button { navigator.editing = .menu } label: {
                    Image(systemName: "plus").font(.system(size: 21, weight: .bold)).foregroundStyle(Color.onInk)
                        .frame(width: 52, height: 52).background(Color.ink, in: .circle)
                }
                .buttonStyle(.press).accessibilityLabel("Add")
                .padding(.leading, 10)
            }
        }
        .padding(.horizontal, 14).frame(height: Self.height)
        .background { Color.page.ignoresSafeArea() }
        .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
        .sensoryFeedback(.selection, trigger: navigator.tab)
    }

    private func tab(_ tab: AppTab, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        let on = navigator.tab == tab
        return Button { hideKeyboard(); navigator.tab = tab } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).symbolVariant(on ? .fill : .none).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                    .symbolEffect(.bounce, value: on)
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? Color.ink : Color.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

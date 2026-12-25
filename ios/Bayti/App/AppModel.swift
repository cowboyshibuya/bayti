import Foundation
import Supabase
import WidgetKit

/// Who is signed in, and which household is open.
@Observable
final class AppModel {
    /// Widgets and Siri can start the app without any screen, so this can't belong to one.
    static let shared = AppModel()

    enum Phase {
        case loading
        case signedOut
        case noHousehold
        case unreachable
        case ready(Household, SyncEngine)
    }

    enum Problem: LocalizedError {
        case offline, wrongPassword, emailTaken, badEmail, weakPassword, tooMany, invalidInvite, lastAdmin, adminsOnly, notOpen, notAllowed, other

        var errorDescription: String? {
            switch self {
            case .offline: String(localized: "Bayti can't be reached. Check your connection and try again.")
            case .wrongPassword: String(localized: "That email and password don't match. Check them and try again.")
            case .emailTaken: String(localized: "This email already has an account. Sign in instead.")
            case .badEmail: String(localized: "That email address doesn't look right.")
            case .weakPassword: String(localized: "Choose a longer or less common password.")
            case .tooMany: String(localized: "Too many tries. Wait a minute, then try again.")
            case .invalidInvite: String(localized: "This invite code isn't valid. It may have been used or expired after 7 days.")
            case .lastAdmin: String(localized: "A home needs at least one admin. Make someone else an admin first.")
            case .adminsOnly: String(localized: "Only an admin can do that.")
            case .notOpen: String(localized: "Open Bayti and sign in first.")
            case .notAllowed: String(localized: "You can't change this. Ask an admin of your home.")
            case .other: String(localized: "Something went wrong. Please try again.")
            }
        }

        init(_ error: any Error) {
            switch error {
            case let p as Problem: self = p
            case is URLError: self = .offline
            case let e as PostgrestError:
                self = switch e.message {
                case "invalid_code": .invalidInvite
                case "last_admin": .lastAdmin
                case "admins_only": .adminsOnly
                default: .other
                }
            case let e as AuthError:
                self = switch e.errorCode {
                case .invalidCredentials: .wrongPassword
                case .userAlreadyExists, .emailExists: .emailTaken
                case .validationFailed, ErrorCode("email_address_invalid"): .badEmail
                case .weakPassword: .weakPassword
                case .overEmailSendRateLimit, .overRequestRateLimit: .tooMany
                default: .other
                }
            default: self = .other
            }
        }
    }

    private(set) var phase = Phase.loading
    let reminders = Reminders()
    @ObservationIgnored let client: SupabaseClient
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private var publishing: Task<Void, Never>?

    init() {
        let info = Bundle.main
        guard let url = (info.object(forInfoDictionaryKey: "SUPABASE_URL") as? String).flatMap(URL.init(string:)),
              let key = info.object(forInfoDictionaryKey: "SUPABASE_KEY") as? String, !key.isEmpty
        else { fatalError("Set SUPABASE_URL and SUPABASE_KEY in Config/") }
        client = SupabaseClient(supabaseURL: url, supabaseKey: key,
                                options: .init(auth: .init(emitLocalSessionAsInitialSession: true),
                                               global: .init(session: Self.network())))
        do { store = try LocalStore.onDisk() } catch { fatalError("Could not open the local store: \(error)") }
    }

    static func network() -> URLSession {
        let network = URLSessionConfiguration.default
        // Give up on a stalled connection quickly; sync tries again by itself.
        network.timeoutIntervalForRequest = 15
        // The system's cache would keep readable copies of documents after they're deleted or after signing out.
        network.urlCache = nil
        return URLSession(configuration: network)
    }

    /// Opens straight from the phone's copy when there is one, so the app starts offline.
    func start() async {
        if savedHome() != nil { return }
        guard client.auth.currentUser != nil else {
            unpublish()
            return phase = .signedOut
        }
        phase = .loading
        await findHousehold()
    }

    /// The home as this phone knows it, opened if needed. Never waits for the network.
    @discardableResult func savedHome() -> Household? {
        if case .ready(let home, _) = phase { return home }
        guard let user = client.auth.currentUser, store.userId == user.id, let info = store.household else { return nil }
        open(info, user.id)
        if case .ready(let home, _) = phase { return home }
        return nil
    }

    // MARK: Signing in

    func signUp(email: String, password: String) async throws {
        do { guard try await client.auth.signUp(email: email, password: password).session != nil else { throw Problem.other } }
        catch { throw Problem(error) }
        await start()
    }

    func signIn(email: String, password: String) async throws {
        do { try await client.auth.signIn(email: email, password: password) } catch { throw Problem(error) }
        await start()
    }

    static let shortestPassword = 8

    #if DEBUG
    /// The account `supabase/seed.sql` makes. It only exists on the local server.
    static let testAccount = (email: "test@bayti.test", password: "bayti-local-test")
    let isLocal = (Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String)?.contains("127.0.0.1") ?? false
    #endif

    func signOut() async {
        close()
        // Local first: signing out must work offline too.
        try? await client.auth.signOut(scope: .local)
        try? store.wipe()
        reminders.clear()
        unpublish()
        phase = .signedOut
    }

    // MARK: Household

    func createHousehold(named name: String, me: String) async throws {
        try await enter("create_household", ["household_name": name, "my_name": me])
    }

    func joinHousehold(code: String, me: String) async throws {
        try await enter("join_household", ["invite_code": code, "my_name": me])
    }

    private func enter(_ function: String, _ params: [String: String]) async throws {
        do { try await client.rpc(function, params: params).execute() } catch { throw Problem(error) }
        await findHousehold()
    }

    func findHousehold() async {
        guard let user = client.auth.currentUser else { return phase = .signedOut }
        struct Membership: Decodable { let households: HouseholdInfo }
        do {
            let data = try await client.from("members").select("households(id,name,currency,budget_cents,rev)")
                .eq("user_id", value: user.id).is("deleted_at", value: nil).order("created_at").limit(1).execute().data
            guard let info = try RowCoder.decode([Membership].self, from: data).first?.households else {
                return phase = .noHousehold
            }
            try store.wipe()
            store.userId = user.id
            store.household = info
            open(info, user.id)
        } catch {
            phase = .unreachable
        }
    }

    func invite(as role: Role) async throws -> String {
        struct Invite: Decodable { let code: String }
        guard case .ready(let home, _) = phase else { throw Problem.other }
        do {
            let rows: [Invite] = try await client.rpc("create_invite", params: ["household": home.info.id.uuidString, "invite_role": role.rawValue]).execute().value
            guard let code = rows.first?.code else { throw Problem.other }
            return code
        } catch { throw Problem(error) }
    }

    func setRole(_ role: Role, of member: Member) async throws {
        try await change { try await self.client.rpc("set_member_role", params: ["member": member.id.uuidString, "new_role": role.rawValue]).execute() }
    }

    func remove(_ member: Member) async throws {
        if case .ready(let home, _) = phase, home.members.count == 1 { try await removeAllFiles(of: home.info.id) }
        try await change { try await self.client.rpc("remove_member", params: ["member": member.id.uuidString]).execute() }
    }

    /// The last person leaving deletes the household; its files have to go first, while they may still be reached.
    private func removeAllFiles(of household: UUID) async throws {
        let bucket = client.storage.from("documents"), folder = household.uuidString.lowercased()
        do {
            while true {
                let files = try await bucket.list(path: folder)
                if files.isEmpty { return }
                guard try await !bucket.remove(paths: files.map { "\(folder)/\($0.name)" }).isEmpty else { throw Problem.other }
            }
        } catch { throw Problem(error) }
    }

    func updateHousehold(name: String, budgetCents: Int?) async throws {
        guard case .ready(let home, _) = phase else { return }
        let values: [String: AnyJSON] = ["name": .string(name), "budget_cents": budgetCents.map { .integer($0) } ?? .null]
        try await change { try await self.client.from("households").update(values).eq("id", value: home.info.id).execute() }
    }

    /// Household settings need a connection; the result comes back through sync.
    private func change(_ work: () async throws -> Void) async throws {
        do { try await work() } catch { throw Problem(error) }
        if case .ready(_, let sync) = phase { await sync.sync() }
    }

    private func open(_ info: HouseholdInfo, _ user: UUID) {
        close()
        let home = Household(store: store, info: info, userId: user)
        let sync = SyncEngine(client: client, household: home) { [weak self] in self?.lostAccess() }
        phase = .ready(home, sync)
        home.onUpdate = { [weak self] in self?.publishSoon() }
        publish()
        sync.start()
    }

    /// Removed from the household, or it was deleted.
    private func lostAccess() {
        close()
        try? store.wipe()
        reminders.clear()
        unpublish()
        phase = .noHousehold
    }

    /// Fetches what others changed and plans reminders again, without the app being opened.
    func refreshInBackground() async {
        Reminders.requestRefresh()
        await reminders.refreshStatus()
        await start()
        guard case .ready(_, let sync) = phase else { return }
        await sync.sync()
        while sync.status == .syncing, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        await catchUp()
    }

    /// Reminders and widgets follow the screens by themselves; without a screen they're brought up to date here.
    private func catchUp() async {
        // Syncing may have ended with access lost.
        guard case .ready(let home, _) = phase else { return }
        publish()
        reminders.schedule(Reminders.plan(for: home, settings: reminders.settings))
        await reminders.finishScheduling()
    }

    // MARK: Widgets and Siri

    /// After a change made from a widget or Siri. iOS may stop the app as soon as this returns, so it gives
    /// the change a moment to reach the server; if it can't, it waits on the phone like any other.
    func finishChange() async {
        await reminders.refreshStatus()
        await catchUp()
        guard case .ready(_, let sync) = phase else { return }
        for _ in 0..<25 where sync.pendingCount > 0 { try? await Task.sleep(for: .milliseconds(200)) }
    }

    /// Hands the widgets what they show. They can't read the app's own files.
    func publish() {
        publishing?.cancel()
        guard case .ready(let home, _) = phase else { return }
        guard Snapshot(home).save() else { return }
        WidgetCenter.shared.reloadAllTimelines()
        // The names Siri knows come from what has been bought.
        BaytiShortcuts.updateAppShortcutParameters()
    }
    /// Several changes in a row, such as a sync, update the widgets once.
    private func publishSoon() {
        publishing?.cancel()
        publishing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.publish() }
        }
    }
    private func unpublish() {
        publishing?.cancel()
        if Snapshot.clear() { WidgetCenter.shared.reloadAllTimelines() }
    }

    private func close() {
        if case .ready(_, let sync) = phase { sync.stop() }
    }
}

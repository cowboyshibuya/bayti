import Foundation
import Supabase
import Testing
@testable import Bayti

/// Several "phones" against the local Supabase. Run `supabase start` first.
struct SyncTests {
    final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
        private let lock = NSLock()
        nonisolated(unsafe) private var values: [String: Data] = [:]
        nonisolated init() {}
        nonisolated func store(key: String, value: Data) { lock.withLock { values[key] = value } }
        nonisolated func retrieve(key: String) -> Data? { lock.withLock { values[key] } }
        nonisolated func remove(key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
    }

    /// One person signed in on one phone.
    final class Phone {
        let client: SupabaseClient
        var home: Household!
        var sync: SyncEngine!
        var lostAccess = false

        init(signedInAs email: String) async throws {
            let info = Bundle.main
            client = SupabaseClient(supabaseURL: URL(string: info.object(forInfoDictionaryKey: "SUPABASE_URL") as! String)!,
                                    supabaseKey: info.object(forInfoDictionaryKey: "SUPABASE_KEY") as! String,
                                    options: .init(auth: .init(storage: MemoryStorage(), emitLocalSessionAsInitialSession: true),
                                                   global: .init(session: AppModel.network())))
            try await client.auth.signUp(email: email, password: "only-for-tests")
        }

        func open(_ id: UUID) throws {
            let info = HouseholdInfo(id: id, name: "", currency: "EUR", budgetCents: nil, rev: 0)
            home = Household(store: try LocalStore(path: ":memory:"), info: info, userId: client.auth.currentUser!.id)
            sync = SyncEngine(client: client, household: home) { [weak self] in self?.lostAccess = true }
        }
    }

    static func person() -> String { "\(UUID().uuidString.lowercased().prefix(12))@bayti.test" }

    /// Ana's home, with a second person who joined with a code.
    static func family(_ role: Role = .adult) async throws -> (Phone, Phone) {
        async let first = Phone(signedInAs: person())
        async let second = Phone(signedInAs: person())
        let (ana, ben) = try await (first, second)
        let id: UUID = try await ana.client.rpc("create_household", params: ["household_name": "Home", "my_name": "Ana"]).execute().value
        struct Invite: Decodable { let code: String }
        let invites: [Invite] = try await ana.client.rpc("create_invite", params: ["household": id.uuidString, "invite_role": role.rawValue]).execute().value
        try await ben.client.rpc("join_household", params: ["invite_code": invites[0].code, "my_name": "Ben"]).execute()
        try ana.open(id); try ben.open(id)
        await ana.sync.sync(); await ben.sync.sync()
        return (ana, ben)
    }

    @Test func signInProblemsAreExplained() async throws {
        let email = Self.person()
        let phone = try await Phone(signedInAs: email)
        func problem(_ work: () async throws -> Void) async -> String? {
            do { try await work(); return nil } catch { return AppModel.Problem(error).errorDescription }
        }
        #expect(await problem { try await phone.client.auth.signIn(email: email, password: "only-for-tests") } == nil)
        #expect(await problem { try await phone.client.auth.signIn(email: email, password: "wrong-password") } == AppModel.Problem.wrongPassword.errorDescription)
        #expect(await problem { try await phone.client.auth.signIn(email: Self.person(), password: "whatever-1") } == AppModel.Problem.wrongPassword.errorDescription)
        #expect(await problem { try await phone.client.auth.signUp(email: email, password: "another-one") } == AppModel.Problem.emailTaken.errorDescription)
        #expect(await problem { try await phone.client.auth.signUp(email: Self.person(), password: "abc") } == AppModel.Problem.weakPassword.errorDescription)
        #expect(await problem { try await phone.client.auth.signUp(email: "nonsense", password: "only-for-tests") } == AppModel.Problem.badEmail.errorDescription)
    }

    @Test func theTestAccountWorks() async throws {
        let client = SupabaseClient(supabaseURL: URL(string: Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as! String)!,
                                    supabaseKey: Bundle.main.object(forInfoDictionaryKey: "SUPABASE_KEY") as! String,
                                    options: .init(auth: .init(storage: MemoryStorage(), emitLocalSessionAsInitialSession: true)))
        try await client.auth.signIn(email: AppModel.testAccount.email, password: AppModel.testAccount.password)
        struct Row: Decodable { let name: String }
        let homes: [Row] = try await client.from("households").select("name").execute().value
        #expect(homes.map(\.name) == ["Test home"])
    }

    @Test func bothPhonesEndUpTheSame() async throws {
        let (ana, ben) = try await Self.family()
        #expect(ben.home.members.map(\.name) == ["Ana", "Ben"])
        #expect(ben.home.info.name == "Home")
        let h = ana.home.info.id

        // Both add things while neither has synced, as if offline.
        ana.home.save(Expense(householdId: h, amountCents: 2350, category: "groceries", note: "Market", spentOn: Day(.now), paidBy: ana.home.me!.id))
        ana.home.save(Event(householdId: h, title: "Dentist", startsAt: .now, memberId: nil))
        ben.home.save(ShoppingItem(householdId: h, name: "Milk"))
        ben.home.save(Bill(householdId: h, name: "EDF", amountCents: 9420, dueOn: Day(.now)))
        ben.home.save(Chore(householdId: h, title: "Bins", dueOn: Day(.now), memberId: ben.home.me!.id))
        #expect(ana.home.store.pendingCount == 2)
        await ana.sync.sync(); await ben.sync.sync(); await ana.sync.sync()

        for phone in [ana, ben] {
            #expect(phone.sync.status == .idle)
            #expect(phone.home.store.pendingCount == 0)
            #expect(phone.home.spent == Decimal(string: "23.5"))
            #expect(phone.home.shopping.map(\.name) == ["Milk"])
            #expect(phone.home.bills.map(\.name) == ["EDF"])
            #expect(phone.home.chores.map(\.title) == ["Bins"])
            #expect(phone.home.events.map(\.title) == ["Dentist"])
        }

        // Paid on one phone, unpaid on the other, then deleted: each step reaches the other side.
        ana.home.toggle(ana.home.bills[0]); await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.bills[0].isPaid)
        ben.home.toggle(ben.home.bills[0]); await ben.sync.sync(); await ana.sync.sync()
        #expect(!ana.home.bills[0].isPaid)
        ana.home.delete(ana.home.bills[0]); await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.bills.isEmpty)
    }

    @Test func payingTheSameRepeatingBillTwiceMakesOneNextBill() async throws {
        let (ana, ben) = try await Self.family()
        ana.home.save(Bill(householdId: ana.home.info.id, name: "Rent", amountCents: 90000, dueOn: Day(.now), repeats: "monthly"))
        await ana.sync.sync(); await ben.sync.sync()
        ana.home.toggle(ana.home.bills[0]); ben.home.toggle(ben.home.bills[0])
        await ana.sync.sync(); await ben.sync.sync(); await ana.sync.sync()
        for phone in [ana, ben] {
            #expect(phone.home.bills.count == 2)
            #expect(phone.home.unpaidBills.count == 1)
            #expect(phone.home.spent == 900)
            #expect(phone.home.bills.first(where: \.isPaid)?.paidBy == ben.home.me!.id)
            #expect(!phone.sync.refusedChange)
        }
    }

    @Test func lastEditToArriveWins() async throws {
        let (ana, ben) = try await Self.family()
        ana.home.save(ShoppingItem(householdId: ana.home.info.id, name: "Milk"))
        await ana.sync.sync(); await ben.sync.sync()
        var a = ana.home.shopping[0], b = ben.home.shopping[0]
        a.name = "Oat milk"; ana.home.save(a)
        b.name = "Goat milk"; ben.home.save(b)
        await ana.sync.sync(); await ben.sync.sync(); await ana.sync.sync()
        #expect(ana.home.shopping.map(\.name) == ["Goat milk"])
        #expect(ben.home.shopping.map(\.name) == ["Goat milk"])
    }

    @Test func manyRowsArePagedAndCannotBeMissed() async throws {
        let (ana, ben) = try await Self.family()
        for i in 0..<1203 { ana.home.save(ShoppingItem(householdId: ana.home.info.id, name: "Item \(i)")) }
        await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.shopping.count == 1203)
    }

    @Test func aRefusedChangeIsUndoneAndTheRestGoesThrough() async throws {
        let (ana, kid) = try await Self.family(.child)
        ana.home.save(Bill(householdId: ana.home.info.id, name: "EDF", amountCents: 9420, dueOn: Day(.now)))
        await ana.sync.sync(); await kid.sync.sync()
        kid.home.toggle(kid.home.bills[0])
        kid.home.save(ShoppingItem(householdId: kid.home.info.id, name: "Sweets"))
        await kid.sync.sync()
        #expect(kid.sync.refusedChange)
        #expect(kid.home.bills.map(\.isPaid) == [false], "the shared version comes back")
        await ana.sync.sync()
        #expect(ana.home.bills.map(\.isPaid) == [false])
        #expect(ana.home.shopping.map(\.name) == ["Sweets"])
    }

    @Test func aRemovedMemberIsShownTheDoor() async throws {
        let (ana, ben) = try await Self.family()
        try await ana.client.rpc("remove_member", params: ["member": ben.home.me!.id.uuidString]).execute()
        await ben.sync.sync()
        #expect(ben.lostAccess)
        await ana.sync.sync()
        #expect(ana.home.members.map(\.name) == ["Ana"])
        #expect(ana.home.allMembers.count == 2, "old expenses still need the name")
    }

    @Test func offlineChangesSurviveAndGoOutLater() async throws {
        let (ana, ben) = try await Self.family()
        let dead = SupabaseClient(supabaseURL: URL(string: "http://127.0.0.1:9")!, supabaseKey: "none",
                                  options: .init(auth: .init(storage: MemoryStorage(), emitLocalSessionAsInitialSession: true)))
        let offline = SyncEngine(client: dead, household: ana.home) { Issue.record("Offline must not look like losing access") }
        ana.home.save(ShoppingItem(householdId: ana.home.info.id, name: "Bread"))
        await offline.sync()
        #expect(offline.status == .waiting)
        #expect(ana.home.store.pendingCount == 1)
        #expect(!offline.refusedChange)
        offline.stop()
        await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.shopping.map(\.name) == ["Bread"])
    }

    @Test func theOtherPhoneUpdatesByItself() async throws {
        let (ana, ben) = try await Self.family()
        ben.sync.start()
        defer { ben.sync.stop() }
        try await Task.sleep(for: .seconds(3)) // let the live connection open
        ana.home.save(ShoppingItem(householdId: ana.home.info.id, name: "Eggs"))
        await ana.sync.sync()
        for _ in 0..<50 where ben.home.shopping.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(ben.home.shopping.map(\.name) == ["Eggs"])
    }
}

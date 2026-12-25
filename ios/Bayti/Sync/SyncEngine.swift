import Foundation
import Network
import Supabase

/// Sends local changes and fetches everyone else's.
///
/// Order matters: confirm access, push, then pull everything after the last revision seen.
/// If two people edit the same item, the last edit to reach the server wins.
@Observable
final class SyncEngine {
    enum Status { case idle, syncing, waiting }

    private(set) var status = Status.idle
    private(set) var pendingCount = 0
    /// Set when the server refused a change, for example after losing editing rights.
    var refusedChange = false

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let household: Household
    @ObservationIgnored private let onAccessLost: () -> Void
    @ObservationIgnored private var store: LocalStore { household.store }
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var transferring = false
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var retry: Task<Void, Never>?

    // Documents come after bills, which they can point to.
    private static let pushed = [Expense.table, Bill.table, Event.table, Chore.table, ShoppingItem.table, Note.table, Document.table]
    private static let pulled = [Member.table] + pushed
    private static let page = 500

    init(client: SupabaseClient, household: Household, onAccessLost: @escaping () -> Void) {
        self.client = client
        self.household = household
        self.onAccessLost = onAccessLost
        pendingCount = household.store.pendingCount
    }

    /// Keeps syncing: on every local change, when another phone changes something, and when the network returns.
    func start() {
        household.onChange = { [weak self] in
            guard let self else { return }
            pendingCount = store.pendingCount
            Task { await self.sync() }
        }
        tasks.append(Task { [weak self] in
            for await path in NWPathMonitor() where path.status == .satisfied { await self?.sync() }
        })
        let channel = client.channel("household-\(household.info.id.uuidString.lowercased())")
        let changes = channel.postgresChange(UpdateAction.self, schema: "public", table: "households",
                                             filter: .eq("id", value: household.info.id))
        tasks.append(Task { [weak self] in
            // Keep trying, so an app opened offline still gets live updates later.
            while !Task.isCancelled {
                do { try await channel.subscribeWithError(); break }
                catch { try? await Task.sleep(for: .seconds(10)) }
            }
            for await _ in changes { await self?.sync() }
        })
    }

    func stop() {
        household.onChange = {}
        tasks.forEach { $0.cancel() }
        tasks = []
        retry?.cancel()
        let client = client
        Task { await client.removeAllChannels() }
    }

    func sync() async {
        await syncRows()
        if status == .idle { await transferFiles() }
    }

    private func syncRows() async {
        if running { again = true; return }
        running = true
        retry?.cancel()
        // Once offline, keep saying so until a sync succeeds; and don't claim to be syncing for long.
        if status == .idle { status = .syncing }
        let slow = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.status = .waiting }
        }
        defer { running = false; slow.cancel(); pendingCount = store.pendingCount }
        do {
            repeat {
                again = false
                try await syncOnce()
            } while again
            slow.cancel()
            status = .idle
        } catch {
            status = .waiting
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { await self?.sync() }
            }
        }
    }

    private func syncOnce() async throws {
        // Throws while offline. Without this, an expired session would look like "permission denied"
        // and good changes would be thrown away.
        _ = try await client.auth.session
        guard try await fetchHousehold() != nil else { return onAccessLost() }
        for table in Self.pushed { try await push(table) }
        guard let head = try await fetchHousehold() else { return onAccessLost() }
        let since = store.cursor
        if head.rev > since {
            for table in Self.pulled { try await pull(table, since: since) }
            try await matchDocuments()
            store.cursor = head.rev
        }
        if head.rev > since || store.household != head {
            store.household = head
            household.reload()
        }
    }

    // MARK: Files

    private func path(_ id: UUID) -> String { "\(household.info.id.uuidString.lowercased())/\(id.uuidString.lowercased()).pdf" }

    /// Separate from syncing rows, so a large scan on a slow connection doesn't hold up a shopping list.
    private func transferFiles() async {
        guard !transferring else { return }
        transferring = true
        defer { transferring = false }
        let bucket = client.storage.from("documents")
        var tried = Set<UUID>(), sent = false, failed = false
        while let id = store.files(to: .upload).first(where: { !tried.contains($0) }) {
            tried.insert(id)
            do {
                try await bucket.upload(path(id), fileURL: store.file(id), options: .init(cacheControl: "0", contentType: "application/pdf"))
                store.finish(.upload, id); sent = true
            } catch let error as StorageError where Self.isAlreadyThere(error) {
                store.finish(.upload, id); sent = true
            } catch let error as StorageError where Self.isRefusal(error) {
                try? store.discardFile(id)
                household.reload()
                refusedChange = true
            } catch { failed = true }
        }
        for id in store.files(to: .remove) {
            do { _ = try await bucket.remove(paths: [path(id)]); store.finish(.remove, id) } catch { failed = true }
        }
        if sent { await syncRows() }
        if failed {
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { await self?.sync() }
            }
        }
        pendingCount = store.pendingCount
    }

    private static func isAlreadyThere(_ e: StorageError) -> Bool { e.statusCode == "409" || e.error == "Duplicate" }
    /// Only clear refusals: anything doubtful is tried again rather than losing someone's scan.
    private static func isRefusal(_ e: StorageError) -> Bool {
        e.message.contains("row-level security") || ["413", "415"].contains(e.statusCode)
    }

    /// The document's file, fetched once and then kept on the phone.
    func file(for document: Document) async throws -> URL {
        if !store.hasFile(document.id) {
            try store.keepFile(document.id, await client.storage.from("documents").download(path: document.path))
        }
        return store.file(document.id)
    }

    private func fetchHousehold() async throws -> HouseholdInfo? {
        let data = try await client.from("households").select("id,name,currency,budget_cents,rev")
            .eq("id", value: household.info.id).execute().data
        return try RowCoder.decode([HouseholdInfo].self, from: data).first
    }

    private func push(_ table: String) async throws {
        var rows = try store.pending(table)
        if table == Document.table {
            // Others only hear about a document once its file is there to open.
            let waiting = Set(store.files(to: .upload).map { $0.uuidString.lowercased() })
            rows.removeAll { waiting.contains($0.id) }
        }
        for start in stride(from: 0, to: rows.count, by: Self.page) {
            let batch = Array(rows[start..<min(start + Self.page, rows.count)])
            do {
                try await send(batch, to: table)
            } catch let error as PostgrestError where Self.isRefusal(error) {
                // One bad row fails the whole batch, so find it and let the others through.
                for row in batch {
                    do { try await send([row], to: table) }
                    catch let error as PostgrestError where Self.isRefusal(error) {
                        try store.discard(table, row)
                        refusedChange = true
                    }
                }
            }
        }
    }

    private func send(_ rows: [LocalStore.Pending], to table: String) async throws {
        let values = try rows.map { try JSONDecoder().decode([String: AnyJSON].self, from: $0.body) }
        try await client.from(table).upsert(values, onConflict: "id", returning: .minimal).execute()
        for row in rows { try store.confirm(table, row) }
    }

    /// Permission denied, or data the database will never accept. Anything else is worth retrying.
    private static func isRefusal(_ error: PostgrestError) -> Bool {
        guard let code = error.code else { return false }
        return code == "42501" || code.hasPrefix("22") || code.hasPrefix("23")
    }

    /// Who can open a document can change without a new version reaching this phone: it may have been
    /// restricted, or someone's role changed. So compare the whole list, and drop or fetch the difference.
    private func matchDocuments() async throws {
        struct Row: Decodable { let id: UUID }
        var visible = Set<String>(), last = "00000000-0000-0000-0000-000000000000"
        while true {
            let rows: [Row] = try await client.from(Document.table).select("id")
                .eq("household_id", value: household.info.id).gt("id", value: last).order("id").limit(Self.page).execute().value
            let ids = rows.map { $0.id.uuidString.lowercased() }
            visible.formUnion(ids)
            guard ids.count == Self.page, let end = ids.last else { break }
            last = end
        }
        let here = store.ids(Document.table)
        try store.forget(Document.table, here.subtracting(visible))
        if !visible.isSubset(of: here) { try await pull(Document.table, since: 0) }
    }

    private func pull(_ table: String, since: Int) async throws {
        var last = since
        while true {
            let data = try await client.from(table).select()
                .eq("household_id", value: household.info.id).gt("rev", value: last)
                .order("rev").limit(Self.page).execute().data
            let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
            try store.apply(table, rows.compactMap { row in
                guard let id = row["id"] as? String else { return nil }
                return (id, try JSONSerialization.data(withJSONObject: row))
            })
            guard rows.count == Self.page, let next = rows.last?["rev"] as? Int else { return }
            last = next
        }
    }
}

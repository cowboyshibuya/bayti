import PDFKit
import Supabase
import Testing
import UIKit
@testable import Bayti

struct DocumentTests {
    let cal = Calendar.current

    /// A page as a camera would deliver it: only pixels.
    static func picture(_ rows: [(String, String)], size: CGSize = CGSize(width: 1654, height: 2339)) -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { c in
            UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 40), .foregroundColor: UIColor.black]
            for (i, row) in rows.enumerated() {
                row.0.draw(at: CGPoint(x: 120, y: 150 + i * 110), withAttributes: style)
                row.1.draw(at: CGPoint(x: 1150, y: 150 + i * 110), withAttributes: style)
            }
        }
    }

    @Test func aPhotographedInvoiceIsUnderstood() async throws {
        let page = Self.picture([("EDF", ""), ("Facture du 12/12/2026", "N° 20261212"), ("Abonnement", "14,20 €"), ("Consommation", "80,00 €"),
                                 ("Total HT", "78,50 €"), ("Total TTC", "94,20 €"), ("Date limite de paiement", "15 janvier 2027")])
        let result = try await DocumentReader.read([page, page])
        #expect(result.pages == 2)
        #expect(result.pdf.count < 1_000_000, "\(result.pdf.count) bytes")
        let facts = DocumentFacts(result.text)
        #expect(facts.title == "EDF", "read: \(result.text)")
        #expect(facts.category == .invoice)
        #expect(facts.amount == Decimal(string: "94.2"))
        #expect(facts.due.map { cal.dateComponents([.year, .month, .day], from: $0) } == DateComponents(year: 2027, month: 1, day: 15))
    }

    @Test func factsFromText() {
        func due(_ s: String) -> String? { DocumentFacts(s).due?.formatted(.iso8601.year().month().day()) }
        #expect(DocumentFacts("Invoice\nSubtotal 1,000.00\nAmount due $1,234.56").amount == Decimal(string: "1234.56"))
        #expect(DocumentFacts("Facture\nNet à payer\n1 234,56 €").amount == Decimal(string: "1234.56"))
        #expect(DocumentFacts("Facture\nTotal TTC : 12.345,00 EUR").amount == 12345)
        #expect(DocumentFacts("Dear Ana,\nit cost 12,50 €").amount == nil, "no guess without a total")
        #expect(due("Échéance : 05/02/2027") == "2027-02-05")
        #expect(due("Due date: January 5, 2027") == "2027-01-05")
        #expect(due("À régler avant le 1er août 2027") == "2027-08-01")
        #expect(due("Due 2027-03-04") == "2027-03-04")
        #expect(due("Payment due 31/02/2027") == nil)
        #expect(DocumentFacts("REPUBLIQUE FRANCAISE\nPASSEPORT").category == .identity)
        #expect(DocumentFacts("Page 1\nVotre fournisseur ENGIE", knownNames: ["Engie"]).title == "Engie")
    }

    @Test func badFilesAreExplained() async {
        await #expect(throws: DocumentReader.Problem.unreadable) { try await DocumentReader.read([Data("hello".utf8)]) }
        await #expect(throws: DocumentReader.Problem.unreadable) { try await DocumentReader.read([Data("%PDF-nonsense".utf8)]) }
    }

    // MARK: Between phones

    static func pdf(_ text: String) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200)).pdfData { $0.beginPage(); text.draw(at: .zero, withAttributes: nil) }
    }

    @Test func aDocumentReachesTheOtherPhoneAndGoesAway() async throws {
        let (ana, ben) = try await SyncTests.family()
        let file = Self.pdf("Lease"), h = ana.home.info.id
        let bill = Bill(householdId: h, name: "Rent", amountCents: 100, dueOn: Day(.now))
        let doc = Document(householdId: h, title: "Lease", category: "contract", content: "landlord", billId: bill.id, addedBy: ana.home.me!.id)
        try ana.home.add(doc, file: file); ana.home.save(bill)
        await ana.sync.sync(); await ben.sync.sync()
        #expect(ana.home.store.pendingCount == 0 && ana.home.store.files(to: .upload).isEmpty && !ana.sync.refusedChange)
        #expect(ben.home.documents.map(\.title) == ["Lease"])
        #expect(ben.home.document(for: ben.home.bills[0])?.id == doc.id)
        #expect(ben.home.documents[0].matches("LAND lease") && !ben.home.documents[0].matches("garage"))
        #expect(!ben.home.store.hasFile(doc.id), "only fetched when opened")
        #expect(try Data(contentsOf: await ben.sync.file(for: ben.home.documents[0])) == file)

        // Renaming doesn't send the file again.
        var renamed = ana.home.documents[0]; renamed.title = "Flat"; ana.home.save(renamed)
        #expect(ana.home.store.files(to: .upload).isEmpty)

        ana.home.delete(ana.home.documents[0])
        await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.documents.isEmpty)
        #expect(!ben.home.store.hasFile(doc.id), "the copy on the other phone goes too")
        await #expect(throws: (any Error).self) { try await ben.client.storage.from("documents").download(path: doc.path) }
    }

    @Test func filesStayInTheFamily() async throws {
        let (ana, kid) = try await SyncTests.family(.child)
        async let someone = SyncTests.Phone(signedInAs: SyncTests.person())
        let doc = Document(householdId: ana.home.info.id, title: "Passport", category: "identity", audience: "everyone")
        try ana.home.add(doc, file: Self.pdf("Passport"))
        await ana.sync.sync(); await kid.sync.sync()
        #expect(try await !Data(contentsOf: kid.sync.file(for: kid.home.documents[0])).isEmpty)
        let stranger = try await someone
        await #expect(throws: (any Error).self) { try await stranger.client.storage.from("documents").download(path: doc.path) }
        await #expect(throws: (any Error).self) { try await URLSession.shared.data(from: stranger.client.storage.from("documents").getPublicURL(path: doc.path)).1.requireOK() }

        // A child's document is refused, undone, and doesn't block anything else.
        try kid.home.add(Document(householdId: kid.home.info.id, title: "Drawing", category: "other"), file: Self.pdf("x"))
        kid.home.save(Note(householdId: kid.home.info.id, content: "Hello"))
        await kid.sync.sync(); await ana.sync.sync()
        #expect(kid.sync.refusedChange && kid.home.documents.map(\.title) == ["Passport"])
        #expect(ana.home.notes.map(\.title) == ["Hello"] && ana.home.documents.count == 1)
    }

    @Test func onlyTheRightPeopleKeepADocument() async throws {
        let (ana, kid) = try await SyncTests.family(.child)
        let h = ana.home.info.id
        func both() async { await ana.sync.sync(); await kid.sync.sync() }
        func titles() -> [String] { kid.home.documents.map(\.title).sorted() }
        try ana.home.add(Document(householdId: h, title: "School", category: "school", audience: "everyone"), file: Self.pdf("School"))
        try ana.home.add(Document(householdId: h, title: "Payslip", category: "other", audience: "chosen"), file: Self.pdf("Payslip"))
        try ana.home.add(Document(householdId: h, title: "Lease", category: "contract"), file: Self.pdf("Lease"))
        await both()
        #expect(titles() == ["School"])
        let school = kid.home.documents[0]
        _ = try await kid.sync.file(for: school)

        // Restricted: the other phone drops the entry and its copy of the file.
        var d = ana.home.documents.first { $0.title == "School" }!
        d.audience = "chosen"; ana.home.save(d); await both()
        #expect(titles().isEmpty && !kid.home.store.hasFile(school.id))
        await #expect(throws: (any Error).self) { try await kid.client.storage.from("documents").download(path: school.path) }

        // Chosen, then a new role: both reach a phone that had already caught up.
        d.viewers = [kid.home.me!.id]; ana.home.save(d); await both()
        #expect(titles() == ["School"])
        try await ana.client.rpc("set_member_role", params: ["member": kid.home.me!.id.uuidString, "new_role": "adult"]).execute()
        await both()
        #expect(titles() == ["Lease", "School"])

        // An adult's edit from an old copy can't widen it again, nor bring back what they lost.
        var stale = kid.home.documents.first { $0.title == "Lease" }!
        d = ana.home.documents.first { $0.title == "Lease" }!
        d.audience = "chosen"; ana.home.save(d); await ana.sync.sync()
        stale.title = "Mine"; stale.audience = "everyone"; kid.home.save(stale); await kid.sync.sync(); await ana.sync.sync()
        #expect(kid.sync.refusedChange && titles() == ["School"])
        #expect(ana.home.documents.first { $0.id == stale.id }?.title == "Lease")
        #expect(ana.home.canChooseAudience(of: d) && !kid.home.canChooseAudience(of: kid.home.documents[0]))
    }

    @Test func accessChoicesSurviveTheForm() {
        var d = Document(householdId: UUID(), title: "x", category: "other")
        #expect(DocumentAccess(d).choice == .adults && !d.isOnlyMine)
        var a = DocumentAccess(); a.choice = .people
        #expect(!a.isComplete)
        a.people = [UUID()]; a.apply(to: &d)
        #expect(DocumentAccess(d) == a && d.audience == "chosen")
        a.choice = .me; a.apply(to: &d)
        #expect(d.isOnlyMine && DocumentAccess(d).choice == .me)
    }

    @Test func aScanMadeOfflineGoesOutLater() async throws {
        let (ana, ben) = try await SyncTests.family()
        let dead = SupabaseClient(supabaseURL: URL(string: "http://127.0.0.1:9")!, supabaseKey: "none",
                                  options: .init(auth: .init(storage: SyncTests.MemoryStorage(), emitLocalSessionAsInitialSession: true)))
        let offline = SyncEngine(client: dead, household: ana.home) {}
        let doc = Document(householdId: ana.home.info.id, title: "Lease", category: "contract")
        try ana.home.add(doc, file: Self.pdf("Lease"))
        await offline.sync(); offline.stop()
        #expect(ana.home.store.files(to: .upload) == [doc.id] && ana.home.store.hasFile(doc.id))
        await ana.sync.sync(); await ben.sync.sync()
        #expect(ben.home.documents.map(\.title) == ["Lease"])
    }

    @Test func notesWrittenAtTheSameTimeAreBothKept() async throws {
        let (ana, ben) = try await SyncTests.family()
        func both() async { await ana.sync.sync(); await ben.sync.sync(); await ana.sync.sync() }
        func texts(_ p: SyncTests.Phone) -> [String] { p.home.notes.map(\.content).sorted() }
        ana.home.write("Packing", in: nil)
        await both()
        // Taking turns is an ordinary edit.
        ben.home.write("Packing: tent", in: ben.home.notes[0]); await both(); await both()
        ana.home.write("Packing: tent, stove", in: ana.home.notes[0]); await both(); await both()
        #expect(texts(ana) == ["Packing: tent, stove"] && texts(ben) == texts(ana))
        // Neither has seen the other's, and Ben saves twice.
        ana.home.write("Ana's list", in: ana.home.notes[0])
        ben.home.write("Ben's", in: ben.home.notes[0]); ben.home.write("Ben's list", in: ben.home.notes[0])
        await both(); await both()
        #expect(texts(ana) == ["Ana's list", "Ben's list"] && texts(ben) == texts(ana))
        // Deleted on one phone while the other was still writing in it.
        let ours = ana.home.notes.first { $0.content == "Ana's list" }!
        ana.home.write("Ana's longer list", in: ours)
        ben.home.delete(ben.home.notes.first { $0.id == ours.id }!)
        await both(); await both()
        #expect(texts(ana).contains("Ana's longer list") && texts(ben) == texts(ana))
        #expect(!ana.sync.refusedChange && !ben.sync.refusedChange)
    }

    @Test func calendarFieldsSurviveTheTrip() async throws {
        let (ana, ben) = try await SyncTests.family()
        let h = ana.home.info.id, start = Date(timeIntervalSince1970: 1_800_000_000)
        ana.home.save(Event(householdId: h, title: "Swim", startsAt: start, endsAt: start.addingTimeInterval(3600), repeats: "weekly",
                            repeatUntil: Day(start.addingTimeInterval(86400 * 60)), skips: [Day(start.addingTimeInterval(86400 * 7))], note: "Towel"))
        ana.home.save(Chore(householdId: h, title: "Shelf"))
        ana.home.save(Note(householdId: h, content: "Wifi\nabc", pinned: true, editedBy: ana.home.me!.id))
        await ana.sync.sync(); await ben.sync.sync()
        #expect(!ana.sync.refusedChange)
        let e = try #require(ben.home.events.first)
        #expect(e.occurrences(in: DateInterval(start: start, duration: 86400 * 365)).count == 8)
        #expect(e.note == "Towel" && ben.home.chores[0].dueOn == nil)
        #expect(ben.home.notes[0].pinned && ben.home.notes[0].preview == "abc")
        var single = e; single.repeats = nil; single.repeatUntil = nil; single.skips = []; single.endsAt = nil
        ben.home.save(single); await ben.sync.sync(); await ana.sync.sync()
        #expect(ana.home.events[0].repeats == nil && ana.home.events[0].skips.isEmpty && ana.home.events[0].endsAt == nil)
    }
}

private extension URLResponse {
    func requireOK() throws { if (self as? HTTPURLResponse)?.statusCode != 200 { throw URLError(.badServerResponse) } }
}

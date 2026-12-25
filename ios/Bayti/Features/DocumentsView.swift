import PDFKit
import PhotosUI
import SwiftUI
import VisionKit

struct DocumentsView: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @State private var query = ""
    @State private var searching = false
    @State private var category: DocumentCategory?

    private var used: [DocumentCategory] { DocumentCategory.allCases.filter { c in home.documents.contains { $0.kind == c } } }
    /// A category that has just been emptied no longer filters.
    private var filter: DocumentCategory? { category.flatMap { used.contains($0) ? $0 : nil } }
    private var documents: [Document] {
        home.documents.filter { (filter == nil || $0.kind == filter) && $0.matches(query) }.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if used.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            Chip(label: Text("All"), symbol: "tray.full", on: filter == nil) { withAnimation(.morph) { category = nil } }
                            ForEach(used) { c in
                                Chip(label: Text(c.label), symbol: c.symbol, on: filter == c) { withAnimation(.morph) { category = c } }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .scrollIndicators(.hidden)
                }
                if !documents.isEmpty {
                    LazyVStack(spacing: 0) {
                        ForEach(documents) { document in
                            NavigationLink { DocumentView(id: document.id) } label: { DocumentRow(document: document) }.buttonStyle(.press)
                                .swipeToDelete(.document(document), if: home.role.canEditMoney)
                            if document.id != documents.last?.id { RowDivider() }
                        }
                    }
                    .card().padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .overlay {
            if home.documents.isEmpty {
                EmptyState(symbol: "folder.fill", tint: AddKind.document.tint,
                           others: [(DocumentCategory.identity.symbol, DocumentCategory.identity.tint), (DocumentCategory.invoice.symbol, DocumentCategory.invoice.tint)],
                           title: Text("No documents yet"), text: "Scan an invoice, a passport or a contract, and find it again by any word in it.",
                           button: home.role.canEditMoney ? "Add a document" : nil) { navigator.editing = .add(.document) }
            } else if documents.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .tapDismissesKeyboard { if query.isEmpty { searching = false } }
        .primaryAction("Add a document", shown: home.role.canEditMoney && !home.documents.isEmpty && !searching) { navigator.editing = .add(.document) }
        .aboveTabBar()
        .background(Glow())
        .navigationTitle("Documents")
        .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always))
    }
}

struct DocumentRow: View {
    let document: Document
    private var detail: Text {
        guard let expiry = document.expiresOn?.date else { return Text(document.createdAt, format: .dateTime.day().month(.wide).year()) }
        let day = expiry.formatted(.dateTime.day().month(.wide).year())
        return expiry < Calendar.current.startOfDay(for: .now) ? Text("Expired on \(day)") : Text("Expires on \(day)")
    }
    private var isUrgent: Bool { document.expiresOn.map { $0.date < .now.addingTimeInterval(31 * 86400) } ?? false }
    var body: some View {
        Row(symbol: document.kind.symbol, tint: document.kind.tint, title: Text(document.title), detail: detail.foregroundStyle(isUrgent ? Color.urgent : Color.inkSoft)) {
            if document.audience != Audience.everyone.rawValue {
                Image(systemName: document.isOnlyMine ? "lock.fill" : "person.2.fill").font(.footnote).foregroundStyle(Color.inkSoft)
                    .accessibilityLabel(document.isOnlyMine ? Text("Private") : Text("Not everyone can open this"))
            }
            Chevron()
        }
        .contentShape(.rect)
    }
}

extension Document { var isOnlyMine: Bool { audience == Audience.chosen.rawValue && viewers.isEmpty } }

/// Shows the PDF, fetching it the first time.
struct DocumentView: View {
    @Environment(Household.self) private var home
    @Environment(SyncEngine.self) private var sync
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    var canEdit = true
    @State private var file: URL?
    @State private var failed = false
    private var document: Document? { home.documents.first { $0.id == id } }

    var body: some View {
        SwiftUI.Group {
            if let file { PDFPages(url: file) }
            else if failed {
                ContentUnavailableView {
                    Label("Not on this phone yet", systemImage: "wifi.slash")
                } description: { Text("Connect to the internet once to open it. After that it stays on this phone.") } actions: {
                    Button("Try again") { Task { await load() } }
                }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .aboveTabBar()
        .background(Glow())
        .navigationTitle(Text(verbatim: document?.title ?? "")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let file, let document { ShareLink(item: SharedPDF(url: file, name: document.title), preview: SharePreview(document.title)) }
            if canEdit, home.role.canEditMoney, let document {
                Button("Edit", systemImage: "pencil") { navigator.editing = .document(document) }
            }
        }
        .task { await load() }
        .onChange(of: document == nil) { if document == nil { dismiss() } }
    }

    private func load() async {
        guard let document else { return }
        failed = false
        do { file = try await sync.file(for: document) } catch { failed = !Task.isCancelled }
    }
}

/// Shares the file under the document's name instead of its id.
nonisolated struct SharedPDF: Transferable {
    let url: URL
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { pdf in
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appending(path: pdf.name.replacing("/", with: "-").replacing(":", with: "-") + ".pdf")
            try FileManager.default.copyItem(at: pdf.url, to: copy)
            return SentTransferredFile(copy)
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .clear
        view.document = PDFDocument(url: url)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}

/// Pick a way in, let the phone read it, check what it found, save.
struct DocumentAdder: View {
    @Environment(Household.self) private var home
    @State private var scanning = false
    @State private var picking = false
    @State private var importing = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var reading: Task<Void, Never>?
    @State private var result: DocumentReader.Result?
    @State private var problem: String?

    var body: some View {
        ZStack(alignment: .top) {
            if let result { DocumentForm(new: result, home: home).transition(.blurReplace) }
            else if reading != nil { ReadingView().transition(.blurReplace) }
            else { sources.transition(.blurReplace) }
        }
    }

    private var sources: some View {
        TrayScroll {
            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    if VNDocumentCameraViewController.isSupported {
                        source("Scan with the camera", "doc.viewfinder", Hue.violet) { scanning = true }
                        RowDivider()
                    }
                    source("Choose photos", "photo", Hue.blue) { picking = true }
                    RowDivider()
                    source("Choose a file", "folder", Hue.orange) { importing = true }
                }
                .background(Color.well, in: .rect(cornerRadius: 24))
                ProblemText(problem).padding(.horizontal, 8)
                Text("Your phone reads the text itself, to suggest a name and make it searchable.")
                    .font(.footnote).foregroundStyle(Color.inkSoft).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 18)
        }
        .fullScreenCover(isPresented: $scanning) {
            Scanner { pages in scanning = false; if !pages.isEmpty { read { pages.compactMap { $0.jpegData(compressionQuality: 0.9) } } } }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $picking, selection: $photos, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) {
            let chosen = photos
            guard !chosen.isEmpty else { return }
            photos = []
            read {
                var out: [Data] = []
                for item in chosen { if let data = try await item.loadTransferable(type: Data.self) { out.append(data) } }
                return out
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { picked in
            guard let url = try? picked.get() else { return }
            read {
                let allowed = url.startAccessingSecurityScopedResource()
                defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                return [try Data(contentsOf: url)]
            }
        }
    }

    private func source(_ title: LocalizedStringKey, _ symbol: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Row(symbol: symbol, tint: tint, title: Text(title)) { Chevron() }.contentShape(.rect)
        }
        .buttonStyle(.press)
    }

    private func read(_ files: @escaping () async throws -> [Data]) {
        withAnimation(.morph) { problem = nil }
        withAnimation(.morph) { reading = Task {
            do { let found = try await DocumentReader.read(files()); withAnimation(.morph) { result = found } }
            catch let error as DocumentReader.Problem { problem = error.localizedDescription }
            catch { problem = DocumentReader.Problem.unreadable.localizedDescription }
            withAnimation(.morph) { reading = nil }
        } }
    }
}

/// A page being gone over by a line of light.
private struct ReadingView: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var down = false
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.text.fill").font(.system(size: 76)).foregroundStyle(Color.inkSoft.opacity(0.45))
                .overlay { if !still { Capsule().fill(Hue.orange).frame(width: 92, height: 4).shadow(color: Hue.orange, radius: 10).offset(y: down ? 42 : -42) } }
            Text("Reading…").font(.headline).foregroundStyle(Color.ink)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 44)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { down = true } }
        .accessibilityElement(children: .combine)
    }
}

/// Apple's own document camera: finds the edges, straightens, several pages.
private struct Scanner: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(done: @escaping ([UIImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).map(scan.imageOfPage))
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) { done([]) }
    }
}

struct DocumentForm: View {
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var dismiss
    private var existing: Document?
    private var result: DocumentReader.Result?
    @State private var name: String
    @State private var category: DocumentCategory
    @State private var expires: Date?
    @State private var addsBill = false
    @State private var amount: Decimal?
    @State private var due = Date.now
    @State private var problem: String?
    @State private var access: DocumentAccess

    init(editing d: Document) {
        _access = State(initialValue: DocumentAccess(d))
        existing = d
        _name = State(initialValue: d.title)
        _category = State(initialValue: d.kind)
        _expires = State(initialValue: d.expiresOn?.date)
    }

    init(new result: DocumentReader.Result, home: Household) {
        self.result = result
        _access = State(initialValue: DocumentAccess())
        let facts = DocumentFacts(result.text, knownNames: Set(home.bills.map(\.name)).sorted { $0.count > $1.count })
        _name = State(initialValue: facts.title ?? "")
        _category = State(initialValue: facts.category)
        _amount = State(initialValue: facts.amount)
        _due = State(initialValue: facts.due ?? .now)
        // Only offered ready to go when it clearly still has to be paid.
        let unpaid = facts.due.map { $0 >= Calendar.current.startOfDay(for: .now) } ?? false
        _addsBill = State(initialValue: facts.category == .invoice && facts.amount != nil && unpaid)
    }

    private var canSave: Bool { !name.clipped(200).isEmpty && (!addsBill || (amount ?? 0).cents > 0) && access.isComplete }

    var body: some View {
        FormPage(canSave: canSave, save: save) {
            TitleField(prompt: "Name", text: $name)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(DocumentCategory.allCases) { c in
                        Chip(label: Text(c.label), symbol: c.symbol, on: c == category) { withAnimation(.morph) { category = c } }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -16)
            if existing == nil, category == .invoice {
                FormCard {
                    Toggle("Add it to the bills to pay", isOn: $addsBill.animation(.morph)).frame(minHeight: 54)
                    if addsBill {
                        Divider()
                        LabeledContent("Amount") {
                            TextField("Amount", value: $amount, format: .currency(code: home.info.currency))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                        .frame(minHeight: 54)
                        Divider()
                        DatePicker("Due", selection: $due, displayedComponents: .date).frame(minHeight: 54)
                    }
                }
            }
            FormCard {
                OptionalDateRow(title: "Expires", date: $expires, suggestion: Calendar.current.date(byAdding: .year, value: 1, to: .now)!)
            }
            AccessCard(access: $access, document: existing)
            if addsBill, access.choice != .everyone {
                Text("Everyone at home will still see the bill in Money.").font(.footnote).foregroundStyle(Color.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
            }
            if let result { Text("\(result.pages) pages").font(.footnote).foregroundStyle(Color.inkSoft) }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Color.urgent) }
        }
    }

    private func save() {
        let title = name.clipped(200)
        if var d = existing {
            d.title = title
            // Leaves a category this version doesn't know alone, unless it was changed here.
            if d.kind != category { d.category = category.rawValue }
            d.expiresOn = expires.map(Day.init)
            if home.canChooseAudience(of: d) { access.apply(to: &d) }
            withAnimation(.morph) { home.save(d) }
        } else if let result {
            let bill = addsBill ? Bill(householdId: home.info.id, name: title, amountCents: (amount ?? 0).cents, dueOn: Day(due)) : nil
            var d = Document(householdId: home.info.id, title: title, category: category.rawValue, content: result.text, pages: result.pages,
                             expiresOn: expires.map(Day.init), billId: bill?.id, addedBy: home.me?.id)
            access.apply(to: &d)
            do { try home.add(d, file: result.pdf) } catch {
                problem = String(localized: "There isn't enough space on this phone to save it.")
                return
            }
            if let bill { withAnimation(.morph) { home.save(bill) } }
        }
        dismiss()
    }
}

/// "Only me" and "Chosen people" are one thing to the database: a list of people, empty or not.
nonisolated struct DocumentAccess: Equatable {
    enum Choice: CaseIterable, Identifiable {
        case everyone, adults, people, me
        var id: Self { self }
        var label: LocalizedStringResource {
            switch self {
            case .everyone: "Everyone at home"
            case .adults: "Adults"
            case .people: "Chosen people"
            case .me: "Only me"
            }
        }
    }
    var choice = Choice.adults
    var people: Set<UUID> = []
    /// Asking for chosen people without choosing any would quietly mean "only me".
    var isComplete: Bool { choice != .people || !people.isEmpty }

    init() {}
    init(_ d: Document) {
        people = Set(d.viewers)
        choice = switch Audience(rawValue: d.audience) {
        case .everyone: .everyone
        case .adults: .adults
        case .chosen, nil: d.viewers.isEmpty ? .me : .people
        }
    }
    func apply(to d: inout Document) {
        d.audience = (choice == .everyone ? Audience.everyone : choice == .adults ? .adults : .chosen).rawValue
        d.viewers = choice == .people ? people.sorted { $0.uuidString < $1.uuidString } : []
    }
}

private struct AccessCard: View {
    @Environment(Household.self) private var home
    @Binding var access: DocumentAccess
    let document: Document?
    /// Whoever added it can always open it, so they aren't in the list.
    private var owner: UUID? { document?.addedBy ?? home.me?.id }
    private var canChoose: Bool { document.map(home.canChooseAudience) ?? true }

    var body: some View {
        FormCard {
            if canChoose {
                SideBySide { Text("Who can open it") } trailing: {
                    MenuPicker(title: "Who can open it", selection: $access.choice.animation(.morph), value: Text(access.choice.label)) {
                        ForEach(DocumentAccess.Choice.allCases) { Text($0.label).tag($0) }
                    }
                }
                .padding(.vertical, 4).frame(minHeight: 54)
                if access.choice == .people {
                    ForEach(home.members.filter { $0.id != owner }) { member in
                        Divider()
                        let on = access.people.contains(member.id)
                        Button { access.people.formSymmetricDifference([member.id]) } label: {
                            HStack(spacing: 12) {
                                Avatar(member: member).accessibilityHidden(true)
                                Text(member.name).foregroundStyle(Color.ink)
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                                    .foregroundStyle(on ? Color.accent : Color.inkSoft).contentTransition(.symbolEffect(.replace))
                            }
                            .frame(minHeight: 54).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if home.members.count < 2 {
                        Divider()
                        Text("Nobody else has joined your home yet.").font(.subheadline).foregroundStyle(Color.inkSoft)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Who can open it").foregroundStyle(Color.ink)
                    Text("\(home.member(owner)?.name ?? "") decides this, because they added it.").font(.footnote).foregroundStyle(Color.inkSoft)
                }
                .padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            }
        }
    }
}

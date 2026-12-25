import SwiftUI

struct NotesView: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @State private var query = ""
    @State private var searching = false

    private var notes: [Note] {
        home.notes.filter { note in query.split(separator: " ").allSatisfy { note.content.localizedStandardContains($0) } }
            .sorted { ($0.pinned ? 1 : 0, $0.editedAt) > ($1.pinned ? 1 : 0, $1.editedAt) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(notes) { note in
                    Button { navigator.editing = .note(note) } label: { NoteCard(note: note) }.buttonStyle(.press)
                        .swipeToDelete(.note(note), if: home.role.canEdit, clips: false)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .overlay {
            if home.notes.isEmpty {
                EmptyState(symbol: "note.text", tint: AddKind.note.tint, others: [("wifi", Hue.blue), ("gift.fill", Hue.magenta)],
                           title: Text("No notes yet"), text: "The Wi-Fi code, the babysitter's number, gift ideas: everyone here can find them.",
                           button: home.role.canEdit ? "Write a note" : nil) { navigator.editing = .add(.note) }
            } else if notes.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .tapDismissesKeyboard { if query.isEmpty { searching = false } }
        .primaryAction("Write a note", shown: home.role.canEdit && !home.notes.isEmpty && !searching) { navigator.editing = .add(.note) }
        .aboveTabBar()
        .background(Glow())
        .navigationTitle("Notes")
        .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always))
    }
}

private struct NoteCard: View {
    @Environment(Household.self) private var home
    let note: Note
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(note.title).font(.headline).foregroundStyle(Color.ink).lineLimit(1)
                Spacer(minLength: 0)
                if note.pinned { Image(systemName: "pin.fill").font(.footnote).foregroundStyle(Color.accent).accessibilityLabel("Pinned") }
            }
            if !note.preview.isEmpty { Text(note.preview).font(.subheadline).foregroundStyle(Color.inkSoft).lineLimit(2) }
            Text([home.member(note.editedBy)?.name, note.editedAt.relativeDay].compactMap(\.self).joined(separator: ", ").capitalizedFirst)
                .font(.footnote).foregroundStyle(Color.inkSoft).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).card().contentShape(.rect)
    }
}

/// Saves by itself while typing. If someone else changes the same note meanwhile, both versions are kept.
struct NoteEditor: View {
    @Environment(Household.self) private var home
    @Environment(\.scenePhase) private var scenePhase
    /// The version this text started from, or was last saved as.
    @State private var saved: Note?
    @State private var text: String
    @State private var split = false
    @State private var saving: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(note: Note? = nil) {
        _saved = State(initialValue: note)
        _text = State(initialValue: note?.content ?? "")
    }
    private var shared: Note? { home.notes.first { $0.id == saved?.id } }

    var body: some View {
        VStack(spacing: 0) {
            if split {
                Text("Someone else changed this note too. Yours is now a separate copy, so nothing is lost.")
                    .font(.subheadline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).background(Color.accentWash, in: .rect(cornerRadius: 16)).padding([.horizontal, .top], 16)
            }
            if home.role.canEdit {
                TextEditor(text: $text).focused($focused).scrollContentBackground(.hidden).padding(.horizontal, 18)
                    .frame(minHeight: 120, maxHeight: 440)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty { Text("Write something").foregroundStyle(Color.inkSoft).padding(.horizontal, 23).padding(.vertical, 8).allowsHitTesting(false) }
                    }
            } else {
                TrayScroll { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 12) }
            }
            if home.role.canEdit {
                HStack {
                    if let shared {
                        Chip(label: Text(shared.pinned ? "Pinned" : "Pin"), symbol: shared.pinned ? "pin.fill" : "pin", on: shared.pinned) {
                            save()
                            if var note = self.shared { withAnimation(.morph) { note.pinned.toggle(); home.save(note) }; saved = note }
                        }
                        .transition(.blurReplace)
                    }
                    Spacer(minLength: 8)
                    Text("Saves as you type").font(.footnote).foregroundStyle(Color.inkSoft)
                }
                .animation(.morph, value: shared == nil)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
        }
        .foregroundStyle(Color.ink)
        .onAppear { focused = saved == nil }
        .onChange(of: text) {
            saving?.cancel()
            saving = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { save() } }
        }
        .onChange(of: shared?.content) {
            // Nothing typed here since: just show the newer version.
            if let shared, shared.content != saved?.content, text == saved?.content { saved = shared; text = shared.content }
        }
        .onChange(of: scenePhase) { if scenePhase != .active { save() } }
        .onDisappear { saving?.cancel(); save() }
    }

    private func save() {
        let content = text.clipped(20_000)
        guard home.role.canEdit, !content.isEmpty, content != saved?.content else { return }
        // Deleted here a moment ago: closing the sheet mustn't bring it back.
        if saved != nil, shared == nil, text == saved?.content { return }
        if let shared, shared.content == saved?.content { saved = home.write(content, in: shared) } else {
            split = saved != nil && shared != nil
            saved = home.write(content, in: nil)
        }
    }
}

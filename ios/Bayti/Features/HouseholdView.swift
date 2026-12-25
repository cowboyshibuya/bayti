import SwiftUI

/// Who lives here and what they share: documents, notes and the shopping list.
struct HouseholdView: View {
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var size
    private enum Place: Hashable { case settings }
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scroll in
                Page {
                    PageTitle(title: Text(verbatim: home.info.name)) {
                        RoundButton(title: "Settings", symbol: "gearshape.fill") { path.append(Place.settings) }
                    }
                } content: {
                    family
                    shelves
                    shopping {
                        Task {
                            // Once the keyboard is up and the list has its new height.
                            try? await Task.sleep(for: .milliseconds(350))
                            withAnimation(.morph) { scroll.scrollTo("entry", anchor: .bottom) }
                        }
                    }
                }
            }
            .navigationDestination(for: Place.self) { _ in SettingsView() }
        }
    }

    private var family: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 18) {
                ForEach(home.members) { m in
                    let face = VStack(spacing: 8) {
                        Avatar(member: m, size: 64).accessibilityHidden(true)
                        Text(m.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    }
                    if home.role == .admin { Button { navigator.editing = .member(m) } label: { face }.buttonStyle(.press) } else { face }
                }
                if home.role == .admin {
                    Button { navigator.editing = .invite } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.title3.weight(.bold)).foregroundStyle(Color.inkSoft).frame(width: 64, height: 64)
                                .overlay { Circle().strokeBorder(Color.inkSoft.opacity(0.5), style: .init(lineWidth: 1.5, dash: [5, 5])) }.contentShape(.circle)
                            Text("Invite").font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft)
                        }
                    }
                    .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden).padding(.horizontal, -16)
    }

    private var shelves: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            NavigationLink { DocumentsView() } label: { shelf("Documents", .document, home.documents.count) }
            NavigationLink { NotesView() } label: { shelf("Notes", .note, home.notes.count) }
        }
        .buttonStyle(.press)
    }

    private func shelf(_ title: LocalizedStringKey, _ kind: AddKind, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Disc(symbol: kind == .document ? "folder.fill" : "note.text", tint: kind.tint, size: 44)
                Spacer(minLength: 0)
                if count > 0 { Text(count, format: .number).font(.title3.bold()).foregroundStyle(Color.inkSoft) }
            }
            Text(title).font(.headline).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card().contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(Text(count, format: .number))
    }

    @ViewBuilder private func shopping(reveal: @escaping () -> Void) -> some View {
        Panel(title: "Shopping") { if home.openShopping > 0 { Text("\(home.openShopping) left") } } content: {
            ForEach(home.toBuy) { item in
                ShoppingRow(item: item)
                RowDivider(inset: 66)
            }
            if home.role.canEdit { ShoppingEntry(reveal: reveal).id("entry") } else if home.toBuy.isEmpty { EmptyRow("Nothing to buy") }
        }
        if !home.inBasket.isEmpty {
            Panel(title: "In the basket") {
                if home.role.canEdit {
                    Button("Clear") { withAnimation(.morph) { home.clearBasket() } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent)
                }
            } content: {
                Divided(inset: 66) { ForEach(home.inBasket) { ShoppingRow(item: $0) } }
            }
        }
    }
}

struct ShoppingRow: View {
    @Environment(Household.self) private var home
    let item: ShoppingItem
    var opens = true
    var body: some View {
        HStack(spacing: 14) {
            Tick(enabled: home.role.canEdit, done: item.isDone, label: item.name) { withAnimation(.morph) { home.toggle(item) } }
            Text(item.name).strikethrough(item.isDone).foregroundStyle(item.isDone ? Color.inkSoft : Color.ink)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .opens(.item(item), if: opens && home.role.canEdit)
        }
        .padding(.horizontal, 8)
        .swipeToDelete(.item(item), if: home.role.canEdit)
    }
}

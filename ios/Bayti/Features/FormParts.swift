import SwiftUI

/// The shared shape of every form in a tray: fields that scroll if they must, and Save always in reach.
struct FormPage<Content: View>: View {
    let canSave: Bool
    let save: () -> Void
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            TrayScroll { VStack(spacing: 12) { content }.padding(.horizontal, 16).padding(.vertical, 8) }
            SaveButton(title: "Save", enabled: canSave, action: save)
        }
    }
}

struct SaveButton: View {
    let title: LocalizedStringKey
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        BigButton(title: title, enabled: enabled, action: action).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
    }
}

struct FormCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }.foregroundStyle(Color.ink).padding(.horizontal, 18)
            .background(Color.well, in: .rect(cornerRadius: 22))
    }
}

struct TitleField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    var body: some View {
        TextField(prompt, text: $text)
            .font(.title2.bold()).foregroundStyle(Color.ink)
            .submitLabel(.done).padding(.horizontal, 8).frame(minHeight: 60)
    }
}

/// A menu whose current choice stays on one line; the system's own label wraps early.
struct MenuPicker<Value: Hashable, Options: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let value: Text
    @ViewBuilder var options: Options
    var body: some View {
        Menu { Picker(title, selection: $selection) { options } } label: {
            HStack(spacing: 6) {
                value.lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Color.accent).frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel(title).accessibilityValue(value)
    }
}

struct RepeatPicker: View {
    @Binding var selection: Repeat?
    var options = Repeat.allCases
    var body: some View {
        SideBySide { Text("Repeats") } trailing: {
            MenuPicker(title: "Repeats", selection: $selection, value: selection.map { Text($0.label) } ?? Text("Never")) {
                Text("Never").tag(Repeat?.none)
                ForEach(options) { Text($0.label).tag(Optional($0)) }
            }
        }
        .foregroundStyle(Color.ink).padding(.vertical, 4).frame(minHeight: 54)
    }
}

struct WhoPicker: View {
    @Environment(Household.self) private var home
    @Binding var selection: UUID?
    var body: some View {
        SideBySide { Text("Who") } trailing: {
            MenuPicker(title: "Who", selection: $selection, value: home.allMembers.first { $0.id == selection }.map { Text($0.name) } ?? Text("Everyone")) {
                Text("Everyone").tag(UUID?.none)
                ForEach(home.allMembers.filter { $0.deletedAt == nil || $0.id == selection }) { Text($0.name).tag(Optional($0.id)) }
            }
        }
        .foregroundStyle(Color.ink).padding(.vertical, 4).frame(minHeight: 54)
    }
}

/// A date that may be left out.
struct OptionalDateRow: View {
    let title: LocalizedStringKey
    @Binding var date: Date?
    var from: Date = .distantPast
    let suggestion: Date
    var parts: DatePickerComponents = .date
    var body: some View {
        SideBySide { Text(title).foregroundStyle(Color.ink) } trailing: {
            if let value = date {
                DatePicker(title, selection: .init(get: { value }, set: { date = $0 }), in: from..., displayedComponents: parts).labelsHidden()
                Button { withAnimation(.morph) { date = nil } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.inkSoft).frame(width: 36, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.trailing, -10).accessibilityLabel("Remove date")
            } else {
                Button("Add") { withAnimation(.morph) { date = suggestion } }
                    .font(.body.weight(.semibold)).foregroundStyle(Color.accent).frame(minHeight: 44)
            }
        }
        .padding(.vertical, 4).frame(minHeight: 54)
    }
}

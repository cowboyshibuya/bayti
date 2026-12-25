import SwiftUI

/// A one-line field for typing several things in a row. Unlike `TextField`, Return never closes the
/// keyboard, so nothing typed right after it is lost. Return on an empty field does close it.
struct ItemField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    var focusOnAppear = false
    var onEditing: (Bool) -> Void = { _ in }
    let onReturn: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.font = .rounded(.body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.ink)
        field.returnKeyType = .next
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        if focusOnAppear { Task { field.becomeFirstResponder() } }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: ItemField
        init(_ parent: ItemField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }
        func textFieldDidBeginEditing(_ field: UITextField) { parent.onEditing(true) }
        func textFieldDidEndEditing(_ field: UITextField) { parent.onEditing(false) }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            if (field.text ?? "").trimmingCharacters(in: .whitespaces).isEmpty { field.resignFirstResponder(); return false }
            parent.text = field.text ?? ""
            parent.onReturn()
            field.text = ""
            return false
        }
    }
}

/// Type and add as many things as you like, with one-tap suggestions from what was bought before.
struct ShoppingEntry: View {
    @Environment(Household.self) private var home
    var focusOnAppear = false
    /// Called when the field or its suggestions may have ended up behind the keyboard.
    var reveal: () -> Void = {}
    @State private var text = ""
    @State private var editing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "plus").foregroundStyle(Color.accent).frame(width: 44, height: 44).accessibilityHidden(true)
                ItemField(placeholder: String(localized: "Add an item"), text: $text, focusOnAppear: focusOnAppear,
                          onEditing: { on in withAnimation(.morph) { editing = on }; if on { reveal() } }) { add(text) }
            }
            .padding(.horizontal, 8).frame(minHeight: 54)
            let ideas = editing ? home.suggestions(for: text) : []
            if !ideas.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(ideas, id: \.self) { idea in
                            Button { add(idea) } label: {
                                Text(idea).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink).lineLimit(1)
                                    .padding(.horizontal, 14).frame(minHeight: 44).background(Color.hairline, in: .capsule)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Add \(idea)")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden).padding(.bottom, 12)
            }
        }
    }

    private func add(_ name: String) {
        withAnimation(.morph) { home.addToShopping(name) }
        text = ""
        reveal()
    }
}

extension UIFont {
    static func rounded(_ style: TextStyle) -> UIFont {
        let plain = UIFont.preferredFont(forTextStyle: style)
        return plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? plain
    }
}

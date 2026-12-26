import SwiftUI

/// Dates as buttons in Bayti's colours, because the system's compact picker is always grey.
/// Each opens the system's own calendar or clock.
struct DateField: View {
    let title: LocalizedStringKey
    @Binding var date: Date
    var range: ClosedRange<Date> = .distantPast ... .distantFuture
    var parts: DatePickerComponents = .date
    /// White on a tinted card; pass the tint itself when the field stands alone on white.
    var fill: Color = .raised
    @State private var pickingDay = false
    @State private var pickingTime = false

    var body: some View {
        HStack(spacing: 6) {
            if parts.contains(.date) {
                button(date.formatted(date: .abbreviated, time: .omitted), opens: $pickingDay) {
                    DatePicker(title, selection: $date, in: range, displayedComponents: .date).datePickerStyle(.graphical)
                        .frame(width: 320).padding(12)
                }
            }
            if parts.contains(.hourAndMinute) {
                button(date.formatted(date: .omitted, time: .shortened), opens: $pickingTime) {
                    DatePicker(title, selection: $date, in: range, displayedComponents: .hourAndMinute).datePickerStyle(.wheel)
                        .frame(width: 220).padding(12)
                }
            }
        }
    }

    private func button(_ text: String, opens isOpen: Binding<Bool>, @ViewBuilder picker: @escaping () -> some View) -> some View {
        Button { hideKeyboard(); isOpen.wrappedValue = true } label: {
            Text(verbatim: text).monospacedDigit().foregroundStyle(isOpen.wrappedValue ? Color.accent : Color.ink).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).frame(minHeight: 36).background(fill, in: .capsule)
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(Text(title)).accessibilityValue(Text(verbatim: text))
        .popover(isPresented: isOpen) {
            picker().labelsHidden().tint(.accent).presentationCompactAdaptation(.popover).presentationBackground(Color.surface)
        }
    }
}

/// A titled line of a form with its date.
struct DateLine: View {
    let title: LocalizedStringKey
    @Binding var date: Date
    var parts: DatePickerComponents = .date
    var body: some View {
        SideBySide { Text(title).foregroundStyle(Color.ink).accessibilityHidden(true) } trailing: { DateField(title: title, date: $date, parts: parts) }
    }
}

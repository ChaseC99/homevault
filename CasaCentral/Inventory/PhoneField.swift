import SwiftUI

extension String {
    /// Format North American numbers without discarding international codes or extensions.
    var formattedPhone: String { phoneNumber(editing: false) }

    fileprivate func phoneNumber(editing: Bool) -> String {
        let input = trimmed
        let plusOne = input.hasPrefix("+1")
        let national = plusOne ? input.dropFirst(2) : input[...]
        guard national.allSatisfy({ "0123456789 ().-".contains($0) }) else { return self }
        var digits = national.filter(\.isNumber)
        var prefix = plusOne ? "+1 " : ""
        if !plusOne, digits.first == "1", digits.count == 11 || (editing && input.hasPrefix("1 ")) {
            prefix = "1 "
            digits.removeFirst()
        }
        if editing, digits.count < 10 {
            // Add separators only before a digit so backspace can always remove a digit.
            if digits.isEmpty { return prefix.trimmed }
            if digits.count <= 3 { return prefix + digits }
            if digits.count <= 7 { return prefix + digits.prefix(3) + "-" + digits.dropFirst(3) }
            return "\(prefix)(\(digits.prefix(3))) \(digits.dropFirst(3).prefix(3))-\(digits.dropFirst(6))"
        }
        switch digits.count {
        case 7 where prefix.isEmpty:
            return "\(digits.prefix(3))-\(digits.suffix(4))"
        case 10:
            return "\(prefix)(\(digits.prefix(3))) \(digits.dropFirst(3).prefix(3))-\(digits.suffix(4))"
        default:
            return self
        }
    }
}

struct PhoneField: View {
    @Binding var number: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Phone").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            PhoneInput(number: $number)
        }
    }
}

/// Apply formatting during the edit so fast typing and mid-number corrections keep the caret.
private struct PhoneInput: UIViewRepresentable {
    @Binding var number: String

    func makeCoordinator() -> Coordinator { Coordinator(number: $number) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .phonePad
        field.textContentType = .telephoneNumber
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.placeholder = String(localized: "Optional")
        field.accessibilityLabel = String(localized: "Phone")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addAction(UIAction { [weak field] _ in
            DispatchQueue.main.async {
                if let field, field.isFirstResponder { field.selectAll(nil) }
            }
        }, for: .editingDidBegin)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.number = $number
        if !field.isFirstResponder { field.text = number.formattedPhone }
    }

    @MainActor final class Coordinator: NSObject {
        var number: Binding<String>
        init(number: Binding<String>) { self.number = number }

        @objc func changed(_ field: UITextField) {
            let input = field.text ?? ""
            let formatted = input.phoneNumber(editing: true)
            if input != formatted {
                let end = field.selectedTextRange?.end ?? field.endOfDocument
                let tail = field.textRange(from: end, to: field.endOfDocument).flatMap { field.text(in: $0) }
                var remaining = tail?.filter(\.isNumber).count ?? 0
                var index = formatted.endIndex
                while remaining > 0 && index > formatted.startIndex {
                    formatted.formIndex(before: &index)
                    if formatted[index].isNumber { remaining -= 1 }
                }
                field.text = formatted
                if let cursor = field.position(from: field.beginningOfDocument, offset: index.utf16Offset(in: formatted)) {
                    field.selectedTextRange = field.textRange(from: cursor, to: cursor)
                }
            }
            number.wrappedValue = formatted
        }
    }
}
